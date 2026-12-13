from django.db import transaction
from django.db.models import Max, Q
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from listening.models import LikedSong, ListeningHistory
from catalog.music_api import BLOCKED_ALBUM_TITLE, is_blocked_album
from .models import Playlist, PlaylistSong


def playlist_json(playlist):
    return {
        'id': playlist.id,
        'name': playlist.name,
        'image_url': playlist.image_url,
        'song_count': playlist.songs.exclude(album__iexact=BLOCKED_ALBUM_TITLE).count(),
        'is_public': playlist.is_public,
        'owner': playlist.user.get_username(),
    }


def song_json(song):
    return {
        'id': song.id,
        'song_id': song.song_id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'image_url': song.image_url,
        'position': song.position,
    }


class PlaylistListView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        own = list(Playlist.objects.filter(user=request.user).select_related('user'))
        public = list(
            Playlist.objects.filter(is_public=True)
            .exclude(user=request.user)
            .select_related('user')
        )
        return Response({
            'playlists': [playlist_json(p) for p in own],
            'public_playlists': [playlist_json(p) for p in public],
        })

    def post(self, request):
        name = str(request.data.get('name', '')).strip()
        if not name:
            return Response({'detail': 'Playlist name is required.'}, status=400)
        is_public = request.data.get('is_public') is True
        playlist, created = Playlist.objects.get_or_create(
            user=request.user,
            name=name,
            defaults={'is_public': is_public},
        )
        if not created and playlist.is_public != is_public:
            playlist.is_public = is_public
            playlist.save(update_fields=['is_public', 'updated_at'])
        return Response(playlist_json(playlist), status=201 if created else 200)


class PlaylistDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, playlist_id):
        playlist = (
            Playlist.objects.filter(id=playlist_id)
            .filter(Q(user=request.user) | Q(is_public=True))
            .select_related('user')
            .first()
        )
        if not playlist:
            return Response({'detail': 'Playlist not found.'}, status=404)
        return Response({
            **playlist_json(playlist),
            'can_edit': playlist.user_id == request.user.id,
            'songs': [song_json(s) for s in playlist.songs.exclude(album__iexact=BLOCKED_ALBUM_TITLE)],
        })

    def patch(self, request, playlist_id):
        playlist = self._get(request, playlist_id)
        if not playlist:
            return Response({'detail': 'Playlist not found.'}, status=404)
        is_public = request.data.get('is_public')
        if not isinstance(is_public, bool):
            return Response({'detail': 'is_public must be a boolean.'}, status=400)
        if playlist.is_public != is_public:
            playlist.is_public = is_public
            playlist.save(update_fields=['is_public', 'updated_at'])
        return Response({**playlist_json(playlist), 'can_edit': True})

    def _get(self, request, playlist_id):
        return Playlist.objects.filter(user=request.user, id=playlist_id).first()


class PlaylistSongView(APIView):
    permission_classes = [IsAuthenticated]

    @transaction.atomic
    def post(self, request, playlist_id):
        playlist = Playlist.objects.filter(user=request.user, id=playlist_id).first()
        if not playlist:
            return Response({'detail': 'Playlist not found.'}, status=404)

        song_id = str(request.data.get('song_id', '')).strip()
        title = str(request.data.get('title', '')).strip()
        if not song_id or not title:
            return Response({'detail': 'song_id and title are required.'}, status=400)

        album = str(request.data.get('album', '')).strip()
        if is_blocked_album(album):
            return Response({'detail': 'This album is unavailable on Loopin.'}, status=400)

        existing = PlaylistSong.objects.filter(playlist=playlist, song_id=song_id).first()
        if existing:
            return Response({'detail': 'Song is already in this playlist.', 'song': song_json(existing)}, status=200)

        position = (playlist.songs.aggregate(max_position=Max('position'))['max_position'] or -1) + 1
        song = PlaylistSong.objects.create(
            playlist=playlist,
            song_id=song_id,
            title=title,
            artist=str(request.data.get('artist', '')).strip(),
            album=str(request.data.get('album', '')).strip(),
            image_url=str(request.data.get('image_url', '')).strip(),
            position=position,
        )
        playlist.save(update_fields=['updated_at'])
        return Response({'song': song_json(song)}, status=201)

    def delete(self, request, playlist_id):
        playlist = Playlist.objects.filter(user=request.user, id=playlist_id).first()
        if not playlist:
            return Response({'detail': 'Playlist not found.'}, status=404)
        song_id = str(request.query_params.get('song_id', '')).strip()
        PlaylistSong.objects.filter(playlist=playlist, song_id=song_id).delete()
        self._normalize(playlist)
        return Response({'ok': True})

    def _normalize(self, playlist):
        for index, song in enumerate(playlist.songs.all()):
            if song.position != index:
                PlaylistSong.objects.filter(pk=song.pk).update(position=index)
        playlist.save(update_fields=['updated_at'])


class PlaylistReorderView(APIView):
    permission_classes = [IsAuthenticated]

    @transaction.atomic
    def patch(self, request, playlist_id):
        playlist = Playlist.objects.filter(user=request.user, id=playlist_id).first()
        if not playlist:
            return Response({'detail': 'Playlist not found.'}, status=404)
        ids = [str(x) for x in request.data.get('song_ids', [])]
        songs = {s.song_id: s for s in playlist.songs.all()}
        if len(ids) != len(songs) or set(ids) != set(songs):
            return Response({'detail': 'song_ids must contain every playlist song exactly once.'}, status=400)
        for position, song_id in enumerate(ids):
            PlaylistSong.objects.filter(pk=songs[song_id].pk).update(position=position)
        playlist.save(update_fields=['updated_at'])
        return Response({'ok': True})


class PlaylistSourcesView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        liked = LikedSong.objects.filter(user=request.user).exclude(album__iexact=BLOCKED_ALBUM_TITLE).order_by('-liked_at')[:100]
        recent = ListeningHistory.objects.filter(user=request.user).exclude(album__iexact=BLOCKED_ALBUM_TITLE).order_by('-last_played_at')[:100]
        recent_rows = []
        for row in recent:
            recent_rows.append({
                'song_id': row.song_id,
                'title': row.title,
                'artist': row.artist,
                'album': row.album or '',
                'image_url': row.image_url or '',
                'play_count': row.play_count,
                'last_played_at': row.last_played_at,
            })
        return Response({
            'liked': [{
                'song_id': row.song_id,
                'title': row.title,
                'artist': row.artist,
                'album': row.album or '',
                'image_url': row.image_url or '',
            } for row in liked],
            'recent': recent_rows,
            'search': [],
        })
