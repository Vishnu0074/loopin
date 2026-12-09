# Loopin usage monitoring

## What is collected

- API middleware emits one JSON log record per /api/ request, with normalized route, method, status, request/response bytes, duration, request ID, platform/version headers, authenticated user ID when available, cache status, DB query count/time, slow query count, streaming bytes, range and interruption flags.
- Request metrics are not written to PostgreSQL on the request thread. Compact records enter a bounded process-local queue. A daemon worker bulk-writes grouped rows to RequestAggregate roughly every 20 seconds or 500 records.
- External JioSaavn calls made by catalog.music_api are timed and grouped by provider/operation. URLs, query strings, credentials and response bodies are never logged.
- Flutter AuthService records API counts, bytes, latency, errors, retry counts, duplicate calls and inferred feature attribution. It uploads batches every 15 minutes, after 50 API calls, and on lifecycle transitions. The pending queue is capped at four batches.
- Audio playback records measured playing duration (not estimated bytes), direct/proxy mode, provider family, buffering time, interruptions and playback errors.

## Endpoints

All dashboard APIs require an authenticated Django staff user:
- POST /api/monitoring/telemetry/batch/
- GET /api/monitoring/summary/
- GET /api/monitoring/endpoints/
- GET /api/monitoring/bandwidth/?group_by=day|endpoint|platform|streaming_mode|api_category
- GET /api/monitoring/errors/
- GET /api/monitoring/external-services/
- GET /api/monitoring/database/

Filters: start_date, end_date, platform, app_version, and (server endpoint queries) endpoint. Staff dashboard: /admin/monitoring/.

## Deployment

From the backend directory:

```bash
python manage.py migrate
python manage.py check
python manage.py test monitoring
```

Configure thresholds with MONITORING_SLOW_REQUEST_MS (500), MONITORING_CRITICAL_REQUEST_MS (1500), MONITORING_SLOW_QUERY_MS (100) and retention with MONITORING_TELEMETRY_RETENTION_DAYS (90).

Run cleanup periodically using the existing deployment scheduler or a manual maintenance run:

```bash
python manage.py prune_monitoring
```

No Redis, Celery, Kafka or separate analytics service is required.

## Measurement boundaries and limitations

- Django response bytes are application-level bytes observed by middleware. Streaming proxy bytes are bytes yielded by the Django iterator. Neither is a substitute for Render billed egress.
- Direct provider playback bytes are not counted as Django egress. The client reports playback sessions and measured playing duration only.
- CPU, memory, instance count, restarts, uptime, concurrency and billed network ingress/egress must be read from Render service metrics. The application does not estimate these.
- Database query count and execution time are measured for Django default connection. Neon pool utilization must come from Neon metrics.
- Server request aggregates are buffered per process and may lose the most recent unflushed batch on abrupt process termination; structured logs remain the request-level diagnostic fallback. The queue is bounded and drops new aggregate samples if saturated.
- Client feature attribution is inferred from API endpoint families, not a definitive foreground route observer. Client cache HIT/MISS is only counted when a response explicitly provides X-Cache-Status.
- P50/P95/P99 are bucketed estimates (50, 100, 250, 500, 1000, 1500, 3000, 5000, 10000 ms), not exact raw-request percentiles.
- This first version stores 90-day short-window aggregates. A 12-month daily rollup, provider metrics beyond JioSaavn backend integration, automatic Render API ingestion, and richer charting remain follow-up work.