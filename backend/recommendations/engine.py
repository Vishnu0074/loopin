"""Small, bounded recommendation engine for Loopin.

Discovery, taste scoring and queue filtering live here; API views only validate
input and serialize the result. Provider calls are deliberately capped and run
concurrently so queue refills cannot block playback for dozens of seconds.
"""
from collections import Counter
from datetime import timedelta
import html
import math
import random
from concurrent.futures import ThreadPoolExecutor, as_completed
import re
import logging
from difflib import SequenceMatcher

import requests
from django.utils import timezone

from accounts.models import UserProfile
from catalog.policy import is_blocked_album
from listening.models import LikedSong, ListeningEvent, ListeningHistory


YOUTUBE_MUSIC_URL = "https://music.youtube.com/youtubei/v1/search"
YOUTUBE_MUSIC_API_KEY = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
REQUEST_TIMEOUT = 8
MAX_DISCOVERY_QUERIES = 10
RESULTS_PER_QUERY = 40
RECENTLY_GENERATED_HOURS = 0.5
RECENTLY_PLAYED_DAYS = 14
logger = logging.getLogger(__name__)


def _text(value):
    return html.unescape(str(value or "")).strip()


def _normalize(value):
    return re.sub(r"\s+", " ", re.sub(r"[^\w\s]", " ", _text(value).lower(), flags=re.UNICODE)).strip()


def _split_artists(value):
    """Split a collaboration credit string into individual artist names."""
    cleaned = re.sub(r"\b(feat(?:uring)?|ft)\.?\b", ",", _text(value), flags=re.IGNORECASE)
    parts = [part.strip() for part in re.split(r"[,&]+", cleaned)]
    seen = []
    seen_keys = set()
    for part in parts:
        key = _normalize(part)
        if key and key not in seen_keys:
            seen_keys.add(key)
            seen.append(part)
    return seen


def _core_title(value):
    """Normalize a title while stripping parenthetical edition/film tags."""
    stripped = re.sub(r"[\(\[].*?[\)\]]", " ", _text(value))
    core = _normalize(stripped)
    return core or _normalize(value)


def _artist_tokens(value):
    # Provider artist fields may include collaborations or reordered credits.
    # Compare meaningful artist-name tokens rather than requiring the entire
    # comma-separated credit string to be identical.
    value = re.sub(r"\b(feat(?:uring)?|ft)\.?\b", ",", _text(value).lower())
    return {
        token for token in re.findall(r"[^\W_]+", value, flags=re.UNICODE)
        if len(token) > 1 and token not in {"the", "and"}
    }


def _number(value):
    try:
        return float(value or 0)
    except (TypeError, ValueError):
        return 0.0


def _walk(value, key):
    if isinstance(value, dict):
        if key in value:
            yield value[key]
        for child in value.values():
            yield from _walk(child, key)
    elif isinstance(value, list):
        for child in value:
            yield from _walk(child, key)


def _renderer_text(value):
    if not isinstance(value, dict):
        return _text(value)
    runs = value.get("runs")
    if isinstance(runs, list):
        return "".join(_text(run.get("text")) for run in runs if isinstance(run, dict))
    return _text(value.get("simpleText"))


def _column_text(column):
    if not isinstance(column, dict):
        return ""
    renderer = (
        column.get("musicResponsiveListItemFlexColumnRenderer")
        or column.get("musicResponsiveListItemFixedColumnRenderer")
    )
    return _renderer_text(renderer.get("text")) if isinstance(renderer, dict) else ""


def _find_video_id(item):
    playlist = item.get("playlistItemData")
    if isinstance(playlist, dict) and playlist.get("videoId"):
        return _text(playlist.get("videoId"))
    for endpoint in _walk(item, "watchEndpoint"):
        video_id = _text(endpoint.get("videoId"))
        if video_id:
            return video_id
    return ""


def _thumbnail_url(value):
    for thumbnail in _walk(value, "thumbnails"):
        if isinstance(thumbnail, list):
            rows = [
                row for row in thumbnail
                if isinstance(row, dict) and _text(row.get("url"))
            ]
            if not rows:
                continue

            def resolution(row):
                try:
                    width = int(row.get("width") or 0)
                    height = int(row.get("height") or 0)
                except (TypeError, ValueError):
                    width = height = 0
                if width > 0 and height > 0:
                    return width * height
                match = re.search(r"w(\d+)-h(\d+)", _text(row.get("url")))
                if match:
                    return int(match.group(1)) * int(match.group(2))
                return 0

            # YouTube normally orders thumbnails from small to large, but
            # renderer responses are not consistent. Prefer actual dimensions
            # and retain list order only when dimensions are unavailable.
            indexed = list(enumerate(rows))
            best = max(indexed, key=lambda item: (resolution(item[1]), item[0]))
            return _text(best[1].get("url"))
    return ""


