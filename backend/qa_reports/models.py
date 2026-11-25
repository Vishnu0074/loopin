from django.conf import settings
from django.db import models


class QAReport(models.Model):
    report_id = models.CharField(max_length=32, unique=True, db_index=True)
    session_id = models.CharField(max_length=64, blank=True, db_index=True)
    contributor = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.SET_NULL,
        null=True, blank=True, related_name="qa_reports",
    )
    created_at = models.DateTimeField(db_index=True)
    metadata = models.JSONField(default=dict, blank=True)
    diagnostic_log_path = models.CharField(max_length=512, blank=True)
    manifest_path = models.CharField(max_length=512, blank=True)

    class Meta:
        ordering = ("-created_at",)
        verbose_name = "QA upload"
        verbose_name_plural = "QA uploads"

    def __str__(self):
        return f"{self.report_id} · {self.created_at:%Y-%m-%d %H:%M}"


class QAScreenshot(models.Model):
    report = models.ForeignKey(QAReport, on_delete=models.CASCADE, related_name="screenshots")
    original_name = models.CharField(max_length=255)
    storage_path = models.CharField(max_length=512)
    content_type = models.CharField(max_length=100, blank=True)
    size_bytes = models.PositiveBigIntegerField(default=0)
    captured_at = models.DateTimeField(null=True, blank=True)
    uploaded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ("-captured_at", "-uploaded_at")
        verbose_name = "QA screenshot"
        verbose_name_plural = "QA Screenshots"

    def __str__(self):
        return self.original_name
