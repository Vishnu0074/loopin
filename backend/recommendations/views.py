from collections import Counter
import re
import requests
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from catalog.views import service_map
from listening.models import LikedSong, ListeningEvent

JIOSAAVN_URL = 'https://www.jiosaavn.com/api.php'
REQUEST_TIMEOUT = 6


def _text(value):
    return str(value or '').strip()


def _normalize(value):
    return re.sub(r'\\s+', ' ', re.sub(r'[^a-z0-9\\s]', ' ', _text(value).lower())).strip()


def _tokens(value):
    return {token for token in _normalize(value).split() if len(token) > 2}


def _safe_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def _song_from_raw(raw):
    if not isinstance(raw, dict):
        return None
    more = raw.get('more_info') if isinstance(raw.get('more_info'), dict) else {}
    song_id = _text(raw.get('id'))
    title = _text(raw.get('song') or raw.get('title') or raw.get('name'))
    if not song_id or not title:
        return None
    duration = _safe_float(raw.get('duration') or more.get('duration'))
    tempo = _safe_float(raw.get('tempo') or more.get('tempo') or more.get('bpm'))
    language = _text(raw.get('language') or more.get('language'))
    return {
        'id': song_id,
        'title': title,
        'artist': _text(raw.get('primary_artists') or raw.get('singers') or raw.get('artist') or raw.get('subtitle')) or 'Unknown Artist',
        'album': _text(raw.get('album') or more.get('album')),
        'imageUrl': _text(raw.get('image')),
        'language': language,
        'duration': duration,
        'tempo': tempo,
        'popularity': _safe_float(raw.get('play_count') or raw.get('playcount') or 0),
    }


def _fetch_search(query, page, limit=40):
    if not query:
        return []
    try:
        response = requests.get(
            JIOSAAVN_URL,
            params={
                '__call': 'search.getResults',
                'q': query,
                'n': str(limit),
                'p': str(page),
                '_format': 'json',
                '_marker': '0',
                'cc': 'in',
                'ctx': 'web6dot0',
                'api_version': '4',
            },
            headers={'User-Agent': 'Mozilla/5.0'},
            timeout=REQUEST_TIMEOUT,
        )
        response.raise_for_status()
        data = response.json()
        results = data.get('results', [])
        if not isinstance(results, list) and isinstance(data.get('songs'), dict):
            results = data['songs'].get('data', [])
        return [song for raw in results if (song := _song_from_raw(raw))]
    except (requests.RequestException, ValueError, TypeError):
        return []


def _current_details(current):
    song_id = _text(current.get('id'))
    if not song_id:
        return {}
    try:
        response = requests.get(
            JIOSAAVN_URL,
            params={
                '__call': 'song.getDetails',
                'pids': song_id,
                '_format': 'json',
                '_marker': '0',
                'cc': 'in',
                'ctx': 'web6dot0',
                'api_version': '4',
            },
            headers={'User-Agent': 'Mozilla/5.0'},
            timeout=REQUEST_TIMEOUT,
        )
        response.raise_for_status()
        songs = response.json().get('songs', [])
        if songs and isinstance(songs[0], dict):
            return _song_from_raw(songs[0]) or {}
    except (requests.RequestException, ValueError, TypeError):
        pass
    return {}


def _discover_candidates(current, supplied, exclude_ids):
    candidates = {}
    excluded = {_text(value) for value in exclude_ids if _text(value)}
    for candidate in supplied:
        if isinstance(candidate, dict) and _text(candidate.get('id')):
            song = dict(candidate)
            if song['id'] not in excluded:
                candidates[song['id']] = song

    details = _current_details(current)
    merged_current = {**current, **details}
    artist = _text(merged_current.get('artist'))
    album = _text(merged_current.get('album'))
    title = _text(merged_current.get('title'))
    language = _text(merged_current.get('language'))
    queries = []
    for query in (
        artist,
        title + ' ' + artist,
        language + ' songs' if language else '',
        language + ' hits' if language else '',
        'trending ' + language if language else 'trending songs',
    ):
        query = query.strip()
        if query and query not in queries:
            queries.append(query)

    # Fetch several pages so one artist/album query cannot exhaust the candidate pool.
    for query in queries:
        for page in range(1, 4):
            for song in _fetch_search(query, page, 40):
                if song['id'] not in excluded:
                    candidates[song['id']] = song

    # A small exploration pool prevents recommendations from becoming an artist/album echo chamber.
    for query in ('new songs', 'popular songs'):
        for song in _fetch_search(query, 1, 40):
            if song['id'] not in excluded:
                candidates[song['id']] = song

    return list(candidates.values()), merged_current


