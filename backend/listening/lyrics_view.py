import html
import re

import requests
from monitoring.instrumentation import monitored_get
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView


def _ttml_to_lrc(ttml):
    """Convert Better Lyrics TTML paragraphs to LRC-compatible lines."""
    if not isinstance(ttml, str) or not ttml.strip():
        return None, None

    paragraphs = re.findall(r'<p\b([^>]*)>([\s\S]*?)</p>', ttml, re.I)
    plain_lines = []
    synced_lines = []
    for attributes, body in paragraphs:
        begin = re.search(r"""\bbegin\s*=\s*["']([^"']+)["']""", attributes, re.I)
        text = re.sub(r'<br\s*/?>', ' ', body, flags=re.I)
        text = re.sub(r'<[^>]+>', '', text)
        text = html.unescape(text).replace('\xa0', ' ')
        text = re.sub(r'\s+', ' ', text).strip()
        if not text:
            continue
        plain_lines.append(text)
        if begin:
            timestamp = begin.group(1).strip()
            match = re.match(r'^(?:(\d+):)?(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?$', timestamp)
            if match:
                hours = int(match.group(1) or 0)
                minutes = int(match.group(2))
                seconds = int(match.group(3))
                fraction = (match.group(4) or '').ljust(3, '0')[:3]
                total_minutes = hours * 60 + minutes
                synced_lines.append(
                    f'[{total_minutes:02d}:{seconds:02d}.{fraction or "000"}]{text}'
                )

    synced_lines.sort(key=lambda line: tuple(
        int(value) for value in re.match(r'\[(\d+):(\d+)\.(\d+)\]', line).groups()
    ))
    return '\n'.join(plain_lines) or None, '\n'.join(synced_lines) or None


def _fetch_better_lyrics(title, artist, album='', duration=''):
    params = {'s': title, 'a': artist}
    if album:
        params['al'] = album
    if duration:
        params['d'] = duration
    headers = {
        'User-Agent': 'Loopin/1.0.0 (https://loopin.app)',
        'Accept': 'application/json',
    }

    try:
        response = monitored_get('betterlyrics', 'ttml_lyrics',
            'https://api.betterlyrics.org/getLyrics',
            params=params,
            headers=headers,
            timeout=8,
        )
        if response.status_code == 200:
            payload = response.json()
            plain, synced = _ttml_to_lrc(payload.get('ttml', ''))
            if plain:
                return plain, synced, 'Better Lyrics (TTML)'
    except (requests.RequestException, ValueError, TypeError):
        pass

    try:
        response = monitored_get('betterlyrics', 'kugou_lyrics',
            'https://api.betterlyrics.org/kugou/getLyrics',
            params=params,
            headers=headers,
            timeout=8,
        )
        if response.status_code == 200:
            payload = response.json()
            lyrics = payload.get('lyrics', '')
            if isinstance(lyrics, str) and lyrics.strip():
                # Keep LRC timestamps when present; also expose readable plain text.
                plain_lines = []
                for line in lyrics.splitlines():
                    clean = re.sub(r'\[\d{1,2}:\d{2}(?:[.:]\d{2,3})?\]', '', line).strip()
                    if clean:
                        plain_lines.append(clean)
                plain = '\n'.join(plain_lines) or lyrics.strip()
                synced = lyrics if re.search(r'\[\d{1,2}:\d{2}', lyrics) else None
                return plain, synced, 'Better Lyrics (Kugou)'
    except (requests.RequestException, ValueError, TypeError):
        pass
    return None, None, None


