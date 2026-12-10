# Container-free Cloudflare Worker (staging only)

This is the isolated TypeScript entrypoint for the container-free migration.
It remains separate from `cloudflare_worker/index.js`, which is still the
container-backed production entrypoint.

## Implemented in this slice

- TypeScript Worker entrypoint and separate staging Worker name.
- Request IDs, JSON responses, security headers and CORS preflight.
- Runtime liveness endpoint: `GET /_native/health` and `GET /healthz`.
- Hyperdrive PostgreSQL connection helper using the existing `HYPERDRIVE`
  binding and the `pg` driver.
- Read-only database readiness endpoint: `GET /api/catalog/health`.
- Initial Django-compatible auth endpoints:
  - `POST /api/auth/login/` and `POST /api/auth/token/`
  - `GET /api/auth/me/`
  - `POST /api/auth/token/refresh/`
- Django `pbkdf2_sha256` verification through WebCrypto.
- HS256 JWT signing and verification compatible with the current
  SimpleJWT token claim names and 30-day access/refresh lifetimes.
- Unit tests for password verification and JWT signing/verification.

All other Django API namespaces return an explicit `501 migration_incomplete`.
That is intentional; this Worker is not an API parity replacement.

## Bind the existing Hyperdrive configuration

The native Wrangler config contains a local-only placeholder for the
Hyperdrive configuration ID. The existing Hyperdrive configuration is already
used by the lightweight Worker at `cloudflare/loopin-edge-api`; reuse that
same configuration. Do not create another Hyperdrive configuration or change
its Neon target.

Before deploying, replace the placeholder in
`wrangler.cloudflare.native.jsonc` in your local working copy with the
existing Hyperdrive configuration ID. Do not commit that local replacement.
The ID is a binding identifier, not a database password, but keeping it out
of this new migration config avoids duplicating deployment-specific values.

Set the existing Django signing secret as a Worker secret (never as a
plaintext variable):

```sh
npx wrangler secret put SECRET_KEY --config wrangler.cloudflare.native.jsonc
```

Use the same Django `SECRET_KEY` value currently used by the backend. Do not
generate a new key: existing access/refresh tokens must remain verifiable.

## Install, test and run locally

From `backend/`:

```sh
npm install
npm run test:native-auth
npm run dev:native
```

For local Hyperdrive development, follow Wrangler's local Hyperdrive
connection configuration. Do not put database credentials in committed
files. The test suite does not require a production database.

## Deploy only to the isolated staging Worker

After locally setting the existing Hyperdrive ID and configuring
`SECRET_KEY`:

```sh
npx wrangler deploy --config wrangler.cloudflare.native.jsonc
```

This deploys the separate `loopin-api-native-staging` Worker, not the
production `loopin-api` Worker.

## Compatibility and safety gates

- The auth implementation uses existing `auth_user` and
  `accounts_userprofile` rows; it does not create users or alter schema.
- It supports Django's `pbkdf2_sha256` password hasher only. Other hashers
  fail closed and need an explicit compatibility implementation.
- Existing Django/SimpleJWT tokens must be tested against the Worker and
  Worker-issued tokens against Django before any client cutover.
- PBKDF2 execution time and Worker CPU consumption still need profiling in
  the actual Cloudflare runtime.
- Database integration tests against a disposable Neon branch are still
  required. Do not test write paths against production.
- Do not change Flutter, web-player or IDE base URLs.
- Do not change the production Wrangler config or remove Containers.
