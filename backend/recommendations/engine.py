"""Small, bounded recommendation engine for Loopin.

Discovery, taste scoring and queue filtering live here; API views only validate
input and serialize the result. Provider calls are deliberately capped and run
concurrently so queue refills cannot block playback for dozens of seconds.
"""
from collections import Counter
from datetime import timedelta
from concurrent.futures import ThreadPoolExecutor, as_completed
import re

import requests
from django.utils import timezone

from catalog.music_api import _song as catalog_song
from listening.models import LikedSong, ListeningEvent, ListeningHistory


JIOSAAVN_URL = "https://www.jiosaavn.com/api.php"
REQUEST_TIMEOUT = 4
MAX_DISCOVERY_QUERIES = 6
RESULTS_PER_QUERY = 25
RECENTLY_GENERATED_HOURS = 3


def _text(value):
    return str(value or "").strip()


def _normalize(value):
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", _text(value).lower())).strip()


def _number(value):
    try:
        return float(value or 0)
    except (TypeError, ValueError):
        return 0.0


def _song_from_raw(raw):
    if not isinstance(raw, dict):
        return None
    song = catalog_song(raw)
    if not song:
        return None
    more = raw.get("more_info") if isinstance(raw.get("more_info"), dict) else {}
    song.update({
        "language": _text(raw.get("language") or more.get("language")),
        "genre": _text(
            raw.get("genre") or raw.get("genres") or raw.get("category")
            or more.get("genre") or more.get("genres") or more.get("category")
        ),
        "category": _text(
            raw.get("genre") or raw.get("genres") or raw.get("category")
            or more.get("genre") or more.get("genres") or more.get("category")
        ),
        "tempo": _number(raw.get("tempo") or more.get("tempo") or more.get("bpm")),
        "popularity": _number(raw.get("play_count") or raw.get("playcount")),
    })
    return song


def _fetch_candidates(query):
    if not query:
        return []
    try:
        response = requests.get(
            JIOSAAVN_URL,
            params={
                "__call": "search.getResults",
                "q": query,
                "n": RESULTS_PER_QUERY,
                "p": 1,
                "_format": "json",
                "_marker": "0",
                "cc": "in",
                "ctx": "web6dot0",
                "api_version": "4",
            },
            headers={"User-Agent": "Mozilla/5.0"},
            timeout=REQUEST_TIMEOUT,
        )
        response.raise_for_status()
        data = response.json()
        rows = data.get("results", []) if isinstance(data, dict) else []
        if not isinstance(rows, list) and isinstance(data.get("songs"), dict):
            rows = data["songs"].get("data", [])
        return [song for raw in rows if (song := _song_from_raw(raw))]
    except (requests.RequestException, ValueError, TypeError):
        return []


def _taste_queries(user, current):
    history = list(
        ListeningHistory.objects.filter(user=user)
        .only("artist", "play_count", "metadata", "last_played_at")
        .order_by("-last_played_at")[:100]
    )
    likes = list(
        LikedSong.objects.filter(user=user)
        .only("artist", "metadata")
        .order_by("-liked_at")[:50]
    )

    artists = Counter()
    genres = Counter()
    languages = Counter()
    for row in history:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        recency_days = max(
            0.0, (timezone.now() - row.last_played_at).total_seconds() / 86400
        )
        weight = max(0.2, 1.0 - recency_days / 45) * max(1, min(row.play_count, 20))
        if row.artist:
            artists[_text(row.artist)] += weight
        genre = _text(metadata.get("genre") or metadata.get("category"))
        language = _text(metadata.get("language"))
        if genre:
            genres[genre] += weight
        if language:
            languages[language] += weight

    for row in likes:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        if row.artist:
            artists[_text(row.artist)] += 12
        genre = _text(metadata.get("genre") or metadata.get("category"))
        language = _text(metadata.get("language"))
        if genre:
            genres[genre] += 8
        if language:
            languages[language] += 2

    queries = []
    def add(value):
        value = _text(value)
        key = _normalize(value)
        if value and key and key not in {_normalize(item) for item in queries}:
            queries.append(value)

    add(current.get("artist"))
    current_genre = _text(current.get("genre") or current.get("category"))
    current_language = _text(current.get("language"))
    if current_genre:
        add(current_genre + " music")
    if current_language:
        add(current_language + " songs")
    for value, _ in artists.most_common(2):
        add(value)
    for value, _ in genres.most_common(1):
        add(value + " music")
    preferred_language = current_language or (
        languages.most_common(1)[0][0] if languages else ""
    )
    if preferred_language:
        add("popular " + preferred_language + " songs")
    if not queries:
        add("popular songs")
    return queries[:MAX_DISCOVERY_QUERIES]


def _discover(user, current, supplied):
    candidates = {}
    for item in supplied:
        if isinstance(item, dict) and _text(item.get("id")):
            candidates[_text(item["id"])] = dict(item)

    queries = _taste_queries(user, current) if user and user.is_authenticated else [
        "popular music", "trending music"
    ]
    # A fixed worker cap bounds latency and avoids serial provider round-trips.
    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(_fetch_candidates, query) for query in queries]
        for future in as_completed(futures):
            for song in future.result():
                candidates.setdefault(_text(song.get("id")), song)
    return list(candidates.values())


def _is_same_track(left, right):
    left_id, right_id = _text(left.get("id")), _text(right.get("id"))
    if left_id and left_id == right_id:
        return True
    left_title, right_title = _normalize(left.get("title")), _normalize(right.get("title"))
    left_artist, right_artist = _normalize(left.get("artist")), _normalize(right.get("artist"))
    # Do not collapse different artists' recordings merely because their titles match.
    return bool(left_title and left_title == right_title and left_artist and left_artist == right_artist)


