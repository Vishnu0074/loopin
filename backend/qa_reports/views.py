import json
import logging
import re
from datetime import datetime, timezone as datetime_timezone
from pathlib import Path
from uuid import uuid4

from django.conf import settings
from django.core.files.base import ContentFile
from django.core.files.storage import FileSystemStorage
from django.core.files.uploadhandler import FileUploadHandler, StopUpload
from django.db import transaction
from django.utils import timezone
from .models import QAReport, QAScreenshot
from rest_framework import status
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

logger = logging.getLogger(__name__)
MAX_SCREENSHOTS = 1
MAX_IMAGE_BYTES = 8 * 1024 * 1024
MAX_TOTAL_UPLOAD_BYTES = 9 * 1024 * 1024
MAX_LOG_BYTES = 1 * 1024 * 1024
ALLOWED_IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".heic", ".heif", ".avif", ".tif", ".tiff"}


def qa_storage():
    """Private storage; use durable S3-compatible storage in production."""
    bucket = getattr(settings, "QA_S3_BUCKET", "")
    if bucket:
        from storages.backends.s3 import S3Storage
        return S3Storage(
            bucket_name=bucket,
            endpoint_url=getattr(settings, "QA_S3_ENDPOINT_URL", "") or None,
            region_name=getattr(settings, "QA_S3_REGION", "auto"),
            access_key=getattr(settings, "QA_S3_ACCESS_KEY", ""),
            secret_key=getattr(settings, "QA_S3_SECRET_KEY", ""),
            addressing_style="path" if getattr(settings, "QA_S3_ENDPOINT_URL", "") else "virtual",
            querystring_auth=True,
            file_overwrite=False,
        )
    return FileSystemStorage(location=settings.QA_MEDIA_ROOT)


class QAUploadLimitHandler(FileUploadHandler):
    """Enforce byte limits as multipart data streams in, before large buffering."""

    def __init__(self, request=None):
        super().__init__(request)
        self.total_bytes = 0
        self.current_file_bytes = 0
        self.screenshot_count = 0
        self.field_name = ""
        self.exceeded = False
        self.reason = ""

    def new_file(self, *args, **kwargs):
        super().new_file(*args, **kwargs)
        self.field_name = kwargs.get("field_name") or (args[0] if args else "")
        self.current_file_bytes = 0
        if self.field_name not in {"screenshots", "diagnostic_log"}:
            self._stop("Unexpected upload file field.")
        if self.field_name == "screenshots":
            self.screenshot_count += 1
            if self.screenshot_count > MAX_SCREENSHOTS:
                self._stop("Upload one screenshot per request.")

    def receive_data_chunk(self, raw_data, start):
        size = len(raw_data)
        self.current_file_bytes += size
        self.total_bytes += size
        limit = MAX_IMAGE_BYTES if self.field_name == "screenshots" else MAX_LOG_BYTES
        if self.current_file_bytes > limit:
            self._stop("The uploaded file exceeds its size limit.")
        if self.total_bytes > MAX_TOTAL_UPLOAD_BYTES:
            self._stop("The total upload exceeds 9 MB.")
        return raw_data

    def file_complete(self, file_size):
        return None

    def _stop(self, reason):
        self.exceeded = True
        self.reason = reason
        raise StopUpload(connection_reset=False)


def _safe_filename(value, fallback):
    name = Path(value or fallback).name
    name = re.sub(r"[^A-Za-z0-9._-]", "_", name)
    return name[:120] or fallback


def _has_valid_image_signature(uploaded_file, extension):
    uploaded_file.seek(0)
    header = uploaded_file.read(12)
    uploaded_file.seek(0)
    if extension in {".jpg", ".jpeg"}:
        return header.startswith(b"\xff\xd8\xff")
    if extension == ".png":
        return header.startswith(b"\x89PNG\r\n\x1a\n")
    if extension == ".webp":
        return header[:4] == b"RIFF" and header[8:12] == b"WEBP"
    if extension == ".gif":
        return header.startswith((b"GIF87a", b"GIF89a"))
    if extension == ".bmp":
        return header.startswith(b"BM")
    if extension in {".heic", ".heif", ".avif"}:
        return len(header) >= 12 and header[4:8] == b"ftyp" and header[8:12] in {
            b"heic", b"heix", b"hevc", b"hevx", b"mif1", b"msf1", b"avif", b"avis"
        }
    if extension in {".tif", ".tiff"}:
        return header.startswith((b"II*\x00", b"MM\x00*"))
    return False


class QAReportAccessView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        return Response({"can_upload": True})