class LyricsView(APIView):
    permission_classes = [AllowAny]

    def get(self, request):
        title = str(request.query_params.get('title', '')).strip()
        artist = str(request.query_params.get('artist', '')).strip()
        album = str(request.query_params.get('album', '')).strip()
        duration = str(request.query_params.get('duration', '')).strip()

        if not title or not artist:
            return Response({'detail': 'title and artist are required.'}, status=400)

        params = {'track_name': title, 'artist_name': artist}
        if album:
            params['album_name'] = album
        if duration:
            try:
                seconds = int(float(duration))
                if 1 <= seconds <= 3600:
                    params['duration'] = str(seconds)
            except (TypeError, ValueError):
                pass

        headers = {
            'User-Agent': 'Loopin/1.0.0 (https://loopin.app)',
            'Accept': 'application/json',
        }

        try:
            response = monitored_get('lrclib', 'get_lyrics',
                'https://lrclib.net/api/get',
                params=params,
                headers=headers,
                timeout=8,
            )
            if response.status_code == 200:
                data = response.json()
                returned_title = str(data.get('trackName') or '').casefold().strip()
                returned_artist = str(data.get('artistName') or '').casefold().strip()
                normalize = lambda value: re.sub(r'[^\w]+', ' ', str(value or '').casefold()).strip()
                if normalize(returned_title) != normalize(title) or normalize(returned_artist) != normalize(artist):
                    data = None
                if data:
                    return Response({
                    'found': True,
                    'source': 'LRCLIB',
                    'id': data.get('id'),
                    'plainLyrics': data.get('plainLyrics'),
                    'syncedLyrics': data.get('syncedLyrics'),
                    'trackName': data.get('trackName') or title,
                    'artistName': data.get('artistName') or artist,
                })

            search = monitored_get('lrclib', 'search_lyrics',
                'https://lrclib.net/api/search',
                params={'q': f'{title} {artist}'},
                headers=headers,
                timeout=8,
            )
            if search.status_code == 200:
                rows = search.json()
                if isinstance(rows, list):
                    rows = sorted(
                        rows,
                        key=lambda row: bool(row.get('syncedLyrics')),
                        reverse=True,
                    )
                    def key(value):
                        value = str(value or '').casefold()
                        value = re.sub(r'\([^)]*\)|\[[^]]*\]', ' ', value)
                        return re.sub(r'[^\w]+', ' ', value, flags=re.UNICODE).strip()

                    requested_title, requested_artist = key(title), key(artist)
                    for row in rows:
                        row_title = key(row.get('trackName') or row.get('name'))
                        row_artist = key(row.get('artistName'))
                        title_match = bool(row_title and requested_title and (
                            row_title == requested_title or
                            (len(row_title) >= 5 and len(requested_title) >= 5 and
                             (row_title in requested_title or requested_title in row_title))
                        ))
                        artist_match = bool(row_artist and requested_artist and (
                            row_artist == requested_artist or
                            row_artist in requested_artist or requested_artist in row_artist
                        ))
                        row_duration = row.get('duration')
                        duration_match = True
                        if duration and row_duration:
                            try:
                                duration_match = abs(float(row_duration) - float(duration)) <= 12
                            except (TypeError, ValueError):
                                pass
                        if title_match and artist_match and duration_match and (row.get('syncedLyrics') or row.get('plainLyrics')):
                            return Response({
                                'found': True,
                                'source': 'LRCLIB',
                                'id': row.get('id'),
                                'plainLyrics': row.get('plainLyrics'),
                                'syncedLyrics': row.get('syncedLyrics'),
                                'trackName': row.get('trackName') or row.get('name') or title,
                                'artistName': row.get('artistName') or artist,
                            })
        except requests.RequestException:
            pass

        # The web client uses this endpoint, so keep the same fallback there.
        plain, synced, source = _fetch_better_lyrics(title, artist, album, duration)
        if plain:
            return Response({
                'found': True,
                'source': source,
                'plainLyrics': plain,
                'syncedLyrics': synced,
                'trackName': title,
                'artistName': artist,
            })

        return Response({
            'found': False,
            'source': 'LRCLIB + Better Lyrics',
            'plainLyrics': None,
            'syncedLyrics': None,
            'trackName': title,
            'artistName': artist,
        })
