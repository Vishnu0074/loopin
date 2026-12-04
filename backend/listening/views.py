from django.db import transaction
from django.db.models import F, Sum
from django.utils import timezone
from rest_framework.permissions import IsAdminUser, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from catalog.views import service_disabled_response, service_is_enabled
from catalog.music_api import BLOCKED_ALBUM_TITLE, is_blocked_album
from .models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory
from .serializers import AudioSettingsSerializer, LikedSongSerializer, ListeningEventSerializer

def _merge_song_metadata(existing, incoming):
    merged = dict(existing) if isinstance(existing, dict) else {}
    if isinstance(incoming, dict):
        for key, value in incoming.items():
            if value is None or value == '':
                continue
            if value == 0 and merged.get(key):
                continue
            merged[key] = value
    return merged


def _song_payload(request):
    return {'song_id':str(request.data.get('song_id','')).strip(),'title':str(request.data.get('title','')).strip(),'artist':str(request.data.get('artist','')).strip(),'album':str(request.data.get('album','')).strip(),'image_url':str(request.data.get('image_url','')).strip(),'metadata':request.data.get('metadata') if isinstance(request.data.get('metadata'),dict) else {}}

class EventView(APIView):
    permission_classes=[IsAuthenticated]
    @transaction.atomic
    def post(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        batch_events = request.data.get('events')
        if isinstance(batch_events, list):
            processed_ids = []
            for payload in batch_events:
                if not isinstance(payload, dict) or payload.get('event_type') not in ('progress', 'played', 'complete', 'skip'):
                    return Response({'detail': 'Only progress, played, complete and skip events are accepted in a batch.'}, status=400)
                event_type = payload.get('event_type')
                metadata = payload.get('metadata') if isinstance(payload.get('metadata'), dict) else {}
                client_event_id = str(metadata.get('client_event_id') or '').strip()
                if not client_event_id:
                    return Response({'detail': 'client_event_id is required for batched listening events.'}, status=400)
                if ListeningEvent.objects.filter(user=request.user, event_type__in=('progress', 'played', 'complete', 'skip'), metadata__client_event_id=client_event_id).exists():
                    processed_ids.append(client_event_id)
                    continue
                serializer = ListeningEventSerializer(data=payload)
                serializer.is_valid(raise_exception=True)
                data = serializer.validated_data
                if is_blocked_album(data.get('album')):
                    return Response({'detail': 'This album is unavailable on Loopin.'}, status=400)
                listened = max(0.0, min(float(data.get('position_seconds') or 0), 180.0))
                if event_type in ('progress', 'played') and listened <= 0:
                    return Response({'detail': 'Progress and played events must contain positive listening time.'}, status=400)
                event = serializer.save(user=request.user, position_seconds=listened)
                if event_type == 'played':
                    now = timezone.now()
                    defaults = {
                        'title': event.title, 'artist': event.artist, 'album': event.album,
                        'image_url': metadata.get('image_url', ''), 'metadata': metadata,
                        'play_count': 1, 'first_played_at': now, 'last_played_at': now,
                    }
                    history, created = ListeningHistory.objects.get_or_create(
                        user=request.user, song_id=event.song_id, defaults=defaults,
                    )
                    if not created:
                        ListeningHistory.objects.filter(pk=history.pk).update(
                            title=event.title or history.title,
                            artist=event.artist or history.artist,
                            album=event.album or history.album,
                            image_url=metadata.get('image_url') or history.image_url,
                            metadata=_merge_song_metadata(history.metadata, metadata),
                            play_count=F('play_count') + 1,
                            last_played_at=now,
                        )
                elif event_type in ('complete', 'skip'):
                    history = ListeningHistory.objects.filter(user=request.user, song_id=event.song_id).first()
                    if history:
                        updates = {}
                        if event_type == 'complete':
                            updates['completion_count'] = F('completion_count') + 1
                        else:
                            updates['skip_count'] = F('skip_count') + 1
                            if listened < 30:
                                updates['early_skip_count'] = F('early_skip_count') + 1
                            elif event.duration_seconds > 0 and listened / event.duration_seconds >= 0.8:
                                updates['late_skip_count'] = F('late_skip_count') + 1
                        if updates:
                            ListeningHistory.objects.filter(pk=history.pk).update(**updates)
                processed_ids.append(client_event_id)
            return Response({'ok': True, 'processed_ids': processed_ids}, status=200)

        serializer=ListeningEventSerializer(data=request.data); serializer.is_valid(raise_exception=True)
        data=serializer.validated_data
        if is_blocked_album(data.get('album')):
            return Response({'detail': 'This album is unavailable on Loopin.'}, status=400)
        if data.get('event_type') == 'progress':
            metadata = data.get('metadata') or {}
            client_event_id = str(metadata.get('client_event_id') or '').strip()
            if not client_event_id:
                return Response({'detail': 'client_event_id is required for progress events.'}, status=400)
            # A retried offline outbox item must never inflate listening time.
            if ListeningEvent.objects.filter(user=request.user, event_type='progress', metadata__client_event_id=client_event_id).exists():
                return Response({'ok': True, 'duplicate': True}, status=200)
            listened = max(0.0, min(float(data.get('position_seconds') or 0), 60.0))
            if listened <= 0:
                return Response({'detail': 'Progress must contain positive listening time.'}, status=400)
            event = serializer.save(user=request.user, position_seconds=listened)
            return Response({'ok': True, 'event_id': event.id}, status=201)

        if data.get('event_type') == 'play':
            now=timezone.now()
            metadata=data.get('metadata') or {}
            row,created=ListeningHistory.objects.get_or_create(user=request.user,song_id=data['song_id'],defaults={'title':data.get('title',''),'artist':data.get('artist',''),'album':data.get('album',''),'image_url':metadata.get('image_url',''),'metadata':metadata,'play_count':1,'first_played_at':now,'last_played_at':now})
            if not created:
                merged_metadata = _merge_song_metadata(row.metadata, metadata)
                ListeningHistory.objects.filter(pk=row.pk).update(
                    title=data.get('title') or row.title,
                    artist=data.get('artist') or row.artist,
                    album=data.get('album') or row.album,
                    image_url=metadata.get('image_url') or row.image_url,
                    metadata=merged_metadata,
                    play_count=F('play_count') + 1,
                    last_played_at=now,
                )
            return Response({'ok':True,'aggregated':True},status=200)
        event=serializer.save(user=request.user)
        metadata = event.metadata if isinstance(event.metadata, dict) else {}
        history = ListeningHistory.objects.filter(user=request.user, song_id=event.song_id).first()
        if event.event_type == 'like':
            LikedSong.objects.update_or_create(
                user=request.user, song_id=event.song_id,
                defaults={
                    'title': event.title, 'artist': event.artist, 'album': event.album,
                    'image_url': metadata.get('image_url', ''),
                    'metadata': metadata,
                },
            )
        elif event.event_type == 'dislike':
            LikedSong.objects.filter(user=request.user, song_id=event.song_id).delete()
        if history:
            merged = _merge_song_metadata(history.metadata, metadata)
            if event.event_type == 'like':
                merged['liked'] = True
                merged['last_liked_at'] = event.created_at.isoformat()
            elif event.event_type == 'dislike':
                merged['liked'] = False
                merged['disliked'] = True
            updates = {'metadata': merged}
            if event.event_type == 'complete':
                updates['completion_count'] = F('completion_count') + 1
            elif event.event_type == 'skip':
                updates['skip_count'] = F('skip_count') + 1
                listened = max(0.0, event.position_seconds or 0.0)
                duration = max(0.0, event.duration_seconds or 0.0)
                if listened < 30:
                    updates['early_skip_count'] = F('early_skip_count') + 1
                elif duration > 0 and listened / duration >= 0.8:
                    updates['late_skip_count'] = F('late_skip_count') + 1
            ListeningHistory.objects.filter(pk=history.pk).update(**updates)
        return Response({'ok':True},status=201)

class LikesView(APIView):
    permission_classes=[IsAuthenticated]
    def get(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        return Response({'likes':LikedSongSerializer(LikedSong.objects.filter(user=request.user).exclude(album__iexact=BLOCKED_ALBUM_TITLE),many=True).data})
    @transaction.atomic
    def post(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        payload=_song_payload(request)
        if is_blocked_album(payload.get('album')):
            return Response({'detail': 'This album is unavailable on Loopin.'}, status=400)
        if not payload['song_id'] or not payload['title']: return Response({'detail':'song_id and title are required.'},status=400)
        row=LikedSong.objects.filter(user=request.user,song_id=payload['song_id']).first()
        if row:
            row.delete()
            history = ListeningHistory.objects.filter(user=request.user, song_id=payload['song_id']).first()
            if history:
                metadata = dict(history.metadata) if isinstance(history.metadata, dict) else {}
                metadata['liked'] = False
                ListeningHistory.objects.filter(pk=history.pk).update(metadata=metadata)
            return Response({'liked':False})
        row=LikedSong.objects.create(user=request.user,**payload)
        metadata = _merge_song_metadata(payload['metadata'], {'image_url': row.image_url, 'liked': True})
        row.metadata = metadata
        row.save(update_fields=['metadata'])
        history = ListeningHistory.objects.filter(user=request.user, song_id=row.song_id).first()
        if history:
            merged = {**(history.metadata if isinstance(history.metadata, dict) else {}), **metadata}
            ListeningHistory.objects.filter(pk=history.pk).update(metadata=merged)
        ListeningEvent.objects.create(user=request.user,song_id=row.song_id,title=row.title,artist=row.artist,album=row.album,event_type='like',metadata=metadata)
        return Response({'liked':True,'song':LikedSongSerializer(row).data},status=201)

class AdminListeningView(APIView):
    permission_classes=[IsAdminUser]
    def get(self,request):
        try: page=max(1,int(request.query_params.get('page',1))); page_size=min(100,max(1,int(request.query_params.get('page_size',25))))
        except (TypeError,ValueError): page,page_size=1,25
        event_type=request.query_params.get('type','all').lower()
        if event_type not in ('all','like','dislike','history'): event_type='all'
        if event_type == 'history':
            qs=ListeningHistory.objects.select_related('user').exclude(album__iexact=BLOCKED_ALBUM_TITLE).order_by('-last_played_at')
            total=qs.count(); start=(page-1)*page_size; rows=qs[start:start+page_size]
            items=[{'id':row.id,'user_id':row.user_id,'email':row.user.email,'song_id':row.song_id,'title':row.title,'artist':row.artist,'album':row.album,'event_type':'play','play_count':row.play_count,'created_at':row.last_played_at,'last_played_at':row.last_played_at,'image_url':row.image_url} for row in rows]
        else:
            qs=ListeningEvent.objects.select_related('user').exclude(album__iexact=BLOCKED_ALBUM_TITLE).exclude(event_type__in=('queue_generate', 'recommendation')).order_by('-created_at')
            if event_type in ('like','dislike'): qs=qs.filter(event_type=event_type)
            total=qs.count(); start=(page-1)*page_size; rows=qs[start:start+page_size]
            items=[{'id':row.id,'user_id':row.user_id,'email':row.user.email,'song_id':row.song_id,'title':row.title,'artist':row.artist,'album':row.album,'event_type':row.event_type,'position_seconds':row.position_seconds,'duration_seconds':row.duration_seconds,'created_at':row.created_at,'image_url':row.metadata.get('image_url','') if isinstance(row.metadata,dict) else ''} for row in rows]
        return Response({'items':items,'total':total,'page':page,'page_size':page_size,'has_next':start+page_size<total})

class AdminLikedSongsView(APIView):
    permission_classes=[IsAdminUser]
    def get(self,request):
        request.query_params._mutable=True; request.query_params['type']='like'; return AdminListeningView().get(request)

class AudioSettingsView(APIView):
    permission_classes=[IsAuthenticated]
    def get(self,request):
        obj,_=AudioSettings.objects.get_or_create(user=request.user); return Response(AudioSettingsSerializer(obj).data)
    def patch(self,request):
        obj,_=AudioSettings.objects.get_or_create(user=request.user); serializer=AudioSettingsSerializer(obj,data=request.data,partial=True); serializer.is_valid(raise_exception=True)
        if not service_is_enabled('high_quality_audio') and serializer.validated_data.get('quality')=='320': serializer.validated_data['quality']='auto'
        serializer.save(); return Response(AudioSettingsSerializer(obj).data)

class HistoryView(APIView):
    permission_classes=[IsAuthenticated]
    def get(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        queryset=ListeningHistory.objects.filter(user=request.user).exclude(album__iexact=BLOCKED_ALBUM_TITLE).order_by('-last_played_at')
        liked_ids = set(LikedSong.objects.filter(user=request.user).values_list('song_id', flat=True))
        # Keep the legacy array response for older clients; paginated clients
        # opt in by supplying either pagination parameter.
        if 'page' not in request.query_params and 'page_size' not in request.query_params:
            rows=queryset[:200]
            return Response([{
                'song_id':row.song_id,'title':row.title,'artist':row.artist,'album':row.album,
                'event_type':'play','play_count':row.play_count,'first_played_at':row.first_played_at,
                'last_played_at':row.last_played_at,'created_at':row.last_played_at,
                'image_url':row.image_url,
                'metadata':{**(row.metadata if isinstance(row.metadata,dict) else {}),'image_url':row.image_url,'liked':row.song_id in liked_ids},
                'liked':row.song_id in liked_ids,'completion_count':row.completion_count,'skip_count':row.skip_count,
                'language':(row.metadata or {}).get('language','') if isinstance(row.metadata,dict) else '',
                'genre':(row.metadata or {}).get('genre') or (row.metadata or {}).get('category','') if isinstance(row.metadata,dict) else '',
                'tempo':(row.metadata or {}).get('tempo',0) if isinstance(row.metadata,dict) else 0,
            } for row in rows])
        try:
            page=max(1,int(request.query_params.get('page',1)))
            page_size=min(50,max(1,int(request.query_params.get('page_size',20))))
        except (TypeError,ValueError):
            return Response({'detail':'page and page_size must be valid integers.'},status=400)
        total=queryset.count()
        start=(page-1)*page_size
        rows=queryset[start:start+page_size]
        items=[{
            'song_id':row.song_id,'title':row.title,'artist':row.artist,'album':row.album,
            'event_type':'play','play_count':row.play_count,'first_played_at':row.first_played_at,
            'last_played_at':row.last_played_at,'created_at':row.last_played_at,
            'image_url':row.image_url,
            'metadata':{**(row.metadata if isinstance(row.metadata,dict) else {}),'image_url':row.image_url,'liked':row.song_id in liked_ids},
            'liked':row.song_id in liked_ids,'completion_count':row.completion_count,'skip_count':row.skip_count,
            'language':(row.metadata or {}).get('language','') if isinstance(row.metadata,dict) else '',
            'genre':(row.metadata or {}).get('genre') or (row.metadata or {}).get('category','') if isinstance(row.metadata,dict) else '',
            'tempo':(row.metadata or {}).get('tempo',0) if isinstance(row.metadata,dict) else 0,
        } for row in rows]
        return Response({
            'items':items,'total':total,'page':page,'page_size':page_size,
            'has_next':start+page_size<total,
        })

class StatsView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if not service_is_enabled('listening_sync'):
            return service_disabled_response('listening_sync')

        from datetime import timedelta
        from django.db.models import Count, Max
        from django.utils import timezone

        user = request.user
        events = ListeningEvent.objects.filter(user=user).exclude(album__iexact=BLOCKED_ALBUM_TITLE)
        listening_events = events.filter(event_type__in=('play', 'played', 'complete', 'skip', 'progress'))
        now = timezone.localtime(timezone.now())
        today_start = now.replace(hour=0, minute=0, second=0, microsecond=0)

        # Count completed/skipped listening time once. A track start and its
        # completion describe the same session and must not both add duration.
        terminal_events = listening_events.filter(event_type__in=('complete', 'skip'))
        played_events = listening_events.filter(event_type='played')
        progress_events = listening_events.filter(event_type='progress')
        total_seconds = 0
        today_seconds = 0
        progress_session_ids = set(
            progress_events.exclude(metadata__session_id__isnull=True)
            .values_list('metadata__session_id', flat=True)
            .distinct()
        ) | set(
            played_events.exclude(metadata__session_id__isnull=True)
            .values_list('metadata__session_id', flat=True)
            .distinct()
        )
        for event in terminal_events:
            metadata = event.metadata if isinstance(event.metadata, dict) else {}
            if metadata.get('session_id') in progress_session_ids:
                continue
            duration = max(0, event.duration_seconds or 0)
            position = max(0, event.position_seconds or 0)
            if event.event_type == 'complete':
                listened = duration if duration > 0 else max(position, 1)
            else:
                listened = position
            total_seconds += listened
            if timezone.localtime(event.created_at) >= today_start:
                today_seconds += listened

        # A 'played' event counts a track once after the two-minute threshold;
        # its duration is still listening time. Later progress segments in the
        # same session are additive and must not suppress this first segment.
        for event in played_events:
            listened = max(0.0, event.position_seconds or 0.0)
            total_seconds += listened
            if timezone.localtime(event.created_at) >= today_start:
                today_seconds += listened

        # Progress segments survive app termination and are deduplicated by client ID.
        for event in progress_events:
            listened = max(0.0, event.position_seconds or 0.0)
            total_seconds += listened
            if timezone.localtime(event.created_at) >= today_start:
                today_seconds += listened

        # Streaks are based only on actual listening events. Likes, searches,
        # queue generation, and profile activity must not keep a music streak
        # alive.
        history_rows = ListeningHistory.objects.filter(user=user).exclude(album__iexact=BLOCKED_ALBUM_TITLE)
        active_dates = sorted(
            set(listening_events.values_list('created_at__date', flat=True)) |
            set(history_rows.values_list('last_played_at__date', flat=True)),
            reverse=True,
        )
        day_streak = 0
        if active_dates:
            today = now.date()
            latest_date = active_dates[0]
            if latest_date in (today, today - timedelta(days=1)):
                expected = latest_date
                for active_date in active_dates:
                    if active_date != expected:
                        break
                    day_streak += 1
                    expected -= timedelta(days=1)

        # Count consecutive active clock-hour buckets. The latest bucket must
        # be this hour or the immediately preceding hour to remain current.
        active_hours = set()
        for timestamp in listening_events.values_list('created_at', flat=True):
            local_timestamp = timezone.localtime(timestamp)
            active_hours.add(local_timestamp.replace(minute=0, second=0, microsecond=0))
        for timestamp in history_rows.values_list('last_played_at', flat=True):
            local_timestamp = timezone.localtime(timestamp)
            active_hours.add(local_timestamp.replace(minute=0, second=0, microsecond=0))
        ordered_hours = sorted(active_hours, reverse=True)
        current_hour = now.replace(minute=0, second=0, microsecond=0)
        hour_streak = 0
        if ordered_hours and ordered_hours[0] >= current_hour - timedelta(hours=1):
            expected_hour = ordered_hours[0]
            for active_hour in ordered_hours:
                if active_hour != expected_hour:
                    break
                hour_streak += 1
                expected_hour -= timedelta(hours=1)

        top_song_rows = history_rows.order_by('-play_count', '-last_played_at')[:10]
        top_songs = [{
            'song_id': row.song_id,
            'title': row.title or 'Unknown Track',
            'artist': row.artist or 'Unknown Artist',
            'plays': row.play_count,
            'image_url': row.image_url,
        } for row in top_song_rows]

        # Aggregate genre identity from metadata captured with play events.
        genre_counts = {}
        for row in history_rows.only('metadata', 'play_count'):
            metadata = row.metadata if isinstance(row.metadata, dict) else {}
            genre = str(metadata.get('genre') or metadata.get('category') or '').strip()
            if genre:
                genre_counts[genre] = genre_counts.get(genre, 0) + row.play_count
        top_genre = max(genre_counts, key=genre_counts.get) if genre_counts else ''
        genres = [
            {'genre': name, 'plays': count}
            for name, count in sorted(genre_counts.items(), key=lambda item: item[1], reverse=True)[:8]
        ]

        # Daily play counts for streak heatmap over the past 365 days
        one_year_ago = (now - timedelta(days=365)).date()
        daily_play_counts = (
            listening_events.filter(event_type='played', created_at__date__gte=one_year_ago)
            .values('created_at__date')
            .annotate(count=Count('id'))
        )
        daily_plays = {
            row['created_at__date'].strftime('%Y-%m-%d'): row['count']
            for row in daily_play_counts
            if row.get('created_at__date')
        }
        for d in active_dates:
            if d >= one_year_ago:
                d_str = d.strftime('%Y-%m-%d')
                if d_str not in daily_plays:
                    daily_plays[d_str] = 1

        return Response({
            'total_played_hours': round(total_seconds / 3600.0, 1),
            'total_played_minutes': total_seconds // 60,
            'daily_minutes': round(today_seconds / 60.0),
            'listening_streak_days': day_streak,
            'listening_streak_hours': hour_streak,
            'total_plays': history_rows.aggregate(total=Sum('play_count'))['total'] or 0,
            'total_likes': LikedSong.objects.filter(user=user).count(),
            'top_songs': top_songs,
            'top_genre': top_genre,
            'genres': genres,
            'daily_plays': daily_plays,
        })

