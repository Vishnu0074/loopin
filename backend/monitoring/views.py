from datetime import datetime, timedelta
from django.db.models import Count
from django.utils import timezone
from rest_framework import serializers
from rest_framework.permissions import IsAdminUser, IsAuthenticated
from rest_framework.throttling import UserRateThrottle
from rest_framework.response import Response
from rest_framework.views import APIView
from .models import RequestAggregate, TelemetryBatch

MAX_BATCH_BYTES = 64 * 1024
ALLOWED_PLATFORMS = {"android", "ios", "web", "windows", "macos", "linux", "unknown"}
ALLOWED_SCREENS = {"splash", "home", "search", "music_player", "recommendations", "playlists", "library", "profile", "listening_statistics", "settings", "discover", "listen_together", "unknown"}
ALLOWED_METRICS = {
    "api_requests", "failed_requests", "total_request_bytes", "total_response_bytes",
    "duplicate_requests", "average_latency_ms", "retry_count", "cache_hits", "cache_misses",
}


class TelemetryBatchSerializer(serializers.Serializer):
    app_version = serializers.CharField(max_length=32)
    platform = serializers.ChoiceField(choices=sorted(ALLOWED_PLATFORMS))
    session_id = serializers.RegexField(r"^[A-Za-z0-9_-]{8,64}$")
    period_start = serializers.DateTimeField()
    period_end = serializers.DateTimeField()
    metrics = serializers.DictField()
    screens = serializers.ListField(child=serializers.DictField(), max_length=20, required=False, default=list)
    playback = serializers.DictField(required=False, default=dict)

    def validate_metrics(self, value):
        if len(value) > len(ALLOWED_METRICS):
            raise serializers.ValidationError("Too many metric fields.")
        cleaned = {}
        for key, raw in value.items():
            if key not in ALLOWED_METRICS:
                raise serializers.ValidationError(f"Unsupported metric: {key}.")
            if isinstance(raw, bool) or not isinstance(raw, (int, float)):
                raise serializers.ValidationError(f"Metric {key} must be numeric.")
            if raw < 0 or raw > 10_000_000_000:
                raise serializers.ValidationError(f"Metric {key} is outside the accepted range.")
            cleaned[key] = raw
        return cleaned

    def validate_screens(self, value):
        allowed = {"screen", "requests", "response_bytes", "failures", "duplicates", "average_loading_ms"}
        cleaned = []
        for item in value:
            if set(item) - allowed or not isinstance(item.get("screen"), str) or item.get("screen") not in ALLOWED_SCREENS:
                raise serializers.ValidationError("Screen metrics contain unsupported fields.")
            row = {"screen": item["screen"][:40]}
            for key in allowed - {"screen"}:
                number = item.get(key, 0)
                if isinstance(number, bool) or not isinstance(number, (int, float)) or number < 0 or number > 10_000_000_000:
                    raise serializers.ValidationError(f"Invalid screen metric: {key}.")
                row[key] = number
            cleaned.append(row)
        return cleaned

    def validate_playback(self, value):
        allowed = {"direct_sessions", "proxy_sessions", "direct_playback_seconds", "proxy_playback_seconds", "total_playback_seconds", "interrupted_streams", "buffering_seconds", "playback_errors", "provider_distribution"}
        if set(value) - allowed:
            raise serializers.ValidationError("Unsupported playback fields.")
        providers = value.get("provider_distribution", {})
        provider_names = {"monochrome", "youtube", "jiosaavn", "unknown"}
        if not isinstance(providers, dict) or set(providers) - provider_names:
            raise serializers.ValidationError("Invalid provider distribution.")
        if any(isinstance(v, bool) or not isinstance(v, (int, float)) or v < 0 or v > 1_000_000 for v in providers.values()):
            raise serializers.ValidationError("Invalid provider session count.")
        cleaned = {}
        for key, number in value.items():
            if key == "provider_distribution":
                cleaned[key] = providers
                continue
            if isinstance(number, bool) or not isinstance(number, (int, float)) or number < 0 or number > 10_000_000_000:
                raise serializers.ValidationError(f"Invalid playback metric: {key}.")
            cleaned[key] = number
        return cleaned

    def validate(self, attrs):
        if attrs["period_end"] < attrs["period_start"]:
            raise serializers.ValidationError("period_end must be after period_start.")
        if attrs["period_end"] - attrs["period_start"] > timedelta(hours=1):
            raise serializers.ValidationError("Telemetry windows cannot exceed one hour.")
        if len(str(attrs.get("screens", []))) > 20_000 or len(str(attrs.get("playback", {}))) > 8_000:
            raise serializers.ValidationError("Telemetry dimensions are too large.")
        return attrs


