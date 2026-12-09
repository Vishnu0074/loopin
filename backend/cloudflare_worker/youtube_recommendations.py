"""Shared YouTube Music V2 recommendation provider for Cloudflare Workers.

This module intentionally exposes metadata/search/radio candidates only. It does
not resolve or proxy media streams; clients retain their existing playback
provider and playback-integrity responsibilities.
"""
import json
import re
from datetime import datetime, timezone
from urllib.parse import urlencode

YOUTUBE_MUSIC_HOST = "https://music.youtube.com"
YOUTUBE_API_KEY = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
SONG_SEARCH_PARAMS = "EgWKAQIIAWoMEA4QChADEAQQCRAF"
MAX_LIMIT = 50


class YouTubeMusicError(Exception):
    pass


def _client_context():
    date = datetime.now(timezone.utc).strftime("%Y%m%d")
    return {
        "context": {
            "client": {
                "clientName": "WEB_REMIX",
                "clientVersion": f"1.{date}.01.00",
                "hl": "en",
                "gl": "IN",
            },
            "user": {},
        }
    }


def _walk_key(node, key):
    if isinstance(node, dict):
        if key in node:
            yield node
        for value in node.values():
            yield from _walk_key(value, key)
    elif isinstance(node, list):
        for value in node:
            yield from _walk_key(value, key)


def _string(value):
    return str(value).strip() if value is not None else ""


def _runs_text(value):
    if not isinstance(value, dict):
        return _string(value)
    runs = value.get("runs")
    if isinstance(runs, list):
        return "".join(_string(run.get("text")) for run in runs if isinstance(run, dict))
    return _string(value.get("simpleText"))


def _renderer_text(value):
    return _runs_text(value)


def _column_text(column):
    if not isinstance(column, dict):
        return ""
    renderer = column.get("musicResponsiveListItemFlexColumnRenderer")
    return _runs_text(renderer.get("text")) if isinstance(renderer, dict) else ""


def _thumbnail_url(thumbnail):
    if not isinstance(thumbnail, dict):
        return ""
    music_thumbnail = thumbnail.get("musicThumbnailRenderer")
    data = music_thumbnail.get("thumbnail") if isinstance(music_thumbnail, dict) else thumbnail
    thumbs = data.get("thumbnails") if isinstance(data, dict) else None
    if not isinstance(thumbs, list) or not thumbs:
        return ""
    return _string(thumbs[-1].get("url")) if isinstance(thumbs[-1], dict) else ""


def _duration_seconds(value):
    text = _string(value)
    if not text:
        return None
    try:
        parts = [int(part) for part in text.split(":")]
    except ValueError:
        return None
    seconds = 0
    for part in parts:
        seconds = seconds * 60 + part
    return seconds


def _song(video_id, title, artist="", image="", duration=None):
    return {
        "id": f"ytm:{video_id}",
        "title": title,
        "artist": artist or "Unknown Artist",
        "album": None,
        "imageUrl": image,
        "media_url": "",
        "duration": duration,
        "genre": "YouTube Music",
    }


def parse_search_tracks(response):
    tracks, seen = [], set()
    for wrapper in _walk_key(response, "musicResponsiveListItemRenderer"):
        data = wrapper.get("musicResponsiveListItemRenderer")
        if not isinstance(data, dict):
            continue
        playlist_data = data.get("playlistItemData")
        video_id = _string(playlist_data.get("videoId")) if isinstance(playlist_data, dict) else ""
        if not video_id:
            for endpoint in _walk_key(data, "watchEndpoint"):
                value = endpoint.get("watchEndpoint")
                if isinstance(value, dict) and value.get("videoId"):
                    video_id = _string(value.get("videoId"))
                    break
        if not video_id or video_id in seen:
            continue
        columns = data.get("flexColumns")
        title = _column_text(columns[0]) if isinstance(columns, list) and columns else ""
        if not title:
            continue
        subtitle = _column_text(columns[1]) if isinstance(columns, list) and len(columns) > 1 else ""
        artist = re.sub(r"\\s+", " ", subtitle.split("•", 1)[0]).strip()
        fixed = data.get("fixedColumns")
        duration_text = _column_text(fixed[0]) if isinstance(fixed, list) and fixed else ""
        seen.add(video_id)
        tracks.append(_song(video_id, title, artist, _thumbnail_url(data.get("thumbnail")), _duration_seconds(duration_text)))
    return tracks