def _duration_seconds(value):
    parts = _text(value).split(":")
    try:
        numbers = [int(part) for part in parts]
        if len(numbers) == 2:
            return numbers[0] * 60 + numbers[1]
        if len(numbers) == 3:
            return numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
    except (TypeError, ValueError):
        pass
    return 0


def _fetch_candidates(query, page=1):
    """Search YouTube Music WEB_REMIX and normalize song result renderers.

    This endpoint is undocumented and may change. It returns metadata only;
    audio stream resolution remains a client-side playback concern.
    """
    if not query:
        return []
    try:
        from datetime import datetime

        date = datetime.now().strftime("%Y%m%d")
        response = requests.post(
            YOUTUBE_MUSIC_URL,
            params={"alt": "json", "key": YOUTUBE_MUSIC_API_KEY},
            json={
                "context": {
                    "client": {
                        "clientName": "WEB_REMIX",
                        "clientVersion": f"1.{date}.01.00",
                        "hl": "en",
                        "gl": "IN",
                    },
                    "user": {},
                },
                "query": query,
                "params": "EgWKAQIIAWoMEA4QChADEAQQCRAF",
            },
            headers={
                "User-Agent": "Mozilla/5.0",
                "Origin": "https://music.youtube.com",
                "Content-Type": "application/json",
                "Accept": "*/*",
            },
            timeout=REQUEST_TIMEOUT,
        )
        response.raise_for_status()
        data = response.json()
        results = []
        seen = set()
        for item in _walk(data, "musicResponsiveListItemRenderer"):
            video_id = _find_video_id(item)
            if not video_id or video_id in seen:
                continue
            columns = item.get("flexColumns") or []
            title = _column_text(columns[0]) if columns else ""
            subtitle = _column_text(columns[1]) if len(columns) > 1 else ""
            if not title:
                continue
            parts = [part.strip() for part in subtitle.split("•") if part.strip()]
            artist = parts[0] if parts else "Unknown Artist"
            album = parts[1] if len(parts) > 1 else ""
            fixed = item.get("fixedColumns") or []
            duration = _column_text(fixed[0]) if fixed else ""
            song = {
                "id": f"ytm:{video_id}",
                "title": title,
                "artist": artist,
                "album": album,
                "image_url": _thumbnail_url(item),
                "media_url": "",
                "language": "",
                "genre": "YouTube Music",
                "category": "YouTube Music",
                "tempo": 0,
                "popularity": 0,
                "duration_seconds": _duration_seconds(duration),
            }
            results.append(song)
            seen.add(video_id)
            if len(results) >= RESULTS_PER_QUERY:
                break
        return results
    except (requests.RequestException, ValueError, TypeError, KeyError):
        logger.exception("YouTube Music discovery failed for query: %s", query)
        return []


def _recommendation_reset_at(user):
    if not user or not user.is_authenticated:
        return None
    try:
        return user.profile.recommendation_reset_at
    except Exception:
        return None


