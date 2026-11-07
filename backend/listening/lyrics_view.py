import requests
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView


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
            response = requests.get(
                'https://lrclib.net/api/get',
                params=params,
                headers=headers,
                timeout=8,
            )
            if response.status_code == 200:
                data = response.json()
                return Response({
                    'found': True,
                    'source': 'LRCLIB',
                    'id': data.get('id'),
                    'plainLyrics': data.get('plainLyrics'),
                    'syncedLyrics': data.get('syncedLyrics'),
                    'trackName': data.get('trackName') or title,
                    'artistName': data.get('artistName') or artist,
                })

            # LRCLIB /api/search accepts a free-text `q` parameter.
            # The track_name/artist_name fields belong to /api/get and make
            # the fallback search return no useful matches.
            search = requests.get(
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
                    for row in rows:
                        if row.get('syncedLyrics') or row.get('plainLyrics'):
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

        return Response({
            'found': False,
            'source': 'LRCLIB',
            'plainLyrics': None,
            'syncedLyrics': None,
            'trackName': title,
            'artistName': artist,
        })
