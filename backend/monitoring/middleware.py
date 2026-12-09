import json
import logging
import time
import uuid
from django.conf import settings
from django.db import connection

logger = logging.getLogger("loopin.usage")


def _safe_header(value, limit=120):
    return " ".join(str(value or "").split())[:limit]


def _request_user_id(request):
    user = getattr(request, "user", None)
    if user is not None and getattr(user, "is_authenticated", False):
        return getattr(user, "pk", None)
    return None


class UsageMonitoringMiddleware:
    """Low-overhead request diagnostics. Emits structured logs, never per-request DB writes."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if not request.path.startswith("/api/") or request.path.startswith("/api/monitoring/"):
            return self.get_response(request)

        started = time.perf_counter()
        request._monitoring_started_epoch = time.time()
        request_id = str(uuid.uuid4())
        request.monitoring_request_id = request_id
        query_count = 0
        query_time_ms = 0.0
        slow_queries = 0

        def query_wrapper(execute, sql, params, many, context):
            nonlocal query_count, query_time_ms, slow_queries
            query_started = time.perf_counter()
            try:
                return execute(sql, params, many, context)
            finally:
                elapsed = (time.perf_counter() - query_started) * 1000
                query_count += 1
                query_time_ms += elapsed
                if elapsed >= getattr(settings, 'MONITORING_SLOW_QUERY_MS', 100):
                    slow_queries += 1

        try:
            with connection.execute_wrapper(query_wrapper):
                response = self.get_response(request)
        except Exception as exc:
            self._emit(request, request_id, started, 500, 0, query_count, query_time_ms, slow_queries,
                       error=True, error_type=type(exc).__name__)
            raise

        response["X-Request-ID"] = request_id
        cache_status = str(response.get("X-Cache-Status", "BYPASS")).upper()
        request._monitoring_cache_status = cache_status if cache_status in {"HIT", "MISS", "BYPASS"} else "BYPASS"
        if response.streaming:
            original = response.streaming_content
            def measured_stream():
                size = 0
                completed = False
                try:
                    for chunk in original:
                        if isinstance(chunk, str):
                            chunk = chunk.encode(response.charset or "utf-8")
                        size += len(chunk)
                        yield chunk
                    completed = True
                finally:
                    self._emit(request, request_id, started, response.status_code, size,
                               query_count, query_time_ms, slow_queries,
                               streaming=True, aborted=not completed)
            response.streaming_content = measured_stream()
        else:
            body = response.content
            self._emit(request, request_id, started, response.status_code, len(body),
                       query_count, query_time_ms, slow_queries)
        return response

    @staticmethod
    def _emit(request, request_id, started, status, response_size, query_count,
              query_time_ms, slow_queries, streaming=False, aborted=False, error=False, error_type=None):
        route = getattr(getattr(request, "resolver_match", None), "route", None)
        endpoint = route or getattr(getattr(request, "resolver_match", None), "view_name", None) or "unresolved"
        elapsed = round((time.perf_counter() - started) * 1000, 2)
        content_length = request.META.get("CONTENT_LENGTH")
        try:
            request_size = min(int(content_length or 0), 10_000_000)
        except (TypeError, ValueError):
            request_size = 0
        user_agent = " ".join(_safe_header(request.META.get("HTTP_USER_AGENT"), 160).split()[:2])
        platform = _safe_header(request.headers.get("X-Loopin-Platform"), 16).lower()
        if not platform and "mozilla" in user_agent.lower():
            platform = "web"
        record = {
            "event": "api_request", "timestamp_epoch": getattr(request, "_monitoring_started_epoch", time.time()), "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "request_id": request_id, "endpoint": endpoint, "method": request.method,
            "status_code": status, "request_size": request_size, "response_size": response_size,
            "duration_ms": elapsed, "user_id": _request_user_id(request),
            "platform": platform or "unknown",
            "app_version": _safe_header(request.headers.get("X-Loopin-App-Version"), 32),
            "user_agent": user_agent, "cache_status": _safe_header(getattr(request, "_monitoring_cache_status", "BYPASS"), 12),
            "is_authenticated": _request_user_id(request) is not None,
            "db_query_count": query_count, "db_time_ms": round(query_time_ms, 2),
            "db_slow_query_count": slow_queries, "streaming": streaming,
            "stream_aborted_or_empty": aborted, "range_request": bool(request.META.get("HTTP_RANGE")),
            "stream_mode": "proxy" if streaming else ("direct_redirect" if request.GET.get("redirect") == "1" else "normal"),
            "performance_class": "critical" if elapsed > getattr(settings, "MONITORING_CRITICAL_REQUEST_MS", 1500) else ("slow" if elapsed >= getattr(settings, "MONITORING_SLOW_REQUEST_MS", 500) else "normal"),
            "middleware_error": error, "error_type": error_type,
        }
        logger.info(json.dumps(record, separators=(",", ":")))
        from .buffer import enqueue_request_metric
        enqueue_request_metric(record)
