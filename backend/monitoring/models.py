from django.conf import settings
from django.db import models


class TelemetryBatch(models.Model):
    """One client aggregate per app session/time window, never one row per event."""
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True,
        on_delete=models.SET_NULL, related_name="monitoring_batches",
    )
    session_id = models.CharField(max_length=64, db_index=True)
    platform = models.CharField(max_length=16, db_index=True)
    app_version = models.CharField(max_length=32, db_index=True)
    period_start = models.DateTimeField()
    period_end = models.DateTimeField()
    metrics = models.JSONField(default=dict)
    screens = models.JSONField(default=list)
    playback = models.JSONField(default=dict)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["created_at", "platform"], name="mon_batch_date_platform"),
            models.Index(fields=["created_at", "app_version"], name="mon_batch_date_version"),
        ]
        constraints = [models.UniqueConstraint(fields=["session_id", "period_start", "period_end"], name="uniq_mon_session_period")]

    def __str__(self):
        return f"{self.platform} {self.app_version} {self.created_at:%Y-%m-%d %H:%M}"

class RequestAggregate(models.Model):
    """Short-window server request aggregates; individual requests remain in host logs."""
    bucket_started_at = models.DateTimeField(db_index=True)
    endpoint = models.CharField(max_length=180, db_index=True)
    method = models.CharField(max_length=10)
    platform = models.CharField(max_length=16, default="unknown", db_index=True)
    app_version = models.CharField(max_length=32, blank=True)
    status_code = models.PositiveSmallIntegerField()
    stream_mode = models.CharField(max_length=16, default="normal")
    cache_status = models.CharField(max_length=12, default="BYPASS")
    request_count = models.PositiveIntegerField(default=0)
    request_bytes = models.BigIntegerField(default=0)
    response_bytes = models.BigIntegerField(default=0)
    max_response_bytes = models.PositiveBigIntegerField(default=0)
    total_duration_ms = models.FloatField(default=0)
    latency_histogram = models.JSONField(default=list)
    db_query_count = models.BigIntegerField(default=0)
    db_time_ms = models.FloatField(default=0)
    slow_query_count = models.PositiveIntegerField(default=0)
    stream_count = models.PositiveIntegerField(default=0)
    stream_duration_ms = models.FloatField(default=0)
    stream_bytes = models.BigIntegerField(default=0)
    range_request_count = models.PositiveIntegerField(default=0)
    interrupted_stream_count = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        indexes = [
            models.Index(fields=["bucket_started_at", "endpoint"], name="mon_req_date_endpoint"),
            models.Index(fields=["bucket_started_at", "platform"], name="mon_req_date_platform"),
            models.Index(fields=["bucket_started_at", "status_code"], name="mon_req_date_status"),
        ]
