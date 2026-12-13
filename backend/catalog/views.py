import hashlib
from django.db import IntegrityError, transaction
from django.db.models import F
from django.http import FileResponse, HttpResponseRedirect
from django.utils import timezone
from rest_framework.permissions import AllowAny, IsAdminUser
from rest_framework.response import Response
from rest_framework.views import APIView
from .models import InstallationDownload, PlatformSettings, ServiceControl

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
        response = Response({
            'services': {
                key: {
                    'label': row.label,
                    'enabled': row.enabled,
                    'message': row.message,
                }
                for key, row in rows.items()
            }
        })
        response['Cache-Control'] = 'public, max-age=60'
        return response


def _resolve_apk_info(request, settings):
    """Return (apk_url, apk_available) for the given PlatformSettings row."""
    apk_url = ''
    apk_available = False
    if settings:
        if settings.apk_file:
            try:
                apk_available = settings.apk_file.storage.exists(settings.apk_file.name)
            except Exception:
                apk_available = False
            if apk_available:
                apk_url = request.build_absolute_uri('/api/catalog/installation/download/apk/')
        elif settings.apk_url:
            apk_url = settings.apk_url
            apk_available = True
    return apk_url, apk_available


class InstallationConfigView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        settings = PlatformSettings.objects.first()
        apk_url, apk_available = _resolve_apk_info(request, settings)
        ide_url = settings.ide_url if settings else 'https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix'
        response = Response({
            'apk_url': apk_url,
            'apk_available': apk_available,
            'ide_url': ide_url,
            'apk_downloads': settings.apk_downloads if settings else 0,
            'ide_downloads': settings.ide_downloads if settings else 0,
        })
        response['Cache-Control'] = 'public, max-age=300'
        return response


class AppUpdateView(APIView):
    """Public endpoint returning the admin-configured app update notification."""
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        settings = PlatformSettings.objects.first()
        apk_url, apk_available = _resolve_apk_info(request, settings)
        response = Response({
            'update_available': bool(settings and settings.update_available),
            'latest_version': (settings.update_version or '').strip() if settings else '',
            'title': (settings.update_title or '').strip() if settings else '',
            'short_description': (settings.update_short_description or '').strip() if settings else '',
            'detailed_description': (settings.update_detailed_description or '').strip() if settings else '',
            'apk_url': apk_url,
            'apk_available': apk_available,
            'updated_at': settings.updated_at.isoformat() if settings else None,
        })
        response['Cache-Control'] = 'public, max-age=60'
        return response


def _download_fingerprint(request):
    forwarded = request.META.get('HTTP_X_FORWARDED_FOR', '').split(',')[0].strip()
    ip = forwarded or request.META.get('REMOTE_ADDR', '')
    agent = request.META.get('HTTP_USER_AGENT', '')
    return hashlib.sha256(f'{ip}|{agent}'.encode()).hexdigest()


def _record_install_download(request, settings, kind, target):
    today = timezone.localdate()
    fingerprint = _download_fingerprint(request)
    target_hash = hashlib.sha256(target.encode()).hexdigest()
    try:
        with transaction.atomic():
            _, created = InstallationDownload.objects.get_or_create(
                kind=kind,
                fingerprint=fingerprint,
                target=target_hash,
                downloaded_on=today,
            )
            if created:
                field = 'apk_downloads' if kind == 'apk' else 'ide_downloads'
                PlatformSettings.objects.filter(pk=settings.pk).update(**{field: F(field) + 1})
                return True
    except IntegrityError:
        return False
    return False


class InstallationDownloadView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request, kind):
        settings = PlatformSettings.objects.first()
        if settings is None:
            return Response({'detail': 'Installation is not configured.'}, status=404)

        if kind == 'apk':
            if settings.apk_file:
                target = settings.apk_file.name
                if not settings.apk_file.storage.exists(settings.apk_file.name):
                    return Response({'detail': 'Configured APK file is missing.'}, status=404)
                _record_install_download(request, settings, kind, target)
                response = FileResponse(settings.apk_file.open('rb'), content_type='application/vnd.android.package-archive')
                response['Content-Disposition'] = f'attachment; filename="{settings.apk_file.name.rsplit("/", 1)[-1]}"'
                return response
            target = settings.apk_url
            if not target:
                return Response({'detail': 'APK is not available yet.'}, status=404)
        elif kind == 'ide':
            target = settings.ide_url
            if not target:
                return Response({'detail': 'VS Code extension is not configured.'}, status=404)
        else:
            return Response({'detail': 'Unknown installation type.'}, status=404)

        _record_install_download(request, settings, kind, target)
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


class YouTubeMusicSearchView(APIView):
    """Small metadata-only search endpoint for the browser companion player."""

    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        query = str(request.query_params.get("q", "")).strip()
        if not query:
            return Response({"results": [], "count": 0})
        try:
            limit = max(1, min(int(request.query_params.get("limit", 20)), 40))
        except (TypeError, ValueError):
            limit = 20
        from recommendations.engine import _fetch_candidates

        results = _fetch_candidates(query)[:limit]
        return Response({"results": results, "count": len(results), "provider": "youtube_music"})
