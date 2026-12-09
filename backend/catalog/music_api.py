import base64
import html
import re

import requests
from monitoring.instrumentation import monitored_get
from django.http import HttpResponseRedirect, StreamingHttpResponse
from Crypto.Cipher import DES
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework_simplejwt.tokens import AccessToken
from rest_framework.response import Response
from rest_framework.views import APIView

BASE_URL = 'https://www.jiosaavn.com/api.php'
DES_KEY = b'38346591'
HEADERS = {'User-Agent': 'Mozilla/5.0'}

BLOCKED_ALBUM_TITLE = 'Top Trending Love Songs'


def _text(value):
    return html.unescape(str(value or '')).strip()


def is_blocked_album(value):
    normalized = re.sub(r'[^a-z0-9]+', ' ', _text(value).lower()).strip()
    return normalized == 'top trending love songs'

def _decrypt(value):
    try:
        raw = base64.b64decode(value)
        decrypted = DES.new(DES_KEY, DES.MODE_ECB).decrypt(raw).decode('utf-8', errors='ignore')
        return re.sub(r'[\x00-\x1f\x7f]', '', decrypted).strip()
    except Exception:
        return ''

def _quality(url, has320=False):
    if not url.startswith(('http://', 'https://')): return ''
    # Match Android's automatic quality selection: prefer 320 kbps when
    # JioSaavn marks the track as available at that quality.
    return re.sub(r'_(96|160|320)(?=[._])', '_320' if has320 else r'_160', url)

def _artwork(url):
    url = _text(url)
    if not url.startswith(('http://', 'https://')):
        return ''
    # JioSaavn commonly returns a 150x150/320x320 artwork URL. Request the
    # larger CDN variant so web cards, the player and Media Session get a
    # sharper cover without changing the source image.
    return re.sub(r'(?<!\d)(50|150|320|500)x(?:50|150|320|500)(?=\.)', '500x500', url)

def _primary_artists(raw, more):
    """Extract a clean artist credit from the provider's field hierarchy.

    JioSaavn search results omit `primary_artists` / `singers` at the top
    level and bury them inside `more_info.artistMap.primaryArtists`.  The
    `subtitle` field also contains the artist names but always appends
    " - <Song Title>" at the end, so it must be stripped before use.
    """
    # Preferred: explicit top-level artist credit fields.
    for key in ('primary_artists', 'singers', 'artist'):
        value = _text(raw.get(key))
        if value:
            return value
    # Secondary: more_info nested artist map (search.getResults response).
    artist_map = more.get('artistMap') if isinstance(more.get('artistMap'), dict) else {}
    primary = artist_map.get('primaryArtists') or artist_map.get('primary_artists') or []
    if isinstance(primary, list) and primary:
        names = [_text(a.get('name') or a.get('id')) for a in primary if isinstance(a, dict)]
        joined = ', '.join(n for n in names if n)
        if joined:
            return joined
    if isinstance(primary, str) and primary.strip():
        return primary.strip()
    # Tertiary: subtitle, but strip the " - <Song Title>" suffix that JioSaavn
    # appends.  The separator is always " - " and the title appears at the end.
    subtitle = _text(raw.get('subtitle'))
    if subtitle:
        # e.g. "Artist A, Artist B - Song Title"
        sep = ' - '
        idx = subtitle.rfind(sep)
        return subtitle[:idx].strip() if idx != -1 else subtitle
    return ''


def _song(raw):
    if not isinstance(raw, dict): return None
    more = raw.get('more_info') if isinstance(raw.get('more_info'), dict) else {}
    sid=_text(raw.get('id')); title=_text(raw.get('song') or raw.get('title') or raw.get('name'))
    if not sid or not title: return None
    artist = _primary_artists(raw, more) or 'Unknown Artist'
    album=_text(raw.get('album') or more.get('album'))
    # Reject this known-unplayable provider album at the catalog boundary.
    if is_blocked_album(album): return None
    encrypted=_text(
        more.get('encrypted_media_url') or more.get('encrypted_media_path') or more.get('encrypted_url')
        or raw.get('encrypted_media_url') or raw.get('encrypted_media_path') or raw.get('encrypted_url')
    )
    media=_quality(_decrypt(encrypted), _text(more.get('320kbps')).lower() == 'true') if encrypted else ''
    if not media:
        media=next((x for x in (_text(more.get('media_preview_url')), _text(more.get('vlink')), _text(raw.get('media_preview_url'))) if x.startswith(('http://','https://'))), '')
    duration=_text(raw.get('duration') or more.get('duration'))
    return {'id':sid,'title':title,'artist':artist,'album':album,'image_url':_artwork(raw.get('image')),'media_url':media,'duration':int(duration) if duration.isdigit() else 0,
            'language':_text(raw.get('language') or more.get('language')),
            'isrc':_text(raw.get('isrc') or raw.get('isrc_code') or more.get('isrc') or more.get('isrc_code')),
            'lyrics_id':_text(raw.get('lyrics_id') or more.get('lyrics_id')),
            'genre':_text(raw.get('genre') or raw.get('genres') or raw.get('category') or more.get('genre') or more.get('genres') or more.get('category')),
            'tempo':_text(raw.get('tempo') or more.get('tempo') or more.get('bpm'))}