class TelemetryBatchView(APIView):
    permission_classes = [IsAuthenticated]
    throttle_classes = [UserRateThrottle]
    def post(self, request):
        try:
            raw_size = int(request.META.get("CONTENT_LENGTH") or 0)
        except (TypeError, ValueError):
            raw_size = 0
        if raw_size <= 0:
            raw_size = len(request.body)
        if raw_size > MAX_BATCH_BYTES:
            return Response({"detail": "Telemetry batch is too large."}, status=413)
        serializer = TelemetryBatchSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        session_id = data.pop("session_id")
        period_start = data.pop("period_start")
        period_end = data.pop("period_end")
        row, created = TelemetryBatch.objects.get_or_create(
            session_id=session_id,
            period_start=period_start,
            period_end=period_end,
            defaults={"user": None, **data},
        )
        return Response({"ok": True, "batch_id": row.pk, "duplicate": not created}, status=202)


def _date_range(request):
    end = timezone.now()
    start_raw = request.query_params.get("start_date")
    end_raw = request.query_params.get("end_date")
    try:
        start = datetime.fromisoformat(start_raw.replace("Z", "+00:00")) if start_raw else end - timedelta(days=7)
        finish = datetime.fromisoformat(end_raw.replace("Z", "+00:00")) if end_raw else end
        if timezone.is_naive(start): start = timezone.make_aware(start, timezone.get_current_timezone())
        if timezone.is_naive(finish): finish = timezone.make_aware(finish, timezone.get_current_timezone())
    except (TypeError, ValueError):
        return None, None
    if finish < start or finish - start > timedelta(days=366):
        return None, None
    return start, finish


def _filtered_batches(request):
    start, end = _date_range(request)
    if start is None:
        return None
    qs = TelemetryBatch.objects.filter(created_at__gte=start, created_at__lte=end)
    platform = request.query_params.get("platform")
    version = request.query_params.get("app_version")
    if platform in ALLOWED_PLATFORMS: qs = qs.filter(platform=platform)
    if version and len(version) <= 32: qs = qs.filter(app_version=version)
    return qs


def _aggregate_batches(qs):
    totals = {key: 0 for key in ALLOWED_METRICS}
    screens = {}
    playback = {"direct_sessions": 0, "proxy_sessions": 0, "direct_playback_seconds": 0, "proxy_playback_seconds": 0, "total_playback_seconds": 0, "interrupted_streams": 0, "buffering_seconds": 0, "playback_errors": 0, "provider_distribution": {}}
    weighted_latency = 0.0
    total_requests = 0
    for batch in qs.iterator(chunk_size=200):
        request_count = batch.metrics.get("api_requests", 0)
        average_latency = batch.metrics.get("average_latency_ms", 0)
        if isinstance(request_count, (int, float)) and isinstance(average_latency, (int, float)):
            total_requests += request_count
            weighted_latency += request_count * average_latency
        for key, value in batch.metrics.items():
            if key in totals and key != "average_latency_ms" and isinstance(value, (int, float)):
                totals[key] += value
        for item in batch.screens:
            if not isinstance(item, dict): continue
            name = str(item.get("screen", "unknown"))[:40]
            target = screens.setdefault(name, {"requests": 0, "response_bytes": 0, "failures": 0, "duplicates": 0, "loading_ms_total": 0})
            for field in ("requests", "response_bytes", "failures", "duplicates"):
                target[field] += min(max(int(item.get(field, 0) or 0), 0), 10_000_000_000)
            target["loading_ms_total"] += min(max(int(item.get("average_loading_ms", 0) or 0), 0), 10_000_000_000) * max(1, int(item.get("requests", 0) or 0))
        for key in playback:
            value = batch.playback.get(key, 0)
            if key == "provider_distribution" and isinstance(value, dict):
                for provider, sessions in value.items():
                    if provider in {"monochrome", "youtube", "jiosaavn", "unknown"} and isinstance(sessions, (int, float)):
                        playback[key][provider] = playback[key].get(provider, 0) + max(0, sessions)
            elif isinstance(value, (int, float)) and not isinstance(value, bool):
                playback[key] += max(0, value)
    for item in screens.values():
        item["average_loading_ms"] = round(item.pop("loading_ms_total") / item["requests"], 2) if item["requests"] else 0
    count = qs.count()
    totals["batch_count"] = count
    totals["average_latency_ms"] = round(weighted_latency / total_requests, 2) if total_requests else 0
    return {"metrics": totals, "screens": screens, "playback": playback, "source": "flutter_aggregates"}


