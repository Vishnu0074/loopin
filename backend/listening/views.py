from django.db import transaction
from rest_framework.permissions import IsAdminUser, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from catalog.views import service_disabled_response, service_is_enabled
from .models import AudioSettings, LikedSong, ListeningEvent
from .serializers import AudioSettingsSerializer, LikedSongSerializer, ListeningEventSerializer

def _song_payload(request):
    return {'song_id':str(request.data.get('song_id','')).strip(),'title':str(request.data.get('title','')).strip(),'artist':str(request.data.get('artist','')).strip(),'album':str(request.data.get('album','')).strip(),'image_url':str(request.data.get('image_url','')).strip()}

class EventView(APIView):
    permission_classes=[IsAuthenticated]
    @transaction.atomic
    def post(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        serializer=ListeningEventSerializer(data=request.data); serializer.is_valid(raise_exception=True); event=serializer.save(user=request.user)
        if event.event_type=='like':
            LikedSong.objects.update_or_create(user=request.user,song_id=event.song_id,defaults={'title':event.title,'artist':event.artist,'album':event.album,'image_url':event.metadata.get('image_url','')})
        elif event.event_type=='dislike': LikedSong.objects.filter(user=request.user,song_id=event.song_id).delete()
        return Response({'ok':True},status=201)

class LikesView(APIView):
    permission_classes=[IsAuthenticated]
    def get(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        return Response({'likes':LikedSongSerializer(LikedSong.objects.filter(user=request.user),many=True).data})
    @transaction.atomic
    def post(self,request):
        if not service_is_enabled('listening_sync'): return service_disabled_response('listening_sync')
        payload=_song_payload(request)
        if not payload['song_id'] or not payload['title']: return Response({'detail':'song_id and title are required.'},status=400)
        row=LikedSong.objects.filter(user=request.user,song_id=payload['song_id']).first()
        if row: row.delete(); return Response({'liked':False})
        row=LikedSong.objects.create(user=request.user,**payload)
        ListeningEvent.objects.create(user=request.user,song_id=row.song_id,title=row.title,artist=row.artist,album=row.album,event_type='like',metadata={'image_url':row.image_url})
        return Response({'liked':True,'song':LikedSongSerializer(row).data},status=201)

class AdminListeningView(APIView):
    permission_classes=[IsAdminUser]
    def get(self,request):
        try: page=max(1,int(request.query_params.get('page',1))); page_size=min(100,max(1,int(request.query_params.get('page_size',25))))
        except (TypeError,ValueError): page,page_size=1,25
        event_type=request.query_params.get('type','all').lower()
        if event_type not in ('all','like','dislike','history'): event_type='all'
        qs=ListeningEvent.objects.select_related('user').order_by('-created_at')
        if event_type in ('like','dislike'): qs=qs.filter(event_type=event_type)
        elif event_type=='history': qs=qs.exclude(event_type__in=('like','dislike'))
        total=qs.count(); start=(page-1)*page_size; rows=qs[start:start+page_size]
        return Response({'items':[{'id':row.id,'user_id':row.user_id,'email':row.user.email,'song_id':row.song_id,'title':row.title,'artist':row.artist,'album':row.album,'event_type':row.event_type,'position_seconds':row.position_seconds,'duration_seconds':row.duration_seconds,'created_at':row.created_at,'image_url':row.metadata.get('image_url','') if isinstance(row.metadata,dict) else ''} for row in rows],
                         'total':total,'page':page,'page_size':page_size,'has_next':start+page_size<total})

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
        rows=ListeningEvent.objects.filter(user=request.user).order_by('-created_at')[:200]; return Response(ListeningEventSerializer(rows,many=True).data)

class StatsView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if not service_is_enabled('listening_sync'):
            return service_disabled_response('listening_sync')

        from datetime import timedelta
        from django.utils import timezone
        from django.db.models import Count, Max

        user = request.user
        events = ListeningEvent.objects.filter(user=user)

        # 1. Total listening duration
        play_events = events.filter(event_type__in=['play', 'complete', 'skip'])
        total_seconds = 0
        for ev in play_events:
            dur = ev.duration_seconds or 0
            pos = ev.position_seconds or 0
            if ev.event_type == 'complete':
                total_seconds += (dur if dur > 0 else 180)
            elif ev.event_type == 'skip':
                total_seconds += (pos if pos > 0 else 30)
            elif ev.event_type == 'play':
                total_seconds += (dur if dur > 0 else 180)

        total_hours = round(total_seconds / 3600.0, 1)

        # 2. Daily minutes
        now = timezone.now()
        today_start = now.replace(hour=0, minute=0, second=0, microsecond=0)
        today_events = play_events.filter(created_at__gte=today_start)
        today_seconds = 0
        for ev in today_events:
            dur = ev.duration_seconds or 0
            pos = ev.position_seconds or 0
            if ev.event_type == 'complete':
                today_seconds += (dur if dur > 0 else 180)
            elif ev.event_type == 'skip':
                today_seconds += (pos if pos > 0 else 30)
            elif ev.event_type == 'play':
                today_seconds += (dur if dur > 0 else 180)

        daily_minutes = round(today_seconds / 60.0)

        # 3. Streak
        event_dates = sorted(
            set(events.values_list('created_at__date', flat=True)),
            reverse=True
        )
        streak = 0
        if event_dates:
            today_date = now.date()
            yesterday_date = today_date - timedelta(days=1)
            if event_dates[0] in (today_date, yesterday_date):
                current_expected = event_dates[0]
                for d in event_dates:
                    if d == current_expected:
                        streak += 1
                        current_expected -= timedelta(days=1)
                    else:
                        break

        # 4. Top songs
        top_song_rows = (
            play_events.exclude(song_id='')
            .values('song_id', 'title', 'artist')
            .annotate(plays=Count('id'), latest=Max('created_at'))
            .order_by('-plays', '-latest')[:10]
        )

        top_songs = []
        for row in top_song_rows:
            sample_event = events.filter(song_id=row['song_id']).exclude(metadata={}).first()
            img = ''
            if sample_event and isinstance(sample_event.metadata, dict):
                img = sample_event.metadata.get('image_url', '')
            top_songs.append({
                'song_id': row['song_id'],
                'title': row['title'] or 'Unknown Track',
                'artist': row['artist'] or 'Unknown Artist',
                'plays': row['plays'],
                'image_url': img,
            })

        total_likes = LikedSong.objects.filter(user=user).count()
        total_plays_count = play_events.filter(event_type__in=['play', 'complete']).count()

        return Response({
            'total_played_hours': total_hours,
            'daily_minutes': int(daily_minutes),
            'listening_streak_days': streak,
            'total_plays': total_plays_count,
            'total_likes': total_likes,
            'top_songs': top_songs,
        })
