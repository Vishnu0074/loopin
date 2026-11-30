from django.contrib.auth import authenticate
from django.contrib.auth.models import User
from django.db import transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import AllowAny, IsAuthenticated, IsAdminUser
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.tokens import RefreshToken
from .serializers import RegisterSerializer, UserSerializer
from catalog.views import service_map
from catalog.models import PlatformSettings
from listening.models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory
from playlists.models import Playlist

class RegisterView(APIView):
    permission_classes=[AllowAny]; authentication_classes=[]
    def post(self,request):
        settings = PlatformSettings.objects.first()
        if settings and settings.max_users > 0 and User.objects.filter(is_staff=False).count() >= settings.max_users:
            return Response({'detail': 'Registration is temporarily closed because the user limit has been reached.'}, status=403)
        if not service_map()['registration'].enabled: return Response({'detail':service_map()['registration'].message or 'Registration is temporarily unavailable.'},status=503)
        serializer=RegisterSerializer(data=request.data); serializer.is_valid(raise_exception=True); user=serializer.save()
        return Response({'user':UserSerializer(user).data,'registered':True},status=status.HTTP_201_CREATED)
class LoginView(APIView):
    permission_classes=[AllowAny]; authentication_classes=[]
    def post(self,request):
        identifier=request.data.get('email',request.data.get('username','')).strip().lower(); password=request.data.get('password','')
        match=User.objects.filter(email__iexact=identifier).first(); user=authenticate(request,username=match.username if match else identifier,password=password)
        if user is None or not user.is_active: return Response({'detail':'Invalid email or password.'},status=401)
        refresh=RefreshToken.for_user(user); return Response({'user':UserSerializer(user).data,'access':str(refresh.access_token),'refresh':str(refresh)})
class MeView(APIView):
    permission_classes=[IsAuthenticated]
    def get(self,request): return Response(UserSerializer(request.user).data)


class MusicPreferencesView(APIView):
    permission_classes = [IsAuthenticated]

    def _profile(self, user):
        from .models import UserProfile
        try:
            return user.profile
        except UserProfile.DoesNotExist:
            return UserProfile.objects.create(user=user, phone_number=None)

    def get(self, request):
        profile = self._profile(request.user)
        return Response({
            'preferred_languages': profile.preferred_languages or [],
            'preferred_artists': profile.preferred_artists or [],
            'onboarding_completed': profile.onboarding_completed,
            'minimum_languages': 3,
        })

    def patch(self, request):
        profile = self._profile(request.user)
        languages = request.data.get('preferred_languages', profile.preferred_languages or [])
        artists = request.data.get('preferred_artists', profile.preferred_artists or [])
        if not isinstance(languages, list) or not isinstance(artists, list):
            return Response({'detail': 'Languages and artists must be lists.'}, status=400)
        languages = list(dict.fromkeys(str(value).strip() for value in languages if str(value).strip()))
        artists = list(dict.fromkeys(str(value).strip() for value in artists if str(value).strip()))
        if len(languages) < 3:
            return Response({'detail': 'Choose at least three preferred languages.'}, status=400)
        if len(languages) > 12 or len(artists) > 30:
            return Response({'detail': 'Choose up to 12 languages and 30 artists.'}, status=400)
        profile.preferred_languages = languages
        profile.preferred_artists = artists
        profile.onboarding_completed = True
        profile.save(update_fields=['preferred_languages', 'preferred_artists', 'onboarding_completed', 'updated_at'])
        return Response({
            'preferred_languages': profile.preferred_languages,
            'preferred_artists': profile.preferred_artists,
            'onboarding_completed': profile.onboarding_completed,
        })