def _taste_queries(user, current, preference_weight=0.20):
    reset_at = _recommendation_reset_at(user)
    history_qs = ListeningHistory.objects.filter(user=user)
    likes_qs = LikedSong.objects.filter(user=user)
    if reset_at:
        history_qs = history_qs.filter(last_played_at__gt=reset_at)
        likes_qs = likes_qs.filter(liked_at__gt=reset_at)
    history = list(
        history_qs
        .only("artist", "play_count", "completion_count", "skip_count", "early_skip_count", "late_skip_count", "metadata", "last_played_at")
        .order_by("-last_played_at")[:100]
    )
    likes = list(
        likes_qs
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
        # Repeated plays express taste, but must have diminishing returns.
        weight = max(0.0, 1.0 - recency_days / 60) * (
            min(math.log1p(row.play_count), 3.0)
            + min(row.completion_count, 5) * 0.30
            - min(getattr(row, 'early_skip_count', 0), 8) * 0.80
            - max(0, row.skip_count - getattr(row, 'early_skip_count', 0) - getattr(row, 'late_skip_count', 0)) * 0.25
            + min(getattr(row, 'late_skip_count', 0), 5) * 0.05
        )
        # Skipped-heavy tracks should not become discovery queries merely
        # because they are recent. Keep only positive listening affinity.
        if weight > 0:
            for artist_name in _split_artists(row.artist):
                artists[artist_name] += weight
            genre = _text(metadata.get("genre") or metadata.get("category"))
            language = _text(metadata.get("language"))
            if genre:
                genres[genre] += weight
            if language:
                languages[language] += weight

    for row in likes:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        for artist_name in _split_artists(row.artist):
            artists[artist_name] += 2.5
        genre = _text(metadata.get("genre") or metadata.get("category"))
        language = _text(metadata.get("language"))
        if genre:
            genres[genre] += 3.5
        if language:
            languages[language] += 1.5

    queries = []
    def add(value):
        value = _text(value)
        key = _normalize(value)
        if value and key and key not in {_normalize(item) for item in queries}:
            queries.append(value)

    current_artist = _text(current.get("artist"))
    current_artists = _split_artists(current_artist)
    preferred_artists = []
    preferred_languages = []
    if user and user.is_authenticated:
        try:
            preferred_artists = list(user.profile.preferred_artists or [])
            preferred_languages = list(user.profile.preferred_languages or [])
        except UserProfile.DoesNotExist:
            pass
    # Discovery is deliberately anchored to artist, genre and language.
    # Searching the active title causes covers/renditions and unrelated songs
    # with similar names to dominate the queue.
    for artist_name in current_artists[:2]:
        add(artist_name)
    if len(current_artists) <= 1:
        add(current_artist)
    # Keep onboarding preferences in the discovery pool, but do not let them
    # crowd out artists and styles learned from actual listening behaviour.
    preferred_artist_limit = 4 if preference_weight >= 0.5 else 2
    preferred_language_limit = 3 if preference_weight >= 0.5 else 2
    for artist_name in preferred_artists[:preferred_artist_limit]:
        add(artist_name)
    for lang in preferred_languages[:preferred_language_limit]:
        add(f"{lang} songs")
    current_genre = _text(current.get("genre") or current.get("category"))
    current_language = _text(current.get("language"))
    if current_genre:
        add(current_genre + " music")
    primary_artist = current_artists[0] if current_artists else current_artist
    if primary_artist and current_language:
        add(primary_artist + " " + current_language + " songs")
    # Historical signals are the primary source for Loopin Mix discovery.
    # Language is included here as well as in profile preferences so the Mix
    # can learn a listener's language habits even without onboarding choices.
    for value, _ in artists.most_common(4):
        add(value)
    for value, _ in genres.most_common(2):
        add(value + " music")
    for value, _ in languages.most_common(2):
        add(value + " songs")
    # Do not use language-only or trending searches for regular recommendations.
    # They repeatedly return the same chart-heavy pool regardless of taste.
    return queries[:MAX_DISCOVERY_QUERIES]


def _discover(user, current, supplied, preference_weight=0.20):
    candidates = {}
    for item in supplied:
        if isinstance(item, dict) and _text(item.get("id")):
            candidates[_text(item["id"])] = dict(item)

    if user and user.is_authenticated:
        queries = _taste_queries(user, current, preference_weight=preference_weight)
        # Include a small familiar pool so liked tracks can reappear without
        # depending on a provider text search to rediscover their exact IDs.
        liked_rows_qs = LikedSong.objects.filter(user=user)
        reset_at = _recommendation_reset_at(user)
        if reset_at:
            liked_rows_qs = liked_rows_qs.filter(liked_at__gt=reset_at)
        liked_rows = liked_rows_qs.order_by("-liked_at")[:20]
        for row in liked_rows:
            metadata = row.metadata if isinstance(row.metadata, dict) else {}
            song = {
                "id": row.song_id, "title": row.title, "artist": row.artist,
                "album": row.album, "image_url": row.image_url,
                "language": _text(metadata.get("language")),
                "genre": _text(metadata.get("genre") or metadata.get("category")),
                "tempo": _number(metadata.get("tempo")),
                "_discovery_queries": ["liked songs"],
            }
            candidates.setdefault(row.song_id, song)
    else:
        # Guest listeners still deserve track-related discovery. Previously
        # guests searched only generic trending music, which the strict
        # current-track filter then rejected almost entirely.
        queries = []
        for artist_name in _split_artists(current.get("artist"))[:2]:
            if _normalize(artist_name) not in {_normalize(item) for item in queries}:
                queries.append(artist_name)
        genre_query = (
            (str(current.get("genre") or current.get("category")).strip() + " music")
            if current.get("genre") or current.get("category") else ""
        )
        if genre_query and _normalize(genre_query) not in {_normalize(item) for item in queries}:
            queries.append(genre_query)
        queries = queries[:MAX_DISCOVERY_QUERIES]
    # When Discover is opened with an empty seed and no taste signals yet
    # (guests or brand-new accounts), fall back to general discovery queries.
    if not queries and not any(_text(current.get(k)) for k in ("id", "title", "artist", "genre", "category")):
        queries = ["top hits", "trending songs"]
    # WEB_REMIX search does not expose a stable page-number parameter.
    # Keep provider calls bounded and vary query seeds using listening taste.
    # A fixed worker cap bounds latency and avoids serial provider round-trips.
    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = {
            pool.submit(_fetch_candidates, query): query
            for query in queries
        }
        for future in as_completed(futures):
            query = futures[future]
            try:
                rows = future.result()
            except Exception:
                logger.exception("Recommendation discovery query failed: %s", query)
                continue
            logger.info(
                "YouTube Music discovery query returned %d tracks: %s",
                len(rows), query
            )
            for song in rows:
                song_id = _text(song.get("id"))
                if not song_id:
                    continue
                existing = candidates.get(song_id)
                if existing is None:
                    existing = dict(song)
                    existing["_discovery_queries"] = []
                    candidates[song_id] = existing
                queries_for_song = existing.setdefault("_discovery_queries", [])
                if query not in queries_for_song:
                    queries_for_song.append(query)
    logger.info("Recommendation discovery collected %d unique candidates from %d queries", len(candidates), len(queries))
    return list(candidates.values())


def _is_devotional(song):
    """Conservative category inference when provider genre metadata is sparse."""
    text = _normalize(" ".join((
        _text(song.get("genre")), _text(song.get("category")),
        _text(song.get("title")), _text(song.get("album")),
    )))
    terms = (
        "devotional", "bhakti", "bhajan", "keerthanam", "keerthana",
        "stotram", "stotra", "mantra", "suprabhatam", "aarti",
        "namavali", "harivarasanam", "ayyappa", "krishna bhajan",
        "devi songs", "christian devotional", "islamic devotional",
    )
    return any(term in text for term in terms)


def _is_same_track(left, right):
    left_id, right_id = _text(left.get("id")), _text(right.get("id"))
    if left_id and left_id == right_id:
        return True
    left_title, right_title = _normalize(left.get("title")), _normalize(right.get("title"))
    left_artist, right_artist = _normalize(left.get("artist")), _normalize(right.get("artist"))
    # Do not collapse different artists' recordings merely because their titles match.
    return bool(left_title and left_title == right_title and left_artist and left_artist == right_artist)


def _blocked_songs(user, queue, current):
    # Recently played and liked songs are ranking signals, not hard exclusions.
    # Keep queue-generated tracks blocked briefly to avoid immediate repeats.
    blocked = [item for item in queue if isinstance(item, dict)]
    if isinstance(current, dict) and current.get("id"):
        blocked.append(current)
    if user and user.is_authenticated:
        generated_cutoff = timezone.now() - timedelta(hours=RECENTLY_GENERATED_HOURS)
        generated = ListeningEvent.objects.filter(
            user=user, event_type="queue_generate", created_at__gte=generated_cutoff
        ).only("song_id", "title", "artist")
        blocked.extend({
            "id": row.song_id, "title": row.title, "artist": row.artist
        } for row in generated if row.song_id)
    unique = []
    for song in blocked:
        if not any(_is_same_track(song, existing) for existing in unique):
            unique.append(song)
    return unique


def _rank(user, candidates, current, limit, preference_weight=0.20):
    history = []
    likes = []
    if user and user.is_authenticated:
        reset_at = _recommendation_reset_at(user)
        history_qs = ListeningHistory.objects.filter(user=user)
        likes_qs = LikedSong.objects.filter(user=user)
        if reset_at:
            history_qs = history_qs.filter(last_played_at__gt=reset_at)
            likes_qs = likes_qs.filter(liked_at__gt=reset_at)
        history = list(
            history_qs.only("song_id", "artist", "play_count", "completion_count", "skip_count",
                            "early_skip_count", "late_skip_count", "metadata", "last_played_at")
            .order_by("-last_played_at")[:300]
        )
        likes = list(likes_qs.only("song_id", "artist", "metadata")[:150])

    artist_score, genre_score, language_score = Counter(), Counter(), Counter()
    short_artist_score, short_genre_score, short_language_score = Counter(), Counter(), Counter()
    seen = Counter()
    last_played = {}
    now = timezone.now()
    for row in history:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        age = max(0.0, (now - row.last_played_at).total_seconds() / 86400)
        recency = 0.5 ** (age / 45.0)
        early_skips = getattr(row, 'early_skip_count', 0)
        late_skips = getattr(row, 'late_skip_count', 0)
        middle_skips = max(0, row.skip_count - early_skips - late_skips)
        signal = (min(math.log1p(row.play_count), 3.0)
                  + min(row.completion_count, 5) * 0.30
                  - min(early_skips, 8) * 0.80
                  - min(middle_skips, 8) * 0.25
                  + min(late_skips, 5) * 0.05)
        weight = signal * recency
        short_weight = signal * (0.5 ** (age / 1.5))
        artist = _normalize(row.artist)
        artist_parts = [_normalize(a) for a in _split_artists(row.artist) if _normalize(a)]
        genre = _normalize(metadata.get("genre") or metadata.get("category"))
        language = _normalize(metadata.get("language"))
        for part in artist_parts or ([artist] if artist else []):
            artist_score[part] += weight
            short_artist_score[part] += short_weight
        if genre:
            genre_score[genre] += weight
            short_genre_score[genre] += short_weight
        if language:
            language_score[language] += weight
            short_language_score[language] += short_weight
        seen[row.song_id] += row.play_count
        last_played[row.song_id] = age

    liked_ids = {row.song_id for row in likes}
    for row in likes:
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        # A like indicates a broad preference for an artist/style; it should
        # never make the exact liked track dominate the next-up queue.
        for part in (_normalize(a) for a in _split_artists(row.artist)):
            if part:
                artist_score[part] += 2.5
        genre = _normalize(metadata.get("genre") or metadata.get("category"))
        language = _normalize(metadata.get("language"))
        if genre:
            genre_score[genre] += 3.5
        if language:
            language_score[language] += 1.5

    current_artist = _normalize(current.get("artist"))
    current_album = _normalize(current.get("album"))
    current_genre = _normalize(current.get("genre") or current.get("category"))
    current_language = _normalize(current.get("language"))
    current_tempo = _number(current.get("tempo"))
    preferred_languages = []
    preferred_artists = set()
    if user and user.is_authenticated:
        try:
            profile = user.profile
            preferred_languages = [
                _normalize(value) for value in (profile.preferred_languages or [])
                if _normalize(value)
            ]
            preferred_artists = {
                _normalize(value) for value in (profile.preferred_artists or [])
                if _normalize(value)
            }
        except UserProfile.DoesNotExist:
            pass

    ranked = []
    seen_ids = set()
    seen_tracks = {}
    current_devotional = _is_devotional(current)
    rejected_category_mismatch = 0
    for song in candidates:
        song_id = _text(song.get("id"))
        if not song_id or song_id in seen_ids:
            continue
        seen_ids.add(song_id)

        # Deduplicate compilation re-uploads / alternate editions of the same
        # recording (different YouTube video IDs, same song and artist).
        core_title = _core_title(song.get("title"))
        candidate_artist_tokens = _artist_tokens(song.get("artist"))
        if core_title:
            prior_artists = seen_tracks.get(core_title, [])
            if any(
                (candidate_artist_tokens and prior and bool(candidate_artist_tokens & prior))
                or (not candidate_artist_tokens and not prior)
                for prior in prior_artists
            ):
                continue
            seen_tracks.setdefault(core_title, []).append(candidate_artist_tokens)

        # Keep devotional and non-devotional listening sessions separate.
        # A negative score penalty is not sufficient: strong artist/taste
        # signals could otherwise allow devotional tracks into ordinary queues.
        candidate_devotional = _is_devotional(song)
        if candidate_devotional != current_devotional:
            rejected_category_mismatch += 1
            continue

        artist = _normalize(song.get("artist"))
        album = _normalize(song.get("album"))
        genre = _normalize(song.get("genre") or song.get("category"))
        language = _normalize(song.get("language"))
        tempo = _number(song.get("tempo"))

        # Reject covers, remakes and near-identical title variants before
        # relevance scoring. They are not useful "next song" suggestions.
        current_title = _normalize(current.get("title"))
        candidate_title = _normalize(song.get("title"))
        if current_title and candidate_title:
            title_similarity = SequenceMatcher(None, current_title, candidate_title).ratio()
            current_title_tokens = set(current_title.split())
            candidate_title_tokens = set(candidate_title.split())
            token_similarity = (
                len(current_title_tokens & candidate_title_tokens)
                / len(current_title_tokens | candidate_title_tokens)
                if current_title_tokens or candidate_title_tokens else 0.0
            )
            if title_similarity >= 0.72 or token_similarity >= 0.6:
                continue

        # When the active track supplies metadata, require at least one real
        # connection to it. Historical taste alone must not turn a current-song
        # queue into an unrelated "most played" playlist.
        current_artist_tokens = _artist_tokens(current.get("artist"))
        candidate_artist_tokens = _artist_tokens(song.get("artist"))
        artist_match = bool(
            current_artist_tokens
            and candidate_artist_tokens
            and current_artist_tokens.intersection(candidate_artist_tokens)
        )
        discovery_queries = song.get("_discovery_queries", [])
        if not isinstance(discovery_queries, list):
            discovery_queries = []
        normalized_queries = [_normalize(query) for query in discovery_queries]
        current_context = (
            current_artist,
            current_genre,
            current_language,
        )
        # Provider results often omit language/genre. Keep a candidate when
        # at least one actual discovery query was grounded in the active track,
        # rather than accepting unrelated taste/trending results.
        # Only specific discovery sources may establish track relevance.
        # Broad language/popular/trending searches must not make every song
        # in that language appear related to the active track.
        specific_queries = [
            query for query in normalized_queries
            if "trending" not in query and "popular" not in query
        ]
        query_context_match = any(
            value and any(f" {value} " in f" {query} " for query in specific_queries)
            for value in (current_artist, current_genre)
        )
        genre_match = bool(current_genre and genre == current_genre)
        current_match = artist_match or genre_match or query_context_match
        has_current_context = bool(current_artist or current_genre or current_language)
        # Keep the current-track match as the strongest relevance signal, but
        # allow a candidate supported by the listener's established taste to
        # act as a fallback when provider metadata is incomplete. A fresh
        # account still requires a real current-track connection.
        artist_parts = [_normalize(a) for a in _split_artists(song.get("artist")) if _normalize(a)]
        taste_match = bool(
            any(artist_score[part] > 0 for part in artist_parts)
            or (artist and artist_score[artist] > 0)
            or (genre and genre_score[genre] > 0)
        )
        # Language is a compatibility filter, not a relevance signal by
        # itself. Otherwise generic Malayalam trending results repeatedly
        # qualify for every Malayalam seed track.
        if has_current_context and not current_match and not taste_match:
            continue

        # Normalised 40/30/10/20 blend: taste, current context, discovery, trending.
        artist_affinity = max(
            [0.0, artist_score[artist], *(artist_score[part] for part in artist_parts)]
        )
        short_artist_affinity = max(
            [0.0, short_artist_score[artist], *(short_artist_score[part] for part in artist_parts)]
        )
        genre_affinity = max(0.0, genre_score[genre])
        language_affinity = max(0.0, language_score[language])
        # Language is compatibility metadata, not personal taste evidence.
        taste_score = (
            0.55 * (1.0 - math.exp(-artist_affinity / 4.0))
            + 0.30 * (1.0 - math.exp(-genre_affinity / 6.0))
            + 0.15 * (1.0 - math.exp(-language_affinity / 5.0))
        )
        short_affinity = (
            0.55 * (1.0 - math.exp(-short_artist_affinity / 3.0))
            + 0.30 * (1.0 - math.exp(-max(0.0, short_genre_score[genre]) / 4.0))
            + 0.15 * (1.0 - math.exp(-max(0.0, short_language_score[language]) / 4.0))
        )

        context_score = 0.0
        context_weight = 0.0
        if current_artist:
            context_score += 0.40 * (1.0 if artist_match else 0.0)
            context_weight += 0.40
        if current_genre:
            context_score += 0.35 * (1.0 if genre == current_genre else 0.0)
            context_weight += 0.35
        if current_language:
            context_score += 0.20 * (1.0 if language == current_language else 0.0)
            context_weight += 0.20
        if current_tempo and tempo:
            context_score += 0.05 * max(0.0, 1.0 - abs(current_tempo - tempo) / 80.0)
            context_weight += 0.05
        context_score = context_score / context_weight if context_weight else 0.0

        relevant_queries = [
            query for query in normalized_queries
            if "trending" not in query and "popular" not in query
        ]
        discovery_score = min(1.0, len(set(relevant_queries)) / 3.0)
        if artist and artist != current_artist:
            discovery_score = min(1.0, discovery_score + 0.25)

        popularity = max(0.0, _number(song.get("popularity")))
        language_max = max((_number(item.get("popularity")) for item in candidates
                            if _normalize(item.get("language")) == language), default=0.0)
        popularity_reference = language_max or max((_number(item.get("popularity")) for item in candidates), default=0.0)
        trending_score = (min(1.0, math.log1p(popularity) / math.log1p(popularity_reference))
                          if popularity > 0 and popularity_reference > 0 else 0.3)
        age_days = last_played.get(song_id)
        # Repetition is discouraged with a decaying cooldown, never a blacklist.
        recent_play_penalty = (
            0.42 * math.exp(-age_days / 12.0)
            if age_days is not None and age_days <= 30 else 0.0
        )
        frequency_penalty = min(math.log1p(seen[song_id]), 4.0) * 0.045
        familiar_bonus = 0.035 if song_id in liked_ids else 0.0

        # Category compatibility is enforced above as a hard filter.
        category_adjustment = 0.0

        # A small same-album preference keeps a little soundtrack continuity,
        # without allowing the queue to become an album dump.
        album_continuity = 0.08 if current_album and album == current_album else 0.0
        language_adjustment = (
            -0.22 if current_language and language and language != current_language
            else 0.0
        )
        lang_pref_score = (
            max(0.15, 1.0 - preferred_languages.index(language) * 0.3)
            if language in preferred_languages
            else 0.0
        )
        artist_pref_score = (
            1.0
            if (
                artist in preferred_artists
                or any(
                    _normalize(part) in preferred_artists
                    for part in _split_artists(song.get("artist"))
                )
            )
            else 0.0
        )
        if preferred_languages and preferred_artists:
            preference_score = 0.55 * lang_pref_score + 0.45 * artist_pref_score
        elif preferred_languages:
            preference_score = lang_pref_score
        elif preferred_artists:
            preference_score = artist_pref_score
        else:
            preference_score = 0.0

        base_score = (
            0.30 * taste_score + 0.30 * context_score + 0.20 * short_affinity
            + 0.12 * discovery_score + 0.03 * trending_score
            + category_adjustment + album_continuity + language_adjustment
            + familiar_bonus - recent_play_penalty - frequency_penalty
        )
        pref_weight = max(0.0, min(1.0, float(preference_weight)))
        score = (1.0 - pref_weight) * base_score + pref_weight * preference_score
        ranked.append((score, song))

    if rejected_category_mismatch:
        logger.info(
            "Recommendation category filter rejected %d mismatched candidates (current_devotional=%s)",
            rejected_category_mismatch, current_devotional,
        )

    ranked.sort(key=lambda item: item[0], reverse=True)

    selected, artist_counts, album_counts = [], Counter(), Counter()
    for _, song in ranked:
        artist = _normalize(song.get("artist"))
        album = _normalize(song.get("album"))
        if artist and artist_counts[artist] >= 4:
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

    # If strict diversity still leaves a short queue, relax artist diversity
    # only. Never exceed two tracks from the same album.
    if len(selected) < limit:
        selected_ids = {_text(song.get("id")) for song in selected}
        for _, song in ranked:
            song_id = _text(song.get("id"))
            if not song_id or song_id in selected_ids:
                continue
            artist = _normalize(song.get("artist"))
            album = _normalize(song.get("album"))
            if artist and artist_counts[artist] >= 6:
                continue
            if album and album_counts[album] >= 2:
                continue
            selected.append(song)
            selected_ids.add(song_id)
            if artist:
                artist_counts[artist] += 1
            if album:
                album_counts[album] += 1
            if len(selected) >= limit:
                break
    return selected


def build_recommendations(user, current, queue, supplied_candidates, limit, preference_weight=0.20):
    current = current if isinstance(current, dict) else {}
    if is_blocked_album(current.get('album')):
        logger.info('Recommendation seed rejected: blocked album %s', _text(current.get('album')))
        return []
    queue = queue if isinstance(queue, list) else []
    supplied_candidates = supplied_candidates if isinstance(supplied_candidates, list) else []

    candidates = _discover(user, current, supplied_candidates, preference_weight=preference_weight)
    blocked = _blocked_songs(user, queue, current)
    filtered = [
        song for song in candidates
        if isinstance(song, dict)
        and not is_blocked_album(song.get('album'))
        and _text(song.get("id"))
        and not any(_is_same_track(song, blocked_song) for blocked_song in blocked)
    ]
    ranked = _rank(user, filtered, current, limit, preference_weight=preference_weight)
    # Discovery provenance is internal ranking metadata, not public song data.
    for song in ranked:
        song.pop("_discovery_queries", None)
    logger.info(
        "Recommendation pipeline: discovered=%d blocked=%d eligible=%d returned=%d current=%s",
        len(candidates), len(blocked), len(filtered), len(ranked),
        _text(current.get("title"))[:80],
    )
    return ranked


def _mix_artist_keys(song):
    """Return normalized artist credits used by the Mix diversity pass."""
    parts = [_normalize(part) for part in _split_artists(song.get("artist"))]
    parts = list(dict.fromkeys(part for part in parts if part))
    if parts:
        return parts
    song_id = _text(song.get("id"))
    return [f"unknown:{song_id}"] if song_id else []


def _diversify_personal_mix(songs, limit):
    """Interleave artist buckets while preserving each artist's ranked order."""
    buckets = {}
    seen_ids = set()
    for song in songs:
        if not isinstance(song, dict):
            continue
        song_id = _text(song.get("id"))
        if not song_id or song_id in seen_ids:
            continue
        seen_ids.add(song_id)
        artist_keys = _mix_artist_keys(song)
        bucket_key = artist_keys[0] if artist_keys else f"unknown:{song_id}"
        buckets.setdefault(bucket_key, []).append(song)

    selected = []
    selected_ids = set()
    artist_counts = Counter()
    album_counts = Counter()
    def fill_with_artist_cap(max_per_artist):
        # Each pass gets fresh cursors so candidates skipped by the strict
        # artist cap can be reconsidered by the relaxed fallback pass.
        cursors = {key: 0 for key in buckets}
        made_progress = True
        while made_progress and len(selected) < limit:
            made_progress = False
            for bucket_key, bucket in buckets.items():
                if len(selected) >= limit:
                    break
                while cursors[bucket_key] < len(bucket):
                    song = bucket[cursors[bucket_key]]
                    cursors[bucket_key] += 1
                    song_id = _text(song.get("id"))
                    if not song_id or song_id in selected_ids:
                        continue
                    artist_keys = _mix_artist_keys(song)
                    album_key = _normalize(song.get("album"))
                    if any(artist_counts[key] >= max_per_artist for key in artist_keys):
                        continue
                    if album_key and album_counts[album_key] >= 2:
                        continue

                    selected.append(song)
                    selected_ids.add(song_id)
                    for key in artist_keys:
                        artist_counts[key] += 1
                    if album_key:
                        album_counts[album_key] += 1
                    made_progress = True
                    break

    # First pass strongly favours variety. If the catalogue is too narrow,
    # relax the artist cap while keeping the two-per-album limit.
    fill_with_artist_cap(3)
    if len(selected) < limit:
        fill_with_artist_cap(5)
    return selected[:limit]


def build_personal_mix(user, limit=25):
    """Build a history-led, diverse playable collection for Loopin Mix."""
    requested = max(1, min(int(limit), 50))
    # Fetch a wider ranked pool so the diversity pass can replace same-artist
    # results instead of returning a short Mix.
    candidate_limit = min(50, max(requested, requested * 2))
    songs = build_recommendations(
        user,
        {},
        [],
        [],
        candidate_limit,
        # Actual listening behaviour gets 65%; onboarding preferences get 35%.
        preference_weight=0.35,
    )
    return _diversify_personal_mix(songs, requested)


def build_repeat_playlist(user, limit=25):
    """Build a shuffled collection of previously heard & loved songs."""
    if not user or not user.is_authenticated:
        return []

    reset_at = _recommendation_reset_at(user)
    history_qs = ListeningHistory.objects.filter(user=user, play_count__gte=1)
    likes_qs = LikedSong.objects.filter(user=user)
    if reset_at:
        history_qs = history_qs.filter(last_played_at__gt=reset_at)
        likes_qs = likes_qs.filter(liked_at__gt=reset_at)

    pool = {}

    for row in history_qs.order_by("-play_count", "-last_played_at")[:150]:
        song_id = _text(row.song_id)
        if not song_id or is_blocked_album(row.album):
            continue
        # Skip tracks the user almost always skips early unless they also completed them.
        early_skips = getattr(row, "early_skip_count", 0)
        if early_skips > row.play_count and row.completion_count == 0:
            continue
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        affinity = (
            min(row.play_count, 20)
            + min(row.completion_count, 10) * 1.5
            - min(early_skips, 8) * 1.5
        )
        if affinity <= 0:
            continue
        pool[song_id] = {
            "id": song_id,
            "title": _text(row.title) or "Unknown Track",
            "artist": _text(row.artist) or "Unknown Artist",
            "album": _text(row.album),
            "image_url": _text(row.image_url or metadata.get("image_url")),
            "media_url": "",
            "language": _text(metadata.get("language")),
            "genre": _text(metadata.get("genre") or metadata.get("category")),
            "tempo": _number(metadata.get("tempo")),
            "_weight": max(0.5, affinity),
        }

    for row in likes_qs.order_by("-liked_at")[:80]:
        song_id = _text(row.song_id)
        if not song_id or is_blocked_album(row.album):
            continue
        metadata = row.metadata if isinstance(row.metadata, dict) else {}
        existing = pool.get(song_id)
        if existing:
            existing["_weight"] += 4.0
        else:
            pool[song_id] = {
                "id": song_id,
                "title": _text(row.title) or "Unknown Track",
                "artist": _text(row.artist) or "Unknown Artist",
                "album": _text(row.album),
                "image_url": _text(row.image_url or metadata.get("image_url")),
                "media_url": "",
                "language": _text(metadata.get("language")),
                "genre": _text(metadata.get("genre") or metadata.get("category")),
                "tempo": _number(metadata.get("tempo")),
                "_weight": 5.0,
            }

    if not pool:
        return []

    # Weighted shuffle: pick tracks with probability proportional to affinity
    # so loved/replayed tracks surface often while every tap feels freshly shuffled.
    items = list(pool.values())
    scored = [
        (random.random() ** (1.0 / max(0.5, item.pop("_weight", 1.0))), item)
        for item in items
    ]
    scored.sort(key=lambda pair: pair[0], reverse=True)
    return [song for _, song in scored[:limit]]
