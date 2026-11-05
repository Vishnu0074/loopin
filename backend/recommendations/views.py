from collections import Counter
import random
import re
import requests
from datetime import timedelta

from django.utils import timezone
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from catalog.views import service_map
from catalog.music_api import _song as _catalog_song
from listening.models import LikedSong, ListeningEvent, ListeningHistory


JIOSAAVN_URL = 'https://www.jiosaavn.com/api.php'
REQUEST_TIMEOUT = 6


def _text(value):
    return str(value or '').strip()


def _normalize(value):
    return re.sub(r'\s+', ' ', re.sub(r'[^a-z0-9\s]', ' ', _text(value).lower())).strip()


def _tokens(value):
    return {token for token in _normalize(value).split() if len(token) > 2}


def _safe_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def _artist_tokens(value):
    cleaned = _text(value).lower()
    parts = re.split(r'[,&|/+]|\bfeat\.?\b|\bfeaturing\b|\bwith\b|\band\b', cleaned, flags=re.IGNORECASE)
    return sorted(
        part.replace('_', ' ').strip()
        for part in (
            re.sub(r'[^a-z0-9\s]', ' ', item)
            for item in parts
        )
        if part.strip() and part.strip() not in {'unknown artist', 'unknown'}
    )


def _family_key(song):
    title = _normalize(song.get('title'))
    artists = _artist_tokens(song.get('artist'))
    artist_key = ','.join(artists) if artists else _normalize(song.get('artist'))
    return f'{title}|{artist_key}'


def _is_duplicate(a, b):
    if _text(a.get('id')) and _text(a.get('id')) == _text(b.get('id')):
        return True

    title_a = _normalize(a.get('title'))
    title_b = _normalize(b.get('title'))
    if not title_a or not title_b or title_a != title_b:
        return False

    artists_a = _artist_tokens(a.get('artist'))
    artists_b = _artist_tokens(b.get('artist'))

    if not artists_a or not artists_b:
        return True

    for artist_a in artists_a:
        for artist_b in artists_b:
            if artist_a == artist_b or artist_a in artist_b or artist_b in artist_a:
                return True

    # Match the Flutter duplicate policy for distinctive titles.
    return len(title_a) >= 5


