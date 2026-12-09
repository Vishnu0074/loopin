import logging
import queue
import threading
from datetime import datetime, timezone as datetime_timezone
from collections import defaultdict
from django.db import close_old_connections
from django.utils import timezone

logger = logging.getLogger("loopin.usage")
_pending = queue.Queue(maxsize=10000)
_started = False
_start_lock = threading.Lock()
_BUCKETS = (50, 100, 250, 500, 1000, 1500, 3000, 5000, 10000)


def enqueue_request_metric(record):
    global _started
    try:
        _pending.put_nowait(record)
    except queue.Full:
        logger.warning('{"event":"monitoring_buffer_drop","reason":"queue_full"}')
        return
    if not _started:
        with _start_lock:
            if not _started:
                thread = threading.Thread(target=_worker, name="loopin-monitoring-writer", daemon=True)
                thread.start()
                _started = True


def _worker():
    while True:
        try:
            first = _pending.get(timeout=20)
        except queue.Empty:
            continue
        batch = [first]
        while len(batch) < 500:
            try:
                batch.append(_pending.get_nowait())
            except queue.Empty:
                break
        try:
            _persist(batch)
        except Exception:
            logger.exception("Monitoring aggregate batch could not be persisted.")
        finally:
            close_old_connections()


def _persist(records):
    from .models import RequestAggregate

    grouped = defaultdict(lambda: {
        "request_count": 0, "request_bytes": 0, "response_bytes": 0, "max_response_bytes": 0,
        "total_duration_ms": 0.0, "latency_histogram": [0] * 10,
        "db_query_count": 0, "db_time_ms": 0.0, "slow_query_count": 0,
        "stream_count": 0, "stream_duration_ms": 0.0, "stream_bytes": 0, "range_request_count": 0,
        "interrupted_stream_count": 0,
    })
    for item in records:
        bucket = datetime.fromtimestamp(float(item.get('timestamp_epoch', timezone.now().timestamp())), tz=datetime_timezone.utc).replace(second=0, microsecond=0)
        key = (
            bucket, str(item.get("endpoint", "unresolved"))[:180],
            str(item.get("method", "GET"))[:10],
            str(item.get("platform", "unknown"))[:16],
            str(item.get("app_version", ""))[:32],
            int(item.get("status_code", 0) or 0),
            str(item.get("stream_mode", "normal"))[:16],
            str(item.get("cache_status", "BYPASS"))[:12],
        )
        row = grouped[key]
        row["request_count"] += 1
        row["request_bytes"] += max(0, int(item.get("request_size", 0) or 0))
        response_size = max(0, int(item.get("response_size", 0) or 0))
        row["response_bytes"] += response_size
        row["max_response_bytes"] = max(row["max_response_bytes"], response_size)
        duration = max(0.0, float(item.get("duration_ms", 0) or 0))
        row["total_duration_ms"] += duration
        index = next((i for i, limit in enumerate(_BUCKETS) if duration <= limit), 9)
        row["latency_histogram"][index] += 1
        row["db_query_count"] += max(0, int(item.get("db_query_count", 0) or 0))
        row["db_time_ms"] += max(0.0, float(item.get("db_time_ms", 0) or 0))
        row["slow_query_count"] += max(0, int(item.get("db_slow_query_count", 0) or 0))
        if item.get("streaming"):
            row["stream_count"] += 1
            row["stream_duration_ms"] += duration
            row["stream_bytes"] += max(0, int(item.get("response_size", 0) or 0))
            row["interrupted_stream_count"] += 1 if item.get("stream_aborted_or_empty") else 0
        row["range_request_count"] += 1 if item.get("range_request") else 0

    rows = [
        RequestAggregate(
            bucket_started_at=key[0], endpoint=key[1], method=key[2],
            platform=key[3], app_version=key[4], status_code=key[5],
            stream_mode=key[6], cache_status=key[7], **values,
        )
        for key, values in grouped.items()
    ]
    if rows:
        RequestAggregate.objects.bulk_create(rows, batch_size=500)
