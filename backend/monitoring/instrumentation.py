import json
import logging
import time

logger = logging.getLogger("loopin.external")


def monitored_get(provider, operation, url, **kwargs):
    """Call a provider without logging URLs, query strings, headers or credentials."""
    import requests

    started = time.perf_counter()
    try:
        response = requests.get(url, **kwargs)
        metric = {
            "endpoint": f"external:{provider}:{operation}",
            "timestamp_epoch": time.time(),
            "method": "GET",
            "platform": "server",
            "app_version": "",
            "status_code": response.status_code,
            "request_size": 0,
            "response_size": len(response.content),
            "duration_ms": round((time.perf_counter() - started) * 1000, 2),
            "db_query_count": 0, "db_time_ms": 0, "db_slow_query_count": 0,
            "streaming": False, "stream_mode": "external", "range_request": False,
        }
        from .buffer import enqueue_request_metric
        enqueue_request_metric(metric)
        logger.info(json.dumps({
            "event": "external_api",
            "provider": provider,
            "operation": operation,
            "status_code": response.status_code,
            "duration_ms": round((time.perf_counter() - started) * 1000, 2),
            "response_bytes": len(response.content),
            "failed": response.status_code >= 400,
        }, separators=(",", ":")))
        return response
    except requests.RequestException as exc:
        from .buffer import enqueue_request_metric
        enqueue_request_metric({
            "endpoint": f"external:{provider}:{operation}", "timestamp_epoch": time.time(), "method": "GET",
            "platform": "server", "app_version": "", "status_code": 598 if isinstance(exc, requests.Timeout) else 599,
            "request_size": 0, "response_size": 0,
            "duration_ms": round((time.perf_counter() - started) * 1000, 2),
            "db_query_count": 0, "db_time_ms": 0, "db_slow_query_count": 0,
            "streaming": False, "stream_mode": "external", "range_request": False,
        })
        logger.warning(json.dumps({
            "event": "external_api",
            "provider": provider,
            "operation": operation,
            "duration_ms": round((time.perf_counter() - started) * 1000, 2),
            "failed": True,
            "error_type": type(exc).__name__,
        }, separators=(",", ":")))
        raise