def _blocked_songs(user, queue, current):
    blocked = [item for item in queue if isinstance(item, dict)]
    if isinstance(current, dict) and current.get("id"):
        blocked.append(current)
    if user and user.is_authenticated:
        cutoff = timezone.now() - timedelta(hours=RECENTLY_GENERATED_HOURS)
        generated = ListeningEvent.objects.filter(
            user=user, event_type="queue_generate", created_at__gte=cutoff
        ).only("song_id", "title", "artist")
        blocked.extend({
            "id": row.song_id, "title": row.title, "artist": row.artist
        } for row in generated if row.song_id)
    unique = []
    for song in blocked:
        if not any(_is_same_track(song, existing) for existing in unique):
            unique.append(song)
    return unique


def _rank(user, candidates, current, limit):
    history = []
    likes = []
    dislikes = set()
    if user and user.is_authenticated:
        history = list(
            ListeningHistory.objects.filter(user=user)
            .only("song_id", "artist", "play_count", "completion_count", "skip_count",
                  "metadata", "last_played_at")
            .order_by("-last_played_at")[:300]
        )
        likes = list(
            LikedSong.objects.filter(user=user)
            .only("song_id", "artist", "metadata")[:150]
        )
        dislikes = set(
            ListeningEvent.objects.filter(user=user, event_type="dislike")
            .values_list("song_id", flat=True).distinct()
        )

    artist_score, genre_score, language_score = Counter(), Counter(), Counter()
    seen = Counter()
    now = timezone.now()
    for row in history:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        age = max(0.0, (now - row.last_played_at).total_seconds() / 86400)
        recency = max(0.2, 1.0 - age / 60)
        weight = (min(row.play_count, 20) + min(row.completion_count, 10) * 1.5
                  - min(row.skip_count, 10)) * recency
        artist = _normalize(row.artist)
        genre = _normalize(metadata.get("genre") or metadata.get("category"))
        language = _normalize(metadata.get("language"))
        if artist:
            artist_score[artist] += weight
        if genre:
            genre_score[genre] += weight
        if language:
            language_score[language] += weight
        seen[row.song_id] += row.play_count

    liked_ids = set()
    for row in likes:
        liked_ids.add(row.song_id)
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        if row.artist:
            artist_score[_normalize(row.artist)] += 12
        genre = _normalize(metadata.get("genre") or metadata.get("category"))
        language = _normalize(metadata.get("language"))
        if genre:
            genre_score[genre] += 8
        if language:
            language_score[language] += 2

    current_artist = _normalize(current.get("artist"))
    current_album = _normalize(current.get("album"))
    current_genre = _normalize(current.get("genre") or current.get("category"))
    current_language = _normalize(current.get("language"))
    current_tempo = _number(current.get("tempo"))

    ranked = []
    seen_ids = set()
    for song in candidates:
        song_id = _text(song.get("id"))
        if not song_id or song_id in seen_ids or song_id in dislikes:
            continue
        seen_ids.add(song_id)
        artist = _normalize(song.get("artist"))
        album = _normalize(song.get("album"))
        genre = _normalize(song.get("genre") or song.get("category"))
        language = _normalize(song.get("language"))
        tempo = _number(song.get("tempo"))

        score = (
            artist_score[artist] * 2.2
            + genre_score[genre] * 2.0
            + language_score[language] * 1.2
            + min(_number(song.get("popularity")), 1_000_000) / 1_000_000 * 3
            - min(seen[song_id], 10) * 1.5
        )
        if song_id in liked_ids:
            score += 20
        if current_language and language:
            score += 10 if current_language == language else -3
        if current_genre and genre:
            score += 8 if current_genre == genre else 0
        if current_artist and artist == current_artist:
            score += 2
        elif artist:
            score += 3
        if current_album and album == current_album:
            score -= 12
        if current_tempo and tempo:
            score += max(0, 5 - abs(current_tempo - tempo) * 0.1)
        ranked.append((score, song))

    ranked.sort(key=lambda item: item[0], reverse=True)

    selected, artist_counts, album_counts = [], Counter(), Counter()
    for _, song in ranked:
        artist = _normalize(song.get("artist"))
        album = _normalize(song.get("album"))
        if artist and artist_counts[artist] >= 2:
            continue
        if album and album_counts[album] >= 2:
            continue
        selected.append(song)
        if artist:
            artist_counts[artist] += 1
        if album:
            album_counts[album] += 1
        if len(selected) >= limit:
            break

    # Relax diversity limits only when the candidate pool is too small.
    if len(selected) < limit:
        selected_ids = {_text(song.get("id")) for song in selected}
        for _, song in ranked:
            song_id = _text(song.get("id"))
            if song_id in selected_ids:
                continue
            selected.append(song)
            selected_ids.add(song_id)
            if len(selected) >= limit:
                break
    return selected


def build_recommendations(user, current, queue, supplied_candidates, limit):
    current = current if isinstance(current, dict) else {}
    queue = queue if isinstance(queue, list) else []
    supplied_candidates = supplied_candidates if isinstance(supplied_candidates, list) else []

    candidates = _discover(user, current, supplied_candidates)
    blocked = _blocked_songs(user, queue, current)
    filtered = [
        song for song in candidates
        if isinstance(song, dict)
        and _text(song.get("id"))
        and not any(_is_same_track(song, blocked_song) for blocked_song in blocked)
    ]
    return _rank(user, filtered, current, limit)