class QAReportUploadView(APIView):
    permission_classes = [IsAuthenticated]
    parser_classes = [MultiPartParser, FormParser]

    def post(self, request):
        django_request = request._request
        handler = QAUploadLimitHandler(django_request)
        django_request.upload_handlers.insert(0, handler)

        content_length = int(request.META.get("CONTENT_LENGTH") or 0)
        if content_length > MAX_TOTAL_UPLOAD_BYTES + 512 * 1024:
            return Response({"detail": "The total upload must be 9 MB or smaller."}, status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE)

        screenshots = request.FILES.getlist("screenshots")
        diagnostic_log = request.FILES.get("diagnostic_log")
        if handler.exceeded:
            return Response({"detail": handler.reason}, status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE)
        if len(screenshots) > MAX_SCREENSHOTS:
            return Response({"detail": "Upload one screenshot per request."}, status=status.HTTP_400_BAD_REQUEST)
        if not screenshots and diagnostic_log is None:
            return Response({"detail": "Attach one screenshot or a diagnostic log."}, status=status.HTTP_400_BAD_REQUEST)

        metadata_raw = request.data.get("metadata", "{}")
        try:
            metadata = json.loads(metadata_raw) if isinstance(metadata_raw, str) else metadata_raw
        except (TypeError, ValueError):
            return Response({"detail": "metadata must be valid JSON."}, status=status.HTTP_400_BAD_REQUEST)
        if not isinstance(metadata, dict) or len(json.dumps(metadata)) > 20000:
            return Response({"detail": "metadata must be a JSON object no larger than 20 KB."}, status=status.HTTP_400_BAD_REQUEST)

        for image in screenshots:
            extension = Path(image.name).suffix.lower()
            if extension not in ALLOWED_IMAGE_EXTENSIONS:
                return Response({"detail": f"Unsupported screenshot format: {extension or 'unknown'}."}, status=status.HTTP_400_BAD_REQUEST)
            if image.size <= 0 or image.size > MAX_IMAGE_BYTES:
                return Response({"detail": "Each screenshot must be between 1 byte and 8 MB."}, status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE)
            if not _has_valid_image_signature(image, extension):
                return Response({"detail": f"The file {image.name} is not a valid supported image."}, status=status.HTTP_400_BAD_REQUEST)
        if diagnostic_log is not None and (diagnostic_log.size <= 0 or diagnostic_log.size > MAX_LOG_BYTES):
            return Response({"detail": "The diagnostic log must be between 1 byte and 1 MB."}, status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE)

        supplied_session = str(request.data.get("session_id", "")).strip()
        session_id = re.sub(r"[^A-Za-z0-9_-]", "", supplied_session)[:64] or uuid4().hex
        report_id = uuid4().hex
        created_at = timezone.now()
        prefix = f"qa_reports/{request.user.pk}/{created_at:%Y/%m/%d}/{report_id}"
        storage = qa_storage()
        stored_screenshots = []
        screenshot_records = []
        image_metadata = metadata.get("images", [])

        try:
            for index, image in enumerate(screenshots, start=1):
                original_name = _safe_filename(image.name, f"screenshot_{index}.png")
                storage_path = storage.save(f"{prefix}/screenshots/{index:02d}_{original_name}", image)
                image_info = image_metadata[index - 1] if isinstance(image_metadata, list) and len(image_metadata) >= index else {}
                captured_at = None
                captured_timestamp = image_info.get("captured_at") if isinstance(image_info, dict) else None
                if captured_timestamp:
                    try:
                        captured_at = datetime.fromtimestamp(float(captured_timestamp) / 1000, tz=datetime_timezone.utc)
                    except (TypeError, ValueError, OverflowError):
                        captured_at = None
                record = {
                    "original_name": original_name, "storage_path": storage_path,
                    "size": image.size, "content_type": image.content_type or "application/octet-stream",
                    "captured_at": captured_at,
                }
                stored_screenshots.append({**record, "captured_at": captured_at.isoformat() if captured_at else None})
                screenshot_records.append(record)

            stored_log = storage.save(f"{prefix}/diagnostics/diagnostic_log.jsonl", diagnostic_log) if diagnostic_log is not None else None
            manifest = {
                "report_id": report_id, "session_id": session_id, "created_at": created_at.isoformat(),
                "contributor": {"id": request.user.pk, "username": request.user.get_username()},
                "metadata": metadata, "screenshots": stored_screenshots, "diagnostic_log": stored_log,
            }
            manifest_path = storage.save(f"{prefix}/manifest.json", ContentFile(json.dumps(manifest, indent=2).encode("utf-8")))

            with transaction.atomic():
                report = QAReport.objects.create(
                    report_id=report_id, session_id=session_id, contributor=request.user,
                    created_at=created_at, metadata=metadata, diagnostic_log_path=stored_log or "",
                    manifest_path=manifest_path,
                )
                QAScreenshot.objects.bulk_create([
                    QAScreenshot(
                        report=report, original_name=item["original_name"], storage_path=item["storage_path"],
                        content_type=item["content_type"], size_bytes=item["size"], captured_at=item["captured_at"],
                    ) for item in screenshot_records
                ])
        except Exception:
            logger.exception("QA upload failed for user_id=%s", request.user.pk)
            raise

        return Response({
            "report_id": report_id, "session_id": session_id,
            "screenshot_count": len(stored_screenshots),
            "diagnostic_log_uploaded": stored_log is not None,
            "manifest_path": manifest_path, "created_at": created_at.isoformat(),
        }, status=status.HTTP_201_CREATED)