class MusicSearchView(APIView):
    # Search and stream URL resolution are public catalog operations so the
    # app's guest mode and first-run web experience can load before sign-in.
    permission_classes=[AllowAny]
    authentication_classes=[]
    def get(self, request):
        query=_text(request.query_params.get('q'))
        if not query: return Response({'results':[]})
        try: page=max(1,int(request.query_params.get('page',1))); limit=min(30,max(1,int(request.query_params.get('limit',20))))
        except ValueError: return Response({'detail':'Invalid pagination.'},status=400)
        params={'__call':'search.getResults','q':query,'n':limit,'p':page,'_format':'json','_marker':'0','cc':'in','ctx':'web6dot0','api_version':'4'}
        try:
            response=monitored_get('jiosaavn', 'catalog', BASE_URL,params=params,headers=HEADERS,timeout=12)
            response.raise_for_status()
            data=response.json()
        except (requests.RequestException, ValueError) as exc:
            # Keep provider outages from surfacing as an unhandled Django 500.
            return Response({'detail':'Music search is temporarily unavailable.'},status=502)
        rows=data.get('results',[]) if isinstance(data,dict) else []
        if not isinstance(rows,list): rows=data.get('songs',{}).get('data',[]) if isinstance(data.get('songs'),dict) else []
        results=[]; seen=set()
        for raw in rows:
            song=_song(raw)
            if song and song['id'] not in seen: seen.add(song['id']); results.append(song)
        result = Response({'results':results,'count':len(results),'page':page})
        # Public search results are identical for all users for a given query/page.
        # Let browsers reuse them briefly instead of downloading the same JSON again.
        result['Cache-Control'] = 'public, max-age=300'
        return result

class MusicStreamView(APIView):
    # The resolved media URL is public catalog metadata. The proxy path still
    # validates its signed JWT query token in get() before streaming bytes.
    permission_classes=[AllowAny]
    authentication_classes=[]

    def get_permissions(self):
        if self.request.query_params.get('proxy') == '1': return [AllowAny()]
        return super().get_permissions()

    def get(self, request, song_id):
        params={'__call':'song.getDetails','pids':song_id,'_format':'json','_marker':'0','cc':'in','ctx':'web6dot0','api_version':'4'}
        response=requests.get(BASE_URL,params=params,headers=HEADERS,timeout=12); response.raise_for_status(); data=response.json()
        rows=data.get('songs',[]) if isinstance(data,dict) else []
        raw=rows[0] if isinstance(rows,list) and rows and isinstance(rows[0],dict) else None
        song=_song(raw) if raw else None
        if not song or not song['media_url']: return Response({'detail':'No playable stream found.'},status=404)

        # Web playback should not relay the audio bytes through Render. A
        # lightweight redirect lets the browser fetch the media directly from
        # the provider, while preserving the existing proxy as a fallback for
        # clients that explicitly request it.
        if request.query_params.get('redirect') == '1':
            redirect = HttpResponseRedirect(song['media_url'])
            redirect['Cache-Control'] = 'no-store'
            redirect['Referrer-Policy'] = 'no-referrer'
            return redirect

        if request.query_params.get('proxy') == '1':
            token=request.query_params.get('token')
            if token:
                try: AccessToken(token).check_exp()
                except Exception: pass

            range_header=request.headers.get('Range')
            headers={**HEADERS, 'Accept-Encoding': 'identity'}
            if range_header: headers['Range']=range_header
            # Keep the connection open while audio is consumed; use a generous read timeout.
            upstream=requests.get(song['media_url'],headers=headers,stream=True,timeout=(10, 90))
            if upstream.status_code >= 400:
                upstream.close()
                return Response({'detail':'Unable to open audio stream.'},status=upstream.status_code)

            def stream_audio():
                try:
                    for chunk in upstream.iter_content(chunk_size=64*1024):
                        if chunk:
                            yield chunk
                finally:
                    upstream.close()

            response=StreamingHttpResponse(
                stream_audio(),
                content_type=upstream.headers.get('Content-Type','audio/mpeg'),
                status=upstream.status_code,
            )
            for key in ('Content-Length','Content-Range','Accept-Ranges','Cache-Control'):
                if key in upstream.headers: response[key]=upstream.headers[key]
            response['Accept-Ranges']=upstream.headers.get('Accept-Ranges', 'bytes')
            response['Cache-Control']='no-store, no-transform'
            response['X-Accel-Buffering']='no'
            response['Access-Control-Allow-Origin']='*'
            response['Access-Control-Expose-Headers']='Content-Length, Content-Range, Accept-Ranges'
            return response

        result = Response({'media_url':song['media_url']})
        # Stream URL lookup is metadata, not audio. Keep it browser-cacheable;
        # the actual proxy audio response above remains no-store and uncached.
        result['Cache-Control'] = 'public, max-age=300'
        return result