def parse_radio_tracks(response, seed_id, limit):
    tracks, seen = [], {seed_id}
    for wrapper in _walk_key(response, "playlistPanelVideoRenderer"):
        renderer = wrapper.get("playlistPanelVideoRenderer")
        if not isinstance(renderer, dict):
            continue
        video_id = _string(renderer.get("videoId"))
        title = _renderer_text(renderer.get("title"))
        if not video_id or video_id in seen or not title:
            continue
        artist = _runs_text(renderer.get("longBylineText")) or _runs_text(renderer.get("shortBylineText"))
        tracks.append(_song(video_id, title, artist, _thumbnail_url(renderer.get("thumbnail")), _duration_seconds(_renderer_text(renderer.get("lengthText")))))
        seen.add(video_id)
        if len(tracks) >= limit:
            break
    return tracks


def _normalize(value):
    return re.sub(r"[^a-z0-9]+", " ", _string(value).lower()).strip()


def choose_seed(tracks, current):
    target_title = _normalize(current.get("title"))
    target_artist = _normalize(current.get("artist"))
    best, best_score = tracks[0], -1
    for item in tracks:
        title, artist = _normalize(item.get("title")), _normalize(item.get("artist"))
        score = 0
        if title == target_title:
            score += 5
        if title and (title in target_title or target_title in title):
            score += 2
        if artist and (artist in target_artist or target_artist in artist):
            score += 3
        if score > best_score:
            best, best_score = item, score
    return best


async def _youtube_request(endpoint, body):
    from js import fetch
    url = f"{YOUTUBE_MUSIC_HOST}/youtubei/v1/{endpoint}?{urlencode({'alt': 'json', 'key': YOUTUBE_API_KEY})}"
    init = {
        "method": "POST",
        "headers": {
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/120 Safari/537.36",
            "Accept": "*/*",
            "Content-Type": "application/json",
            "Origin": YOUTUBE_MUSIC_HOST,
            "Cookie": "CONSENT=YES+1",
        },
        "body": json.dumps(body, separators=(",", ":")),
    }
    response = await fetch(url, init)
    status = int(response.status)
    raw = await response.text()
    if status != 200:
        raise YouTubeMusicError(f"YouTube Music returned HTTP {status}.")
    try:
        data = json.loads(raw)
    except (TypeError, ValueError) as error:
        raise YouTubeMusicError("YouTube Music returned invalid JSON.") from error
    if not isinstance(data, dict):
        raise YouTubeMusicError("YouTube Music returned an unexpected response.")
    return data


async def search_tracks(query, limit=36):
    clean = _string(query)[:120]
    if not clean:
        raise ValueError("A search query is required.")
    body = {**_client_context(), "query": clean}
    response = await _youtube_request("search", body)
    return parse_search_tracks(response)[:max(1, min(int(limit), MAX_LIMIT))]


async def recommendations_for(current, limit=50):
    title = _string(current.get("title"))[:255]
    artist = _string(current.get("artist"))[:255]
    if not title:
        raise ValueError("A current track title is required.")
    bounded_limit = max(1, min(int(limit), MAX_LIMIT))
    query = f"{title} {artist}".strip()
    search_response = await _youtube_request("search", {
        **_client_context(),
        "query": query,
        "params": SONG_SEARCH_PARAMS,
    })
    seeds = parse_search_tracks(search_response)
    if not seeds:
        raise YouTubeMusicError("YouTube Music could not find the seed track.")
    seed = choose_seed(seeds, current)
    seed_id = seed["id"].removeprefix("ytm:")
    next_response = await _youtube_request("next", {
        **_client_context(),
        "videoId": seed_id,
        "playlistId": f"RDAMVM{seed_id}",
        "enablePersistentPlaylistPanel": True,
        "isAudioOnly": True,
        "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        "params": "wAEB",
    })
    queue = parse_radio_tracks(next_response, seed_id, bounded_limit)
    if not queue:
        raise YouTubeMusicError("YouTube Music returned an empty radio queue.")
    return queue
