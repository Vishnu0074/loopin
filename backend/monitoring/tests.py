from datetime import timedelta
from django.contrib.auth import get_user_model
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient
from .models import RequestAggregate, TelemetryBatch


class MonitoringApiTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user(username="listener", password="test-pass")
        self.admin = get_user_model().objects.create_superuser(
            username="monitor-admin", email="monitor@example.com", password="test-pass"
        )
        self.client = APIClient()

    def test_telemetry_requires_authentication(self):
        response = self.client.post("/api/monitoring/telemetry/batch/", {}, format="json")
        self.assertEqual(response.status_code, 401)

    def test_telemetry_accepts_valid_aggregated_batch(self):
        self.client.force_authenticate(self.user)
        now = timezone.now()
        response = self.client.post("/api/monitoring/telemetry/batch/", {
            "app_version": "2.1.0",
            "platform": "android",
            "session_id": "session_123456",
            "period_start": (now - timedelta(minutes=15)).isoformat(),
            "period_end": now.isoformat(),
            "metrics": {
                "api_requests": 4,
                "failed_requests": 1,
                "total_request_bytes": 100,
                "total_response_bytes": 900,
                "duplicate_requests": 1,
                "average_latency_ms": 120,
            },
            "screens": [{
                "screen": "home", "requests": 4, "response_bytes": 900,
                "failures": 1, "duplicates": 1, "average_loading_ms": 120,
            }],
            "playback": {"direct_sessions": 1, "proxy_sessions": 0, "total_playback_seconds": 240},
        }, format="json")
        self.assertEqual(response.status_code, 202)
        self.assertEqual(TelemetryBatch.objects.count(), 1)

    def test_monitoring_summary_is_admin_only(self):
        self.client.force_authenticate(self.user)
        self.assertEqual(self.client.get("/api/monitoring/summary/").status_code, 403)
        self.client.force_authenticate(self.admin)
        now = timezone.now().replace(second=0, microsecond=0)
        RequestAggregate.objects.create(
            bucket_started_at=now, endpoint="api/listening/stats/", method="GET",
            platform="android", app_version="2.1.0", status_code=200,
            request_count=2, request_bytes=0, response_bytes=2048,
            total_duration_ms=300, latency_histogram=[0, 0, 0, 1, 1, 0, 0, 0, 0, 0],
        )
        response = self.client.get("/api/monitoring/summary/")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["server"]["request_count"], 2)
        self.assertEqual(response.data["server"]["response_bytes"], 2048)
