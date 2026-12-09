# Cloudflare Free Python Workers assessment for Loopin

**Status: blocked for a production cutover without a database/data-access redesign.**

This assessment evaluates the selected direction: keep Django/Python, deploy on Cloudflare Workers Free, and retain Neon PostgreSQL. It deliberately does not change production API URLs, Wrangler production configuration, database settings, or client defaults.

## Executive decision

Cloudflare Python Workers can run Django through the WSGI/ASGI adapters, and Hyperdrive is available on the Free plan for PostgreSQL connectivity. However, Cloudflare's current Django guidance explicitly says that Django's built-in PostgreSQL ORM path is not a supported production combination in Python Workers: synchronous ORM operations can raise SynchronousOnlyOperation under WSGI, while ASGI can fail when Django attempts to start a thread. Cloudflare explicitly says not to disable Django's async-safety checks as a workaround.

That is a direct blocker for deploying the current Loopin backend unchanged. Adding a Hyperdrive binding or changing the database URL does not resolve Django's execution-model incompatibility.

Official references:
- Django on Python Workers: https://developers.cloudflare.com/workers/languages/python/packages/django/
- Hyperdrive with Python Workers: https://developers.cloudflare.com/hyperdrive/examples/python-workers/
- Hyperdrive availability: https://developers.cloudflare.com/hyperdrive/
- Python Workers framework support: https://developers.cloudflare.com/changelog/post/2026-09-02-python-workers-web-framework-support/

## What is supported

- Python Workers can serve WSGI and ASGI applications through Cloudflare's workers.wsgi and workers.asgi adapters.
- Python Workers can connect to PostgreSQL through Hyperdrive using supported drivers such as asyncpg, pg8000, and psycopg.
- Hyperdrive is available on Free and Paid plans.
- Cloudflare documents async PostgreSQL access with asyncpg as the recommended Python driver.

These capabilities establish that Python + PostgreSQL connectivity is possible. They do not establish that the existing Django ORM + PostgreSQL application is compatible.

## Loopin-specific compatibility blockers found

The current backend uses features that depend on Django's synchronous ORM and normal server process behavior:

1. **Synchronous ORM and transactions**
   - transaction.atomic is used in playlist, catalog, account and listening operations.
   - select_for_update() is used in listen-together room handling.
   - These are correctness-sensitive operations; they cannot be replaced with no-op transaction behavior.

2. **Channels database access**
   - WebSocket consumers use database_sync_to_async to call Django ORM methods.
   - The current ASGI application is composed with Channels' ProtocolTypeRouter, AuthMiddlewareStack and URLRouter.
   - This requires explicit compatibility work and end-to-end WebSocket tests in the Worker runtime.

3. **Outbound HTTP**
   - Catalog, recommendation and lyrics services use the synchronous requests library.
   - These calls need an audited Worker-compatible async HTTP implementation, timeouts, retry policy and response-size limits. Blindly running blocking network calls in request handlers is not acceptable.

4. **Runtime/package assumptions**
   - The existing requirements include psycopg[binary], Daphne, Channels/Redis, WhiteNoise, Django storages and other packages intended for a conventional Python environment.
   - Each dependency must be checked against the Python Workers/Pyodide package compatibility matrix. A successful dependency install is not proof of runtime compatibility.

5. **Static and media files**
   - The current settings use local filesystem paths for static and media content.
   - Workers do not provide a conventional persistent writable application filesystem. Static assets and durable media need an object-storage/CDN design, such as R2, with explicit upload/download tests.

## Required engineering work before a safe migration

### Phase 0 — Compatibility proof (no production traffic)

- Create an isolated Worker and isolated Neon branch/database.
- Pin a supported Python Workers compatibility date and use the official WSGI/ASGI adapter.
- Prove a minimal Django request lifecycle without database access.
- Prove Hyperdrive connectivity with a standalone supported Python PostgreSQL driver.
- Test whether the exact Django version and required PostgreSQL driver can safely execute a minimal ORM read/write under the Worker adapter. Do not disable Django async-safety checks.
- Record package import failures, unsupported native extensions, startup time, memory and request CPU usage.

**Exit condition:** a repeatable test demonstrates Django ORM reads, writes, constraints, transactions and migrations against an isolated Neon database without bypassing Django safety checks. If this cannot be met, stop the Django-on-Workers approach.

### Phase 1 — Data access and API adaptation (only after Phase 0 passes)

If Django ORM remains incompatible, the project needs a deliberate data-access rewrite, not a configuration change:
- Move database operations used by request handlers to an async repository/data-access layer using asyncpg and Hyperdrive.
- Preserve PostgreSQL constraints, atomicity, locking semantics, pagination, ordering and filtering.
- Replace Django ORM-dependent authentication, permissions, serializers and admin assumptions where necessary.
- Maintain API request/response contracts for the Flutter app, web player and IDE extension.
- Keep schema changes as reviewed SQL/migrations and test against an isolated Neon branch.

This is a substantial backend refactor. It must not be represented as a drop-in Django deployment.

### Phase 2 — Realtime and external services

- Replace or adapt Channels consumers and channel-layer behavior for Cloudflare's runtime; use Durable Objects for connection coordination where appropriate.
- Verify JWT authentication, room membership, player synchronization, reconnects and concurrent clients.
- Convert synchronous requests integrations to async Fetch-compatible HTTP calls with bounded timeouts and response sizes.
- Preserve music provider fallback behavior and recommendation semantics.

### Phase 3 — Storage, static assets and production validation

- Move persistent media to R2 (or another explicitly selected object store).
- Publish static assets through a stable CDN path.
- Test upload, retrieval, deletion, cache invalidation and authorization.
- Run contract tests for every existing API area: auth, catalog, listening, recommendations, playlists, admin and realtime.
- Load-test within the Workers Free request/CPU limits and Neon Free limits.
- Only then propose a separate production-cutover PR.

## Safety constraints

- Do not point staging or compatibility tests at the production Neon database.
- Do not run migrations automatically at Worker startup.
- Do not change production Flutter, IDE, web-player or API URLs in this assessment PR.
- Do not remove or rewrite the existing Container configuration in this PR.
- Do not disable Django async-safety checks to force the ORM to run.
- Do not claim zero-cost operation until measured request volume, CPU time, Hyperdrive usage, Neon usage and R2 usage fit the applicable Free allowances.

## Recommendation

Proceed with a compatibility proof of concept, not a production migration. The selected Cloudflare Free + Neon direction remains worth testing, but the current Django + PostgreSQL ORM backend is not a drop-in fit for Python Workers according to Cloudflare's own Django documentation. A production PR should only follow after the proof-of-concept passes the exit conditions above.
