from datetime import datetime, timedelta

from django.contrib.admin.views.decorators import staff_member_required
from django.db.models import Max, Sum
from django.db.models.functions import TruncDate
from django.shortcuts import render
from django.utils import timezone

from .models import RequestAggregate, TelemetryBatch
from .views import _aggregate_batches, _server_metrics


@staff_member_required
def monitoring_dashboard(request):
    end = timezone.now()
    period = request.GET.get("period", "7d")

    if period == "24h":
        start = end - timedelta(hours=24)
    elif period == "30d":
        start = end - timedelta(days=30)
    elif period == "month":
        start = end.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    elif period == "custom":
        try:
            start = datetime.fromisoformat(request.GET.get("start_date", "").replace("Z", "+00:00"))
            finish = datetime.fromisoformat(request.GET.get("end_date", "").replace("Z", "+00:00"))
            if timezone.is_naive(start):
                start = timezone.make_aware(start, timezone.get_current_timezone())
            if timezone.is_naive(finish):
                finish = timezone.make_aware(finish, timezone.get_current_timezone())
            if finish < start or finish - start > timedelta(days=366):
                raise ValueError("Invalid custom date range")
            end = finish
        except (TypeError, ValueError):
            start = end - timedelta(days=7)
            period = "7d"
    else:
        start = end - timedelta(days=7)
        period = "7d"

    platform = request.GET.get("platform", "")
    allowed_platforms = {"android", "ios", "web", "windows", "macos", "linux"}
    client_rows = TelemetryBatch.objects.filter(created_at__gte=start, created_at__lte=end)
    server_rows = RequestAggregate.objects.filter(bucket_started_at__gte=start, bucket_started_at__lte=end)
    if platform in allowed_platforms:
        client_rows = client_rows.filter(platform=platform)
        server_rows = server_rows.filter(platform=platform)

    server = _server_metrics(server_rows)
    top_endpoints = list(server_rows.values("endpoint").annotate(
        requests=Sum("request_count"),
        request_bytes=Sum("request_bytes"),
        response_bytes=Sum("response_bytes"),
        max_response_bytes=Max("max_response_bytes"),
        stream_bytes=Sum("stream_bytes"),
    ).order_by("-response_bytes")[:10])
    largest_responses = list(server_rows.values("endpoint").annotate(
        max_response_bytes=Max("max_response_bytes"),
    ).order_by("-max_response_bytes")[:10])

    daily = list(server_rows.annotate(day=TruncDate("bucket_started_at")).values("day").annotate(
        requests=Sum("request_count"),
        response_bytes=Sum("response_bytes"),
    ).order_by("day"))
    platform_rows = list(server_rows.values("platform").annotate(
        requests=Sum("request_count"),
        response_bytes=Sum("response_bytes"),
    ).order_by("-response_bytes"))

    max_daily = max((row["response_bytes"] for row in daily), default=0)
    max_platform = max((row["response_bytes"] for row in platform_rows), default=0)
    for row in daily:
        row["bar_width"] = round(row["response_bytes"] / max_daily * 100) if max_daily else 0
    for row in platform_rows:
        row["bar_width"] = round(row["response_bytes"] / max_platform * 100) if max_platform else 0

    client = _aggregate_batches(client_rows)
    return render(request, "monitoring/dashboard.html", {
        "metrics": client["metrics"],
        "screens": sorted(client["screens"].values(), key=lambda row: row["response_bytes"], reverse=True),
        "server": server,
        "top_endpoints": top_endpoints,
        "largest_responses": largest_responses,
        "daily": daily,
        "platform_rows": platform_rows,
        "playback": client["playback"],
        "platform": platform,
        "period": period,
        "period_start": start,
        "period_end": end,
    })