def _rank_candidates(user, candidates, limit, current=None):
    events = list(ListeningEvent.objects.filter(user=user).order_by('-created_at')[:1200])
    liked_ids = set(LikedSong.objects.filter(user=user).values_list('song_id', flat=True))
    likes = Counter(e.song_id for e in events if e.event_type == 'like')
    dislikes = Counter(e.song_id for e in events if e.event_type == 'dislike')
    artist = Counter()
    album = Counter()
    seen = Counter()

    for event in events:
        weight = {'play': 1, 'complete': 4, 'like': 10, 'skip': -6, 'dislike': -12}.get(event.event_type, 0)
        artist[_normalize(event.artist)] += weight
        album[_normalize(event.album)] += weight
        seen[event.song_id] += 1

    current = current or {}
    current_artist = _normalize(current.get('artist'))
    current_album = _normalize(current.get('album'))
    current_language = _normalize(current.get('language'))
    current_title_tokens = _tokens(current.get('title'))
    current_duration = _safe_float(current.get('duration'))
    current_tempo = _safe_float(current.get('tempo'))
    current_id = _text(current.get('id'))

    unique = {}
    for candidate in candidates:
        if not isinstance(candidate, dict):
            continue
        song_id = _text(candidate.get('id'))
        if song_id and song_id != current_id:
            unique[song_id] = candidate

    ranked = []
    for candidate in unique.values():
        song_id = _text(candidate.get('id'))
        candidate_artist = _normalize(candidate.get('artist'))
        candidate_album = _normalize(candidate.get('album'))
        candidate_language = _normalize(candidate.get('language'))
        candidate_duration = _safe_float(candidate.get('duration'))
        candidate_tempo = _safe_float(candidate.get('tempo'))
        title_tokens = _tokens(candidate.get('title'))

        score = (
            artist[candidate_artist] * 1.6
            + album[candidate_album] * 0.5
            + likes[song_id] * 16
            - dislikes[song_id] * 24
            - min(seen[song_id], 8) * 5
            + min(_safe_float(candidate.get('popularity')), 1000000) / 1000000 * 5
        )

        if current_language and candidate_language:
            score += 24 if current_language == candidate_language else -3

        if current_tempo > 0 and candidate_tempo > 0:
            tempo_delta = abs(current_tempo - candidate_tempo)
            score += max(0.0, 18.0 - tempo_delta * 0.35)
        elif current_duration > 0 and candidate_duration > 0:
            duration_delta = abs(current_duration - candidate_duration)
            score += max(0.0, 12.0 - duration_delta * 0.08)

        if song_id in liked_ids:
            score += 24
        if current_artist and candidate_artist == current_artist:
            score += 6
        if current_album and candidate_album == current_album:
            score += 2
        score += len(current_title_tokens & title_tokens) * 0.8
        if candidate_artist != current_artist:
            score += 8

        ranked.append((score, candidate))

    ranked.sort(key=lambda item: item[0], reverse=True)

    selected = []
    artist_counts = Counter()
    language_counts = Counter()

    # First pass: strongly diversify artists while preserving language/pace relevance.
    max_per_artist = max(3, min(5, (limit + 3) // 8))
    for score, candidate in ranked:
        candidate_artist = _normalize(candidate.get('artist'))
        candidate_language = _normalize(candidate.get('language'))
        if artist_counts[candidate_artist] >= max_per_artist:
            continue
        if candidate_language and language_counts[candidate_language] >= max(8, limit // 3):
            continue
        selected.append(candidate)
        artist_counts[candidate_artist] += 1
        if candidate_language:
            language_counts[candidate_language] += 1
        if len(selected) >= limit:
            return selected

    # Second pass: fill every remaining slot from the ranked pool instead of
    # returning only 2-3 songs when the diversity constraints are exhausted.
    selected_ids = {_text(item.get('id')) for item in selected}
    for _, candidate in ranked:
        song_id = _text(candidate.get('id'))
        if song_id in selected_ids:
            continue
        selected.append(candidate)
        selected_ids.add(song_id)
        if len(selected) >= limit:
            break

    return selected

class RecommendationView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        if not service_map()['recommendations'].enabled:
            return Response({'recommendations': [], 'disabled': True})
        candidates = request.data.get('candidates', [])
        limit = min(int(request.data.get('limit', 30)), 50)
        return Response({'recommendations': _rank_candidates(request.user, candidates, limit)})


class NextSongView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        if not service_map()['recommendations'].enabled:
            return Response({'recommendations': [], 'disabled': True})

        current = request.data.get('current') or {}
        supplied = request.data.get('candidates', [])
        exclude_ids = request.data.get('exclude_ids', [])
        if not isinstance(exclude_ids, list):
            exclude_ids = []

        try:
            requested_limit = int(request.data.get('limit', 30))
        except (TypeError, ValueError):
            requested_limit = 30

        limit = max(30, min(requested_limit, 50))
        candidates, enriched_current = _discover_candidates(current, supplied, exclude_ids)
        recommendations = _rank_candidates(
            request.user,
            candidates,
            limit,
            current=enriched_current,
        )

        # If external search did not provide enough songs, keep expanding with later pages.
        if len(recommendations) < limit:
            excluded = set(exclude_ids) | {_text(enriched_current.get('id'))}
            excluded |= {_text(item.get('id')) for item in recommendations}
            for page in range(4, 7):
                for query in (
                    _text(enriched_current.get('language')) + ' songs',
                    _text(enriched_current.get('artist')),
                    'popular songs',
                ):
                    if not query.strip():
                        continue
                    for song in _fetch_search(query.strip(), page, 40):
                        if song['id'] not in excluded:
                            candidates.append(song)
                            excluded.add(song['id'])
                recommendations = _rank_candidates(
                    request.user,
                    candidates,
                    limit,
                    current=enriched_current,
                )
                if len(recommendations) >= limit:
                    break

        return Response({
            'recommendations': recommendations[:limit],
            'count': min(len(recommendations), limit),
            'requested': limit,
            'has_more': len(recommendations) >= limit,
            'source': 'backend',
        })