def _song_from_raw(raw):
    if not isinstance(raw, dict):
        return None
    more = raw.get('more_info') if isinstance(raw.get('more_info'), dict) else {}
    catalog_song = _catalog_song(raw) or {}
    song_id = _text(raw.get('id'))
    title = _text(raw.get('song') or raw.get('title') or raw.get('name'))
    if not song_id or not title:
        return None
    duration = _safe_float(raw.get('duration') or more.get('duration'))
    tempo = _safe_float(raw.get('tempo') or more.get('tempo') or more.get('bpm'))
    language = _text(raw.get('language') or more.get('language'))
    genre = _text(raw.get('genre') or raw.get('genres') or raw.get('category') or more.get('genre') or more.get('genres') or more.get('category'))
    return {
        'id': song_id,
        'title': title,
        'artist': _text(raw.get('primary_artists') or raw.get('singers') or raw.get('artist') or raw.get('subtitle')) or 'Unknown Artist',
        'album': _text(raw.get('album') or more.get('album')),
        'image_url': _text(catalog_song.get('image_url') or raw.get('image')),
        'imageUrl': _text(catalog_song.get('image_url') or raw.get('image')),
        'language': language,
        'genre': genre,
        'category': genre,
        'duration': duration,
        'media_url': _text(catalog_song.get('media_url')),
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


def _song_list(value):
    return [dict(item) for item in value if isinstance(item, dict) and _text(item.get('id'))]


def _discover_candidates(user, current, supplied):
    candidates = {}
    for candidate in _song_list(supplied):
        candidates[_text(candidate['id'])] = candidate

    is_authenticated = bool(user and getattr(user, 'is_authenticated', False))
    details = _current_details(current) if current.get('id') else {}
    merged_current = {**current, **details}
    artist = _text(merged_current.get('artist'))
    language = _text(merged_current.get('language'))
    genre = _text(merged_current.get('genre') or merged_current.get('category'))

    # Anonymous visitors receive a small public discovery mix. Signed-in
    # listeners additionally get recommendations based on their history.
    if not is_authenticated:
        for query in ('popular music', 'trending music', 'new music'):
            for song in _fetch_search(query, 1, 40):
                candidates[_text(song['id'])] = song
        return list(candidates.values()), merged_current

    # Personalized discovery deliberately does NOT search by the current title.
    # Build a candidate pool from the listener's actual behavior, then add a
    # smaller amount of context from the current artist/genre/language and
    # broad discovery. This is closer to a personalized "Up Next" system.
    history = list(
        ListeningHistory.objects.filter(user=user).order_by('-last_played_at')[:160]
    ) if is_authenticated else []
    # Build candidate sources from top-repeat listening patterns and likes.
    # Search text itself is deliberately never used as a recommendation query.
    artist_counts = Counter()
    album_counts = Counter()
    genre_counts = Counter()
    language_counts = Counter()
    for row in history:
        artist_name = _text(row.artist)
        album_name = _text(row.album)
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        if artist_name:
            artist_counts[artist_name] += min(row.play_count, 20) * 2
        if album_name:
            album_counts[album_name] += min(row.play_count, 10)
        genre_name = _text(metadata.get('genre') or metadata.get('category'))
        language_name = _text(metadata.get('language'))
        if genre_name:
            genre_counts[genre_name] += min(row.play_count, 20) * 2
        if language_name:
            language_counts[language_name] += 1

    liked_rows = list(
        LikedSong.objects.filter(user=user).order_by('-liked_at')[:60]
    )
    for liked in liked_rows:
        if liked.artist:
            artist_counts[liked.artist] += 12
        if liked.album:
            album_counts[liked.album] += 1
        liked_metadata = liked.metadata if isinstance(liked.metadata, dict) else {}
        liked_genre = _text(liked_metadata.get('genre') or liked_metadata.get('category'))
        liked_language = _text(liked_metadata.get('language'))
        if liked_genre:
            genre_counts[liked_genre] += 5
        if liked_language:
            language_counts[liked_language] += 1

    queries = []
    def add_query(value):
        query = _text(value)
        if query and _normalize(query) not in {_normalize(item) for item in queries}:
            queries.append(query)

    # Prefer the currently playing language. If provider metadata is missing,
    # infer the listener's preferred language from their weighted play history.
    preferred_language = language
    if not preferred_language and language_counts:
        preferred_language = language_counts.most_common(1)[0][0]
    # Discover from liked and repeatedly played artists/genres first. Language
    # queries are a smaller supporting source rather than a hard filter.
    for value, _ in artist_counts.most_common(10):
        add_query(value)
    for value, _ in genre_counts.most_common(5):
        add_query(value + ' music')
    add_query(artist)
    add_query(genre + ' music' if genre else '')
    for value, _ in language_counts.most_common(2):
        add_query(value + ' songs')
    if preferred_language:
        add_query(preferred_language + ' songs')

    # Bound the broad artist/genre discovery pool. Avoid adding a large global
    # trending pool that can overwhelm language-matched recommendations.
    for query in queries[:16]:
        for song in _fetch_search(query, 1, 30):
            candidates.setdefault(_text(song['id']), song)

    for query in ('popular ' + preferred_language + ' songs',) if preferred_language else ('popular music',):
        for song in _fetch_search(query, 1, 15):
            candidates.setdefault(_text(song['id']), song)

    return list(candidates.values()), {**merged_current, 'language': preferred_language or language}


def _recent_generated_songs(user):
    if not user or not getattr(user, 'is_authenticated', False):
        return []
    cutoff = timezone.now() - timedelta(hours=3)
    rows = ListeningEvent.objects.filter(
        user=user,
        event_type='queue_generate',
        created_at__gte=cutoff,
    ).only('song_id', 'title', 'artist', 'album')
    return [
        {
            'id': row.song_id,
            'title': row.title,
            'artist': row.artist,
            'album': row.album,
        }
        for row in rows
        if row.song_id
    ]


def _filter_candidates(candidates, blocked_songs, current):
    selected = []
    blocked = _song_list(blocked_songs)
    blocked_ids = {_text(song.get('id')) for song in blocked}
    blocked_ids.discard('')
    blocked_family_keys = {_family_key(song) for song in blocked}
    current_id = _text(current.get('id'))
    if current_id:
        blocked_ids.add(current_id)
    current_family = _family_key(current) if _text(current.get('title')) else ''
    if current_family:
        blocked_family_keys.add(current_family)

    for candidate in candidates:
        candidate_id = _text(candidate.get('id'))
        if not candidate_id or candidate_id in blocked_ids:
            continue
        if _family_key(candidate) in blocked_family_keys:
            continue
        if any(_is_duplicate(candidate, previous) for previous in blocked):
            continue
        if any(_is_duplicate(candidate, previous) for previous in selected):
            continue
        selected.append(candidate)

    return selected


def _rank_candidates(user, candidates, limit, current=None):
    """Rank a personalized mix: familiar taste, current context and discovery."""
    if user and getattr(user, 'is_authenticated', False):
        events = list(
            ListeningEvent.objects.filter(user=user, event_type__in=('like', 'dislike'))
            .order_by('-created_at')[:1200]
        )
        history_rows = list(ListeningHistory.objects.filter(user=user).order_by('-last_played_at')[:1200])
        liked_rows = list(LikedSong.objects.filter(user=user).order_by('-liked_at')[:300])
        liked_ids = {row.song_id for row in liked_rows}
    else:
        events = []
        history_rows = []
        liked_rows = []
        liked_ids = set()

    likes = Counter(e.song_id for e in events if e.event_type == 'like')
    dislikes = Counter(e.song_id for e in events if e.event_type == 'dislike')
    artist = Counter()
    album = Counter()
    seen = Counter()
    language = Counter()
    genre = Counter()
    recent_artist = Counter()

    # Aggregate play counts and last-played timestamps keep taste signals compact.
    now = timezone.now()
    for row in history_rows:
        age_days = max(0.0, (now - row.last_played_at).total_seconds() / 86400.0)
        recency = max(0.25, 1.0 - age_days / 45.0)
        weight = (min(row.play_count, 20) + min(row.completion_count, 10) * 0.8 - min(row.skip_count, 10) * 0.7) * recency
        artist_key = _normalize(row.artist)
        album_key = _normalize(row.album)
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        language_key = _normalize(metadata.get('language', ''))
        genre_key = _normalize(metadata.get('genre') or metadata.get('category', ''))
        if artist_key:
            artist[artist_key] += weight * 1.35
            recent_artist[artist_key] += recency
        if album_key:
            album[album_key] += weight
        if language_key:
            language[language_key] += weight * 0.8
        if genre_key:
            genre[genre_key] += weight * 3.2
        if row.song_id:
            seen[row.song_id] += row.play_count

    # Explicit likes are a stronger, durable signal than a single play event.
    for liked in liked_rows:
        artist_key = _normalize(liked.artist)
        album_key = _normalize(liked.album)
        metadata = liked.metadata if isinstance(liked.metadata, dict) else {}
        language_key = _normalize(metadata.get('language', ''))
        genre_key = _normalize(metadata.get('genre') or metadata.get('category', ''))
        if artist_key:
            artist[artist_key] += 24
        if album_key:
            album[album_key] += 2
        if language_key:
            language[language_key] += 0.5
        if genre_key:
            genre[genre_key] += 18

    # Completion, skip, like and dislike remain event-level signals.
    for event in events:
        age_days = max(0.0, (now - event.created_at).total_seconds() / 86400.0)
        recency = max(0.25, 1.0 - age_days / 45.0)
        weight = {'play': 1, 'complete': 4, 'like': 10, 'skip': -6, 'dislike': -12}.get(event.event_type, 0)
        weighted = weight * recency
        artist_key = _normalize(event.artist)
        album_key = _normalize(event.album)
        language_key = _normalize((event.metadata or {}).get('language', '')) if isinstance(event.metadata, dict) else ''
        genre_key = _normalize((event.metadata or {}).get('genre', '')) if isinstance(event.metadata, dict) else ''
        if artist_key:
            artist[artist_key] += weighted * 1.35
            recent_artist[artist_key] += recency
        if album_key:
            album[album_key] += weighted
        if language_key:
            language[language_key] += weighted * 0.8
        if genre_key:
            genre[genre_key] += weighted * 3.2
        if event.song_id and event.event_type in ('like', 'dislike'):
            seen[event.song_id] += 1

    current = current or {}
    current_artist = _normalize(current.get('artist'))
    current_album = _normalize(current.get('album'))
    current_language = _normalize(current.get('language'))
    current_genre = _normalize(current.get('genre') or current.get('category'))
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
        candidate_genre = _normalize(candidate.get('genre') or candidate.get('category'))
        candidate_duration = _safe_float(candidate.get('duration'))
        candidate_tempo = _safe_float(candidate.get('tempo'))

        # Historical taste is the primary signal; current-track similarity
        # is a secondary nudge, not a reason to turn every queue into a
        # same-artist or same-search-results playlist.
        score = (
            artist[candidate_artist] * 4.5
            + language[candidate_language] * 0.9
            + genre[candidate_genre] * 3.0
            - album[candidate_album] * 0.15
            + likes[song_id] * 45
            - dislikes[song_id] * 35
            - min(seen[song_id], 8) * 9
            + min(_safe_float(candidate.get('popularity')), 1000000) / 1000000 * 3
        )

        # Language is a supporting preference. Repeated listening, likes and
        # genre affinity are stronger signals than the current track language.
        if current_language and candidate_language:
            score += 8 if current_language == candidate_language else -5
        elif current_language and not candidate_language:
            score -= 1
        if current_genre and candidate_genre:
            score += 16 if current_genre == candidate_genre else 0
        if current_tempo > 0 and candidate_tempo > 0:
            score += max(0.0, 12.0 - abs(current_tempo - candidate_tempo) * 0.25)
        elif current_duration > 0 and candidate_duration > 0:
            score += max(0.0, 8.0 - abs(current_duration - candidate_duration) * 0.05)
        if song_id in liked_ids:
            score += 24
        if candidate_artist and candidate_artist == current_artist:
            score += 2
        if candidate_album and candidate_album == current_album:
            score -= 22
        if candidate_artist:
            score -= min(recent_artist[candidate_artist], 8) * 1.5
        if dislikes[song_id] > 0:
            continue

        # A discovery bonus prevents the current artist from monopolizing
        # recommendations. Small randomization avoids an identical queue
        # ordering on every refill without overriding meaningful taste signals.
        if candidate_artist and candidate_artist != current_artist:
            score += 7
        score += random.uniform(-2.0, 2.0)
        ranked.append((score, candidate))

    ranked.sort(key=lambda item: item[0], reverse=True)

    selected = []
    artist_counts = Counter()
    album_counts = Counter()
    language_counts = Counter()
    max_per_artist = max(2, min(3, (limit + 7) // 12))
    # Do not force language diversity when the listener has a clear
    # preferred language; allow the queue to remain strongly language-focused.
    max_per_language = limit

    # Round-robin selection keeps the final queue mixed rather than taking
    # all highest-scoring songs from one singer or one language.
    for _, candidate in ranked:
        candidate_artist = _normalize(candidate.get('artist'))
        candidate_album = _normalize(candidate.get('album'))
        candidate_language = _normalize(candidate.get('language'))
        if candidate_artist and artist_counts[candidate_artist] >= max_per_artist:
            continue
        if candidate_album and album_counts[candidate_album] >= 2:
            continue
        if candidate_language and language_counts[candidate_language] >= max_per_language:
            continue
        selected.append(candidate)
        if candidate_artist:
            artist_counts[candidate_artist] += 1
        if candidate_album:
            album_counts[candidate_album] += 1
        if candidate_language:
            language_counts[candidate_language] += 1
        if len(selected) >= limit:
            return selected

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


def _build_filtered_queue(user, current, supplied_queue, limit, supplied_candidates=None):
    recent_generated = _recent_generated_songs(user)
    blocked_songs = _song_list(supplied_queue) + recent_generated
    candidates, enriched_current = _discover_candidates(user, current, supplied_candidates or [])
    filtered = _filter_candidates(candidates, blocked_songs, enriched_current)

    recommendations = _rank_candidates(
        user,
        filtered,
        limit,
        current=enriched_current,
    )

    # Ranking can select candidates from the filtered pool without reintroducing
    # duplicates. The backend performs the final queue-level filter again so the
    # client receives an already-clean queue.
    recommendations = _filter_candidates(
        recommendations,
        blocked_songs,
        enriched_current,
    )

    if len(recommendations) < limit:
        blocked = blocked_songs + recommendations
        for page in range(4, 7):
            preferred_language = _text(enriched_current.get('language'))
            taste_history = ListeningHistory.objects.filter(user=user).order_by('-play_count', '-last_played_at')[:8] if user and getattr(user, 'is_authenticated', False) else []
            liked_taste = LikedSong.objects.filter(user=user).order_by('-liked_at')[:8] if user and getattr(user, 'is_authenticated', False) else []
            taste_queries = []
            for row in liked_taste:
                if row.artist:
                    taste_queries.append(row.artist)
                metadata = row.metadata if isinstance(row.metadata, dict) else {}
                genre_name = _text(metadata.get('genre') or metadata.get('category'))
                if genre_name:
                    taste_queries.append(genre_name + ' music')
            for row in taste_history:
                if row.artist:
                    taste_queries.append(row.artist)
                metadata = row.metadata if isinstance(row.metadata, dict) else {}
                genre_name = _text(metadata.get('genre') or metadata.get('category'))
                if genre_name:
                    taste_queries.append(genre_name + ' music')
            queries = list(dict.fromkeys(taste_queries))[:8]
            queries += [_text(enriched_current.get('artist'))]
            if preferred_language:
                queries.append(preferred_language + ' songs')
            if not queries:
                queries = ['popular songs']
            extra = []
            for query in queries:
                if not query.strip():
                    continue
                extra.extend(_fetch_search(query.strip(), page, 40))
            filtered_extra = _filter_candidates(extra, blocked, enriched_current)
            if filtered_extra:
                recommendations.extend(
                    _rank_candidates(
                        user,
                        filtered_extra,
                        limit - len(recommendations),
                        current=enriched_current,
                    )
                )
                recommendations = _filter_candidates(
                    recommendations,
                    blocked_songs,
                    enriched_current,
                )
            if len(recommendations) >= limit:
                break

    return recommendations[:limit], enriched_current


class RecommendationView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        if not service_map()['recommendations'].enabled:
            return Response({'recommendations': [], 'queue': [], 'disabled': True})

        current = request.data.get('current') or {}
        candidates = request.data.get('candidates', [])
        supplied_queue = request.data.get('queue', [])
        if not isinstance(candidates, list):
            candidates = []
        if not isinstance(supplied_queue, list):
            supplied_queue = []
        try:
            limit = max(30, min(int(request.data.get('limit', 30)), 50))
        except (TypeError, ValueError):
            limit = 30
        recommendations, _ = _build_filtered_queue(
            request.user, current, supplied_queue, limit,
            supplied_candidates=candidates,
        )
        return Response({'recommendations': recommendations, 'queue': recommendations})


class NextSongView(APIView):
    # Public discovery is available before login; authenticated requests are
    # personalized from listening history, likes and dislikes.
    permission_classes = [AllowAny]

    def post(self, request):
        if not service_map()['recommendations'].enabled:
            return Response({'recommendations': [], 'queue': [], 'disabled': True})

        current = request.data.get('current') or {}
        supplied_candidates = request.data.get('candidates', [])
        if not isinstance(supplied_candidates, list):
            supplied_candidates = []
        supplied_queue = request.data.get('queue', [])
        if not isinstance(supplied_queue, list):
            supplied_queue = []

        try:
            requested_limit = int(request.data.get('limit', 30))
        except (TypeError, ValueError):
            requested_limit = 30

        limit = max(30, min(requested_limit, 50))
        recommendations, enriched_current = _build_filtered_queue(
            request.user,
            current,
            supplied_queue,
            limit,
            supplied_candidates=supplied_candidates,
        )

        return Response({
            'recommendations': recommendations,
            'queue': recommendations,
            'count': len(recommendations),
            'requested': limit,
            'has_more': len(recommendations) >= limit,
            'source': 'backend_filtered',
            'filtered_by': [
                'current_queue',
                'recently_generated',
                'duplicate_track_family',
                'listening_history',
                'likes_dislikes',
                'artist_diversity',
                'language_diversity',
                'genre_category_relevance',
            ],
        })
