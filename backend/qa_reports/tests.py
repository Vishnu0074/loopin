import tempfile
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.test import TestCase, override_settings
from rest_framework.test import APIClient
from django.core.files.uploadedfile import SimpleUploadedFile

from .models import QAScreenshot


class QAReportUploadTests(TestCase):
    def setUp(self):
        self.temp_media = tempfile.TemporaryDirectory()
        override = override_settings(QA_MEDIA_ROOT=self.temp_media.name)
        override.enable()
        self.addCleanup(override.disable)
        self.addCleanup(self.temp_media.cleanup)

        user_model = get_user_model()
        self.staff_user = user_model.objects.create_user(
            username="qa-staff", password="test-password", is_staff=True
        )
        self.regular_user = user_model.objects.create_user(
            username="qa-user", password="test-password", is_staff=False
        )
        self.client = APIClient()

    def test_staff_can_upload_screenshot_and_log(self):
        self.client.force_authenticate(self.staff_user)
        image = SimpleUploadedFile(
            "screen.png",
            b"\x89PNG\r\n\x1a\n" + b"qa-image-data",
            content_type="image/png",
        )
        log = SimpleUploadedFile(
            "diagnostics.jsonl",
            b'{"event":"test"}\n',
            content_type="application/json",
        )
        response = self.client.post(
            "/api/qa/upload/",
            {
                "session_id": "qa_test_session",
                "metadata": '{"platform":"android"}',
                "screenshots": [image],
                "diagnostic_log": log,
            },
            format="multipart",
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["screenshot_count"], 1)
        self.assertTrue(response.data["diagnostic_log_uploaded"])
        self.assertEqual(QAScreenshot.objects.count(), 1)

    def test_regular_authenticated_user_can_upload_without_allowlist(self):
        self.client.force_authenticate(self.regular_user)
        image = SimpleUploadedFile(
            "regular-user-screen.png",
            b"\\x89PNG\\r\\n\\x1a\\n" + b"qa-image-data",
            content_type="image/png",
        )
        response = self.client.post(
            "/api/qa/upload/",
            {"metadata": "{}", "screenshots": [image]},
            format="multipart",
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["screenshot_count"], 1)
        self.assertEqual(QAScreenshot.objects.count(), 1)

    def test_any_authenticated_user_can_check_qa_access(self):
        self.client.force_authenticate(self.regular_user)
        response = self.client.get("/api/qa/access/")
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.data["can_upload"])

    def test_accepts_25_screenshots(self):
        self.client.force_authenticate(self.staff_user)
        images = [
            SimpleUploadedFile(
                f"screen_{index}.png",
                b"\x89PNG\r\n\x1a\n" + b"image",
                content_type="image/png",
            )
            for index in range(25)
        ]
        response = self.client.post(
            "/api/qa/upload/",
            {"screenshots": images, "metadata": '{"images": []}'},
            format="multipart",
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["screenshot_count"], 25)
        self.assertEqual(QAScreenshot.objects.count(), 25)

    def test_accepts_image_larger_than_previous_15mb_limit(self):
        self.client.force_authenticate(self.staff_user)
        image = SimpleUploadedFile(
            "large_screen.png",
            b"\x89PNG\r\n\x1a\n" + (b"x" * (16 * 1024 * 1024)),
            content_type="image/png",
        )
        response = self.client.post(
            "/api/qa/upload/",
            {"screenshots": [image], "metadata": "{}"},
            format="multipart",
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["screenshot_count"], 1)

    @patch("qa_reports.views.MAX_IMAGE_BYTES", 10)
    def test_rejects_single_image_over_configured_limit(self, _mock_limit):
        self.client.force_authenticate(self.staff_user)
        image = SimpleUploadedFile(
            "oversized.png",
            b"\\x89PNG\\r\\n\\x1a\\n" + (b"x" * 11),
            content_type="image/png",
        )
        response = self.client.post(
            "/api/qa/upload/",
            {"screenshots": [image], "metadata": "{}"},
            format="multipart",
        )
        self.assertEqual(response.status_code, 413)

    @patch("qa_reports.views.MAX_TOTAL_UPLOAD_BYTES", 20)
    def test_rejects_aggregate_upload_over_configured_limit(self, _mock_limit):
        self.client.force_authenticate(self.staff_user)
        images = [
            SimpleUploadedFile(
                f"large_{index}.png",
                b"\\x89PNG\\r\\n\\x1a\\n" + (b"x" * 11),
                content_type="image/png",
            )
            for index in range(2)
        ]
        response = self.client.post(
            "/api/qa/upload/",
            {"screenshots": images, "metadata": "{}"},
            format="multipart",
        )
        self.assertEqual(response.status_code, 413)

    def test_rejects_more_than_thirty_screenshots(self):
        self.client.force_authenticate(self.staff_user)
        images = [
            SimpleUploadedFile(
                f"screen_{index}.png",
                b"\x89PNG\r\n\x1a\n" + b"image",
                content_type="image/png",
            )
            for index in range(31)
        ]
        response = self.client.post(
            "/api/qa/upload/",
            {"screenshots": images, "metadata": "{}"},
            format="multipart",
        )
        self.assertEqual(response.status_code, 400)
