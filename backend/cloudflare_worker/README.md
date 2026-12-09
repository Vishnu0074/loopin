# Loopin Cloudflare Free Worker migration

This is a staged Python Worker implementation for migrating the Loopin backend
away from Django hosting while keeping the existing Neon PostgreSQL database.
It is **not yet a production replacement** for the Django API.

## Runtime architecture

The current Django backend uses Django ORM, DRF, SimpleJWT, Channels and
synchronous database transactions. Those are not a drop-in fit for Cloudflare
Free Python Workers. The target is an async-native Worker using Hyperdrive and
asyncpg, preserving the existing Neon schema and client-facing API contracts.

The Hyperdrive-to-Neon connection has already been configured and its database
health check has been verified by the project owner. Do not recreate the
Hyperdrive configuration or run schema migrations as part of this work.

## Deployment configuration

- Keep the existing Hyperdrive binding named `HYPERDRIVE` in the Worker
  environment. The Wrangler config's ID is a deployment-specific value and
  must be populated from the existing Hyperdrive configuration before a
  Wrangler deploy; never commit database credentials.
- Configure the Django signing secret as a Worker secret, not a plaintext
  variable:

  ```sh
  npx wrangler secret put SECRET_KEY --config wrangler.cloudflare.free.jsonc
  ```

- From `backend/`, deploy with:

  ```sh
  npx wrangler deploy --config wrangler.cloudflare.free.jsonc
  ```

## Implemented routes (initial slice)

- `GET /healthz`
- `GET /api/catalog/health` — Hyperdrive/Neon connectivity check
- `POST /api/auth/login/` and `POST /api/auth/token/`
- `GET /api/auth/me/`
- `POST /api/auth/token/refresh/`

The authentication implementation reads the existing `auth_user` and
`accounts_userprofile` tables, verifies Django `pbkdf2_sha256` password
hashes, and issues HS256 JWTs using `SECRET_KEY`. It does not migrate users
or create a parallel identity store.

**Important:** these auth routes are committed but have not yet passed
Cloudflare runtime, Free-plan CPU-budget, or end-to-end token compatibility
tests. In particular, PBKDF2 cost must be profiled in the Worker runtime before
using these routes for real logins.

## Remaining API parity gates

Do not switch Flutter, the IDE extension, or the web player until the following
are implemented and contract-tested:

- [ ] Registration, profile/preferences updates, data controls, admin user
      management and admin permissions.
- [ ] Catalog public config, app update, installation config, music search and
      stream URL resolution, download redirects/counters and admin controls.
- [ ] Listening events (including idempotent batches), likes, history, stats,
      audio settings, lyrics and admin views.
- [ ] Playlists: list/detail/create/update, song add/remove/reorder, public
      visibility and liked/recent sources.
- [ ] Recommendations: discover, ranked feed, next-song, mix and repeat.
- [ ] Listen-together realtime rooms, presence and player synchronization.
- [ ] Any web-player/admin routes still consumed by clients.
- [ ] Request/response contract tests against a disposable Neon branch.
- [ ] Worker runtime tests, CPU/request-budget checks and APK smoke tests.

## Free-plan constraints and data safety

- Keep handlers async and avoid CPU-heavy synchronous work.
- Profile PBKDF2, JSON processing, recommendation ranking and batch endpoints
  against the Free CPU budget before enabling them.
- Do not put media bytes or large audio proxy traffic through the Worker; return
  provider media URLs where the existing client contract permits.
- Do not create unbounded connection pools in each isolate. Hyperdrive is the
  connection-pooling layer.
- Do not run Django migrations at Worker startup or reset/seed production data.
- Use a disposable Neon branch for integration tests.
- Worker local storage is not durable. R2 is a separate follow-up only if
  persistent uploaded files are required.
