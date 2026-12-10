# Container-free Cloudflare Worker (staging only)

This directory is the isolated TypeScript entrypoint for the container-free
migration. It is deliberately separate from `cloudflare_worker/index.js`,
which remains the current container-backed production entrypoint.

## Current scope

- TypeScript Worker entrypoint and explicit staging Worker name.
- Request IDs, JSON response helpers, security headers and CORS preflight.
- Runtime health endpoint at `GET /_native/health` (also `GET /healthz`).
- Explicit HTTP 501 responses for Django API namespaces that have not yet
  been migrated. This prevents a partial implementation from appearing
  production-compatible.

The health endpoint reports `database: not_connected`; it is a runtime
liveness check, not a database readiness check.

## Deploy locally

From `backend/`:

```sh
npx wrangler dev --config wrangler.cloudflare.native.jsonc
```

Deploy only to the separate staging Worker after reviewing the config:

```sh
npx wrangler deploy --config wrangler.cloudflare.native.jsonc
```

This config intentionally has no Hyperdrive binding yet. The existing
Hyperdrive configuration must be identified and bound in a later database
integration change. Do not create a new Hyperdrive configuration, put its ID
in source control, or point this staging Worker at production data without an
explicitly approved staging database plan.

## Safety gates

- Do not change Flutter, web-player or IDE base URLs.
- Do not change the production Wrangler config.
- Do not remove the existing Container/Durable Object class.
- Do not treat HTTP 501 as API parity.
- Add database/auth code only after the actual Django models, serializers,
  permissions and SQL schema have been inspected.
