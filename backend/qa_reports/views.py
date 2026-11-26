import json
import re
from datetime import datetime, timezone as datetime_timezone
from pathlib import Path
from uuid import uuid4

from django.conf import settings
from django.core.files.base import ContentFile
from django.core.files.storage import FileSystemStorage
from django.utils import timezone
from .models import QAReport, QAScreenshot
from rest_framework import status
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView


MAX_SCREENSHOTS = 30
MAX_IMAGE_BYTES = 25 * 1024 * 1024
MAX_TOTAL_UPLOAD_BYTES = 100 * 1024 * 1024
MAX_LOG_BYTES = 5 * 1024 * 1024
ALLOWED_IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".heic", ".heif", ".avif", ".tif", ".tiff"}


def qa_storage():
    """Private storage for QA files; never served by the public /media/ route."""
    return FileSystemStorage(location=settings.QA_MEDIA_ROOT)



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
        # Every authenticated Loopin account can upload QA diagnostics.
        return Response({"can_upload": True})


class QAReportUploadView(APIView):
    """Private upload endpoint available to any authenticated Loopin account."""

    permission_classes = [IsAuthenticated]
    parser_classes = [MultiPartParser, FormParser]

    def post(self, request):
        screenshots = request.FILES.getlist("screenshots")
        diagnostic_log = request.FILES.get("diagnostic_log")

        if len(screenshots) > MAX_SCREENSHOTS:
            return Response(
                {"detail": f"A maximum of {MAX_SCREENSHOTS} screenshots is allowed."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if not screenshots and diagnostic_log is None:
            return Response(
                {"detail": "Attach at least one screenshot or a diagnostic log."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        metadata_raw = request.data.get("metadata", "{}")
        try:
            metadata = json.loads(metadata_raw) if isinstance(metadata_raw, str) else metadata_raw
        except (TypeError, ValueError):
            return Response(
                {"detail": "metadata must be valid JSON."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if not isinstance(metadata, dict):
            return Response(
                {"detail": "metadata must be a JSON object."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if len(json.dumps(metadata)) > 20000:
            return Response(
                {"detail": "metadata is too large."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Reject oversized payloads before touching storage. The aggregate cap
        # bounds disk usage and request processing while still allowing batches.
        image_bytes = sum(image.size for image in screenshots)
        log_bytes = diagnostic_log.size if diagnostic_log is not None else 0
        if any(image.size > MAX_IMAGE_BYTES for image in screenshots):
            return Response(
                {"detail": "Each screenshot must be 25 MB or smaller."},
                status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            )
        if image_bytes + log_bytes > MAX_TOTAL_UPLOAD_BYTES:
            return Response(
                {"detail": "The total upload must be 100 MB or smaller."},
                status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            )

        for image in screenshots:
            extension = Path(image.name).suffix.lower()
            if extension not in ALLOWED_IMAGE_EXTENSIONS:
                return Response(
                    {"detail": f"Unsupported screenshot format: {extension or 'unknown'}."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            if image.size <= 0:
                return Response(
                    {"detail": "Empty image files are not accepted."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            if not _has_valid_image_signature(image, extension):
                return Response(
                    {"detail": f"The file {image.name} is not a valid supported image."},
                    status=status.HTTP_400_BAD_REQUEST,
                )

        if diagnostic_log is not None and (
            diagnostic_log.size <= 0 or diagnostic_log.size > MAX_LOG_BYTES
        ):
            return Response(
                {"detail": "The diagnostic log must be between 1 byte and 5 MB."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        supplied_session = str(request.data.get("session_id", "")).strip()
        session_id = re.sub(r"[^A-Za-z0-9_-]", "", supplied_session)[:64]
        if not session_id:
            session_id = uuid4().hex

        report_id = uuid4().hex
        created_at = timezone.now()
        date_path = created_at.strftime("%Y/%m/%d")
        prefix = f"qa_reports/{request.user.pk}/{date_path}/{report_id}"
        storage = qa_storage()
        stored_screenshots = []
        screenshot_records = []
        image_metadata = metadata.get("images", [])

        for index, image in enumerate(screenshots, start=1):
            original_name = _safe_filename(image.name, f"screenshot_{index}.png")
            storage_path = storage.save(
                f"{prefix}/screenshots/{index:02d}_{original_name}",
                image,
            )
            captured_at = None
            image_info = image_metadata[index - 1] if isinstance(image_metadata, list) and len(image_metadata) >= index else {}
            captured_timestamp = image_info.get("captured_at") if isinstance(image_info, dict) else None
            if captured_timestamp:
                try:
                    captured_at = datetime.fromtimestamp(
                        float(captured_timestamp) / 1000,
                        tz=datetime_timezone.utc,
                    )
                except (TypeError, ValueError, OverflowError):
                    captured_at = None
            record = {
                "original_name": original_name,
                "storage_path": storage_path,
                "size": image.size,
                "content_type": image.content_type or "application/octet-stream",
                "captured_at": captured_at.isoformat() if captured_at else None,
            }
            stored_screenshots.append(record)
            screenshot_records.append(record)

        stored_log = None
        if diagnostic_log is not None:
            stored_log = storage.save(
                f"{prefix}/diagnostics/diagnostic_log.jsonl",
                diagnostic_log,
            )

        manifest = {
            "report_id": report_id,
            "session_id": session_id,
            "created_at": created_at.isoformat(),
            "contributor": {
                "id": request.user.pk,
                "username": request.user.get_username(),
            },
            "metadata": metadata,
            "screenshots": stored_screenshots,
            "diagnostic_log": stored_log,
        }
        manifest_path = storage.save(
            f"{prefix}/manifest.json",
            ContentFile(json.dumps(manifest, indent=2).encode("utf-8")),
        )

        report = QAReport.objects.create(
            report_id=report_id,
            session_id=session_id,
            contributor=request.user,
            created_at=created_at,
            metadata=metadata,
            diagnostic_log_path=stored_log or "",
            manifest_path=manifest_path,
        )
        for record in screenshot_records:
            QAScreenshot.objects.create(
                report=report,
                original_name=record["original_name"],
                storage_path=record["storage_path"],
                content_type=record["content_type"],
                size_bytes=record["size"],
                captured_at=record["captured_at"],
            )

        return Response(
            {
                "report_id": report_id,
                "session_id": session_id,
                "screenshot_count": len(stored_screenshots),
                "diagnostic_log_uploaded": stored_log is not None,
                "manifest_path": manifest_path,
                "created_at": created_at.isoformat(),
            },
            status=status.HTTP_201_CREATED,
        )
