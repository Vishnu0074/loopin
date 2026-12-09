# Loopin Cloudflare Free Worker foundation

This is the first deployable slice of the Cloudflare Free migration. It adds a
Python Worker with a Neon connectivity check through Hyperdrive. It does **not**
replace the existing Django API yet.

## Why this is a separate entrypoint

The current backend relies on Django ORM, Django REST Framework, SimpleJWT,
Django Channels, and synchronous database transactions. Those components are
not a drop-in fit for the Cloudflare Free Python Workers runtime. The migration
target is an async-native Python Worker using Hyperdrive + asyncpg while keeping
Neon PostgreSQL and preserving the existing SQL schema and client-facing API
contracts.

Do not switch Flutter, the IDE extension, or the web player to this Worker until
the feature parity checklist below is complete.

## Cloudflare setup (Free plan)

1. Create a Hyperdrive configuration in the Cloudflare dashboard or with Wrangler.
2. Point it at the existing Neon PostgreSQL connection string. Use Neon’s pooled
   connection endpoint where available.
3. Keep the Hyperdrive configuration ID out of source control. Replace the
   placeholder in `wrangler.cloudflare.free.jsonc` locally or in deployment
   configuration.
4. Ensure the Neon database allows connections from Cloudflare Hyperdrive.
5. From `backend/`, install a Wrangler version that supports Python Workers
   and deploy with:

   ```sh
   npx wrangler deploy --config wrangler.cloudflare.free.jsonc
   ```

6. Verify:
   - `GET /healthz` returns `{"status":"ok","service":"loopin-api-worker"}`
   - `GET /api/catalog/health` returns database status `ok`

The Worker uses no committed database credentials. The database check only
returns a generic 503 on failure and never returns connection details.

## Free-plan constraints

- Keep the Worker request path lightweight and avoid CPU-heavy synchronous work.
- Cloudflare Workers Free has a daily request quota and a short CPU budget; do
  not move recommendation ranking, media proxying, or large batch processing
  into a request handler without profiling.
- Hyperdrive is the supported connection-pooling layer between the Worker and
  Neon. Do not create an unbounded pool inside each isolate.
- This configuration does not require Cloudflare Containers, Workers Paid, or
  a second database.
- R2 is a separate follow-up for persistent user-uploaded files. Worker local
  storage must not be treated as durable.

## API parity gates before cutover

The current Django API remains the contract/reference implementation. Port
each route to async SQL and add request/response contract tests before changing
any client base URL.

- [ ] Authentication: registration, email/username login, access/refresh token
      behavior, profile, preferences, password verification compatible with
      existing Django password hashes, and admin permissions.
- [ ] Catalog: public service config, app update config, installation config,
      music search/stream integration, download redirects and counters.
- [ ] Listening: events (including idempotent batches), likes, history,
      statistics, audio settings, lyrics, admin views.
- [ ] Playlists: list/detail/create/update, song add/remove/reorder, public
      visibility, liked/recent sources.
- [ ] Recommendations: discover, ranked feed, next-song, mix and repeat routes.
- [ ] Realtime: listen-together WebSocket rooms, membership, presence and
      synchronized player state (Durable Objects are the likely coordination
      primitive).
- [ ] Admin and web-player routes that are still consumed by clients.
- [ ] Contract tests against a disposable Neon branch, never production.
- [ ] Load/CPU/request-budget checks on the Cloudflare Free plan.
- [ ] Flutter, IDE extension and web-player smoke tests against the Worker.

## Data safety

- Keep the existing Neon schema and data.
- Do not run Django migrations automatically at Worker startup.
- Do not reset, recreate, or seed production tables during this migration.
- Use a disposable Neon branch for schema and integration tests.
- Do not cut over clients until parity tests pass.

## Current scope

This PR provides the Python Worker entrypoint, a Hyperdrive-backed database
health check, and the Free-plan deployment configuration. It is a foundation
PR, not a production API replacement. The remaining route migration is
explicitly tracked above so the service is not accidentally treated as ready
for app traffic.