def _filtered_server_rows(request):
    start, end = _date_range(request)
    if start is None:
        return None
    qs = RequestAggregate.objects.filter(bucket_started_at__gte=start, bucket_started_at__lte=end)
    platform = request.query_params.get("platform")
    version = request.query_params.get("app_version")
    endpoint = request.query_params.get("endpoint")
    if platform in ALLOWED_PLATFORMS: qs = qs.filter(platform=platform)
    if version and len(version) <= 32: qs = qs.filter(app_version=version)
    if endpoint and len(endpoint) <= 180: qs = qs.filter(endpoint=endpoint)
    return qs


def _percentile(histograms, percentile):
    limits = [50, 100, 250, 500, 1000, 1500, 3000, 5000, 10000, None]
    counts = [0] * 10
    for histogram in histograms:
        for index, value in enumerate((histogram or [])[:10]):
            if isinstance(value, int) and value > 0:
                counts[index] += value
    total = sum(counts)
    if not total:
        return 0
    target = max(1, int((total * percentile) + 0.9999))
    cumulative = 0
    for index, count in enumerate(counts):
        cumulative += count
        if cumulative >= target:
            return limits[index] if limits[index] is not None else ">10000"
    return 0


def _server_metrics(qs):
    rows = list(qs.values(
        "endpoint", "method", "platform", "app_version", "status_code",
        "stream_mode", "cache_status", "request_count", "request_bytes", "response_bytes", "max_response_bytes",
        "total_duration_ms", "latency_histogram", "db_query_count", "db_time_ms",
        "slow_query_count", "stream_count", "stream_duration_ms", "stream_bytes", "range_request_count",
        "interrupted_stream_count",
    ))
    total_requests = sum(row["request_count"] for row in rows)
    total_duration = sum(row["total_duration_ms"] for row in rows)
    cache_distribution = {"HIT": 0, "MISS": 0, "BYPASS": 0}
    for row in rows:
        cache_key = row["cache_status"] if row["cache_status"] in cache_distribution else "BYPASS"
        cache_distribution[cache_key] += row["request_count"]
    return {
        "request_count": total_requests,
        "request_bytes": sum(row["request_bytes"] for row in rows),
        "response_bytes": sum(row["response_bytes"] for row in rows),
        "max_response_bytes": max((row["max_response_bytes"] for row in rows), default=0),
        "cache_status_distribution": cache_distribution,
        "average_latency_ms": round(total_duration / total_requests, 2) if total_requests else 0,
        "p50_latency_ms": _percentile([row["latency_histogram"] for row in rows], .50),
        "p95_latency_ms": _percentile([row["latency_histogram"] for row in rows], .95),
        "p99_latency_ms": _percentile([row["latency_histogram"] for row in rows], .99),
        "failed_requests": sum(row["request_count"] for row in rows if row["status_code"] >= 400),
        "db_query_count": sum(row["db_query_count"] for row in rows),
        "db_time_ms": round(sum(row["db_time_ms"] for row in rows), 2),
        "slow_query_count": sum(row["slow_query_count"] for row in rows),
        "stream_count": sum(row["stream_count"] for row in rows),
        "stream_duration_ms": round(sum(row["stream_duration_ms"] for row in rows), 2),
        "average_stream_duration_ms": round(sum(row["stream_duration_ms"] for row in rows) / sum(row["stream_count"] for row in rows), 2) if sum(row["stream_count"] for row in rows) else 0,
        "stream_bytes": sum(row["stream_bytes"] for row in rows),
        "range_request_count": sum(row["range_request_count"] for row in rows),
        "interrupted_stream_count": sum(row["interrupted_stream_count"] for row in rows),
        "source": "django_server_aggregates",
    }


