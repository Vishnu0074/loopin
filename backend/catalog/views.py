from django.db.models import F
from django.http import HttpResponseRedirect
from rest_framework.permissions import AllowAny, IsAdminUser
from rest_framework.response import Response
from rest_framework.views import APIView
from .models import PlatformSettings, ServiceControl

DEFAULT_SERVICES = {
    'streaming': ('Music streaming', True),
    'search': ('Search', True),
    'recommendations': ('Personalized recommendations', True),
    'high_quality_audio': ('High quality audio', True),
    'registration': ('New account registration', True),
    'listening_sync': ('Listening history sync', True),
}


def service_map():
    rows = {row.key: row for row in ServiceControl.objects.all()}
    missing = [
        ServiceControl(key=key, label=label, enabled=enabled)
        for key, (label, enabled) in DEFAULT_SERVICES.items()
        if key not in rows
    ]
    if missing:
        ServiceControl.objects.bulk_create(missing, ignore_conflicts=True)
        rows = {row.key: row for row in ServiceControl.objects.all()}
    return rows


def service_is_enabled(key):
    row = service_map().get(key)
    return row is None or row.enabled


def service_disabled_response(key):
    row = service_map().get(key)
    message = (row.message if row else '') or f'{key.replace("_", " ").capitalize()} is temporarily unavailable.'
    return Response({'detail': message, 'service': key, 'enabled': False}, status=503)


class HealthView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        return Response({'status': 'ok', 'service': 'loopin-api'})


class PublicConfigView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        rows = service_map()
        return Response({
            'services': {
                key: {
                    'label': row.label,
                    'enabled': row.enabled,
                    'message': row.message,
                }
                for key, row in rows.items()
            }
        })


class InstallationConfigView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        settings = PlatformSettings.objects.first()
        apk_url = ''
        if settings:
            if settings.apk_file:
                apk_url = request.build_absolute_uri(settings.apk_file.url)
            elif settings.apk_url:
                apk_url = settings.apk_url
        ide_url = settings.ide_url if settings else 'https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix'
        return Response({'apk_url': apk_url, 'ide_url': ide_url, 'apk_downloads': settings.apk_downloads if settings else 0, 'ide_downloads': settings.ide_downloads if settings else 0})


class InstallationDownloadView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request, kind):
        settings = PlatformSettings.objects.first()
        if settings is None:
            return Response({'detail': 'Installation is not configured.'}, status=404)
        if kind == 'apk':
            if settings.apk_file:
                target = request.build_absolute_uri(settings.apk_file.url)
            elif settings.apk_url:
                target = settings.apk_url
            else:
                return Response({'detail': 'APK is not available yet.'}, status=404)
            PlatformSettings.objects.filter(pk=settings.pk).update(apk_downloads=F('apk_downloads') + 1)
        elif kind == 'ide':
            target = settings.ide_url
            if not target:
                return Response({'detail': 'VS Code extension is not configured.'}, status=404)
            PlatformSettings.objects.filter(pk=settings.pk).update(ide_downloads=F('ide_downloads') + 1)
        else:
            return Response({'detail': 'Unknown installation type.'}, status=404)
        return HttpResponseRedirect(target)


class AdminServicesView(APIView):
    permission_classes = [IsAdminUser]

    def get(self, request):
        rows = service_map()
        return Response({'services': [{'key': row.key, 'label': row.label, 'enabled': row.enabled, 'message': row.message, 'updated_at': row.updated_at} for row in rows.values()]})

    def patch(self, request):
        key = str(request.data.get('key', '')).strip()
        row = ServiceControl.objects.filter(key=key).first()
        if row is None:
            return Response({'detail': 'Unknown service'}, status=404)
        if 'enabled' in request.data:
            value = request.data['enabled']
            if isinstance(value, bool): row.enabled = value
            elif isinstance(value, str) and value.lower() in {'true', 'false'}: row.enabled = value.lower() == 'true'
            else: return Response({'detail': 'enabled must be a boolean.'}, status=400)
        if 'message' in request.data: row.message = str(request.data['message'])[:255]
        row.save(update_fields=['enabled', 'message', 'updated_at'])
        return Response({'key': row.key, 'label': row.label, 'enabled': row.enabled, 'message': row.message, 'updated_at': row.updated_at})