class AdminUsersView(APIView):
    permission_classes = [IsAdminUser]
    def get(self, request):
        try:
            page = max(1, int(request.query_params.get('page', 1))); page_size = min(100, max(1, int(request.query_params.get('page_size', 25))))
        except (TypeError, ValueError): page, page_size = 1, 25
        search = request.query_params.get('search', '').strip()
        qs = User.objects.all().order_by('-date_joined')
        if search: qs = qs.filter(email__icontains=search) | qs.filter(username__icontains=search)
        total = qs.count(); start = (page - 1) * page_size; users = qs[start:start + page_size]
        settings = PlatformSettings.objects.first(); non_staff_count = User.objects.filter(is_staff=False).count()
        return Response({'users':[{'id':u.id,'email':u.email,'username':u.username,'is_active':u.is_active,'is_staff':u.is_staff,'date_joined':u.date_joined} for u in users],
                         'total':total,'page':page,'page_size':page_size,'total_users':non_staff_count,'max_users':settings.max_users if settings else 0,'has_next':start+page_size<total})
    def patch(self, request):
        user_id=request.data.get('user_id')
        if not user_id: return Response({'detail':'user_id is required.'},status=400)
        try: user=User.objects.get(pk=user_id)
        except User.DoesNotExist: return Response({'detail':'User not found.'},status=404)
        if user==request.user: return Response({'detail':'You cannot disable your own admin account.'},status=400)
        if 'is_active' not in request.data: return Response({'detail':'is_active is required.'},status=400)
        user.is_active=bool(request.data['is_active']); user.save(update_fields=['is_active'])
        return Response({'id':user.id,'is_active':user.is_active})

class AdminUserLimitView(APIView):
    permission_classes=[IsAdminUser]
    def get(self,request):
        settings,_=PlatformSettings.objects.get_or_create(pk=1)
        return Response({'max_users':settings.max_users,'total_users':User.objects.filter(is_staff=False).count()})
    def patch(self,request):
        try: max_users=max(0,int(request.data.get('max_users',0)))
        except (TypeError,ValueError): return Response({'detail':'max_users must be a non-negative integer.'},status=400)
        settings,_=PlatformSettings.objects.get_or_create(pk=1); settings.max_users=max_users; settings.save(update_fields=['max_users','updated_at'])
        return Response({'max_users':settings.max_users,'total_users':User.objects.filter(is_staff=False).count()})


class UserDataControlsView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        action = str(request.data.get('action', '')).strip().lower()
        password = str(request.data.get('password', ''))
        if action not in {'reset_recommendations', 'clear_personal_data', 'delete_account'}:
            return Response({'detail': 'Choose a valid data action.'}, status=400)
        if not password or not request.user.check_password(password):
            return Response({'detail': 'Your current password is incorrect.'}, status=400)

        user = request.user
        if action == 'reset_recommendations':
            # These rows are recommendation manifests, not listening history.
            ListeningEvent.objects.filter(
                user=user, event_type__in=('queue_generate', 'recommendation')
            ).delete()
            profile = getattr(user, 'profile', None)
            if profile is None:
                return Response({'detail': 'Your account profile could not be found.'}, status=409)
            profile.recommendation_reset_at = timezone.now()
            profile.save(update_fields=['recommendation_reset_at', 'updated_at'])
            return Response({'ok': True, 'action': action, 'detail': 'Your recommendation profile has been reset.'})

        if action == 'delete_account' and user.is_staff:
            return Response({'detail': 'Staff accounts cannot be deleted from this screen.'}, status=403)

        with transaction.atomic():
            # Private QA uploads are user-linked personal data too. Remove the
            # stored objects as well as their database records.
            from qa_reports.models import QAReport
            from qa_reports.views import qa_storage
            reports = list(QAReport.objects.filter(contributor=user).prefetch_related('screenshots'))
            storage = qa_storage()
            for report in reports:
                paths = [report.manifest_path, report.diagnostic_log_path]
                paths.extend(item.storage_path for item in report.screenshots.all())
                for path in paths:
                    if path:
                        storage.delete(path)
            QAReport.objects.filter(contributor=user).delete()

            if action == 'clear_personal_data':
                Playlist.objects.filter(user=user).delete()
                LikedSong.objects.filter(user=user).delete()
                ListeningEvent.objects.filter(user=user).delete()
                ListeningHistory.objects.filter(user=user).delete()
                AudioSettings.objects.filter(user=user).delete()
                profile = getattr(user, 'profile', None)
                if profile is not None:
                    profile.recommendation_reset_at = timezone.now()
                    profile.save(update_fields=['recommendation_reset_at', 'updated_at'])
                return Response({'ok': True, 'action': action, 'detail': 'Your personal music data has been cleared.'})

            user.delete()
        return Response({'ok': True, 'action': action, 'detail': 'Your Loopin account and associated data have been deleted.'})