class AdminMonitoringView(APIView):
    permission_classes = [IsAdminUser]
    section = "summary"

    def get(self, request):
        client_qs = _filtered_batches(request)
        server_qs = _filtered_server_rows(request)
        if client_qs is None or server_qs is None:
            return Response({"detail": "Invalid date range."}, status=400)
        if self.section == "summary":
            return Response({
                "server": _server_metrics(server_qs),
                "client": _aggregate_batches(client_qs),
                "infrastructure": {
                    "provider": "render",
                    "note": "Read CPU, memory, instance count, restarts, uptime and billed network egress from Render service metrics.",
                },
            })
        if self.section == "endpoints":
            groups = {}
            for row in server_qs:
                item = groups.setdefault(row.endpoint, {
                    "endpoint": row.endpoint, "requests": 0, "request_bytes": 0,
                    "response_bytes": 0, "max_response_bytes": 0, "duration_total_ms": 0.0, "errors": 0,
                    "histograms": [],
                })
                item["requests"] += row.request_count
                item["request_bytes"] += row.request_bytes
                item["response_bytes"] += row.response_bytes
                item["max_response_bytes"] = max(item["max_response_bytes"], row.max_response_bytes)
                item["duration_total_ms"] += row.total_duration_ms
                item["errors"] += row.request_count if row.status_code >= 400 else 0
                item["histograms"].append(row.latency_histogram)
            result = []
            for item in groups.values():
                count = item.pop("requests")
                hist = item.pop("histograms")
                total = item.pop("duration_total_ms")
                item["requests"] = count
                item["average_latency_ms"] = round(total / count, 2) if count else 0
                item["p50_ms"] = _percentile(hist, .50)
                item["p95_ms"] = _percentile(hist, .95)
                item["p99_ms"] = _percentile(hist, .99)
                result.append(item)
            return Response({"results": sorted(result, key=lambda x: x["response_bytes"], reverse=True)[:100]})
        if self.section == "bandwidth":
            group_by = request.query_params.get("group_by", "day")
            if group_by not in {"day", "endpoint", "platform", "streaming_mode", "api_category", "cache_status", "method", "status_code"}:
                return Response({"detail": "Unsupported group_by."}, status=400)
            groups = {}
            for row in server_qs:
                if group_by == "day":
                    key = str(row.bucket_started_at.date())
                elif group_by == "endpoint":
                    key = row.endpoint
                elif group_by == "platform":
                    key = row.platform
                elif group_by == "streaming_mode":
                    key = row.stream_mode
                elif group_by == "cache_status":
                    key = row.cache_status
                elif group_by == "method":
                    key = row.method
                elif group_by == "status_code":
                    key = str(row.status_code)
                else:
                    segments = row.endpoint.split("/")
                    key = segments[1] if len(segments) > 1 else "other"
                item = groups.setdefault(key, {"group": key, "requests": 0, "request_bytes": 0, "response_bytes": 0, "stream_bytes": 0})
                item["requests"] += row.request_count
                item["request_bytes"] += row.request_bytes
                item["response_bytes"] += row.response_bytes
                item["stream_bytes"] += row.stream_bytes
            return Response({"group_by": group_by, "results": list(groups.values())})
        if self.section == "errors":
            groups = {}
            for row in server_qs.filter(status_code__gte=400):
                key = (row.endpoint, row.status_code)
                groups[key] = groups.get(key, 0) + row.request_count
            return Response({"results": [
                {"endpoint": endpoint, "status_code": status, "count": count}
                for (endpoint, status), count in sorted(groups.items(), key=lambda item: item[1], reverse=True)[:100]
            ]})
        if self.section == "external-services":
            rows = server_qs.filter(endpoint__startswith="external:").values(
                "endpoint", "request_count", "response_bytes", "total_duration_ms", "status_code"
            )
            groups = {}
            for row in rows:
                item = groups.setdefault(row["endpoint"], {"provider_operation": row["endpoint"], "requests": 0, "response_bytes": 0, "duration_total_ms": 0, "failures": 0})
                item["requests"] += row["request_count"]
                item["response_bytes"] += row["response_bytes"]
                item["duration_total_ms"] += row["total_duration_ms"]
                if row["status_code"] >= 400: item["failures"] += row["request_count"]
            for item in groups.values():
                item["average_latency_ms"] = round(item["duration_total_ms"] / item["requests"], 2) if item["requests"] else 0
                del item["duration_total_ms"]
            return Response({"results": list(groups.values())})
        if self.section == "database":
            data = _server_metrics(server_qs)
            return Response({key: data[key] for key in ("db_query_count", "db_time_ms", "slow_query_count") } | {
                "connection_pool_utilization": None,
                "note": "Django exposes per-request query counts and execution time here; Neon connection pool utilization must be read from Neon metrics.",
            })
        return Response({"detail": "Unknown monitoring section."}, status=404)


class MonitoringSummaryView(AdminMonitoringView): section = "summary"
class MonitoringEndpointsView(AdminMonitoringView): section = "endpoints"
class MonitoringBandwidthView(AdminMonitoringView): section = "bandwidth"
class MonitoringErrorsView(AdminMonitoringView): section = "errors"
class MonitoringExternalServicesView(AdminMonitoringView): section = "external-services"
class MonitoringDatabaseView(AdminMonitoringView): section = "database"
