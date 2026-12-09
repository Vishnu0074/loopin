from datetime import timedelta
from django.conf import settings
from django.core.management.base import BaseCommand
from django.utils import timezone
from monitoring.models import RequestAggregate, TelemetryBatch


class Command(BaseCommand):
    help = "Delete old aggregated Loopin telemetry batches."

    def handle(self, *args, **options):
        retention_days = max(7, int(getattr(settings, "MONITORING_TELEMETRY_RETENTION_DAYS", 90)))
        cutoff = timezone.now() - timedelta(days=retention_days)
        deleted_batches, _ = TelemetryBatch.objects.filter(created_at__lt=cutoff).delete()
        deleted_requests, _ = RequestAggregate.objects.filter(bucket_started_at__lt=cutoff).delete()
        deleted = deleted_batches + deleted_requests
        self.stdout.write(self.style.SUCCESS(f"Deleted {deleted} expired monitoring rows (>{retention_days} days)."))
