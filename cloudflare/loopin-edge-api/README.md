# Loopin Edge API

A separate Cloudflare Worker for gradually moving lightweight Loopin API
capabilities to the edge. The existing Flutter application, Django backend,
and Neon database schema remain unchanged.

## Current endpoints

- `GET /` and `GET /api/info`: service information.
- `GET /health`: public Worker liveness check.
- `GET /health/database`: read-only Neon connectivity check. Requires
  `Authorization: Bearer <HEALTH_CHECK_TOKEN>`.

The database check executes only `SELECT 1`. It does not read or modify
application tables.

## Prerequisites

- Node.js 20 or newer.
- A Cloudflare account with Workers enabled.
- A Cloudflare Hyperdrive configuration connected to the Loopin Neon
  production branch.
- The Hyperdrive configuration ID.

## Configure Hyperdrive

1. Open Cloudflare Dashboard → Storage & databases → Hyperdrive.
2. Open the configuration connected to the Loopin Neon database.
3. Copy its configuration ID.
4. Replace `REPLACE_WITH_LOOPIN_NEON_HYPERDRIVE_ID` in
   `wrangler.jsonc` with that ID.

Do not commit a Neon connection string, database password, or any other
credential to this repository.

## Configure the health-check token

Create a long, random token and add it as a Worker secret named
`HEALTH_CHECK_TOKEN`.

For local development, put it in `.dev.vars` (this file is gitignored):

```dotenv
HEALTH_CHECK_TOKEN=replace-with-a-long-random-value
```

For the deployed Worker, add it in Cloudflare Dashboard → Workers & Pages →
loopin → Settings → Variables and Secrets → Add → Secret.

Do not use the same value as a database password.

## Local development

```bash
npm install
npm run typecheck
npx wrangler dev
```

For local Hyperdrive development, configure the Hyperdrive local connection
settings using the Wrangler documentation. Do not put database credentials
in committed files.

## Deployment

The Cloudflare Git integration must use this directory as its root directory:

`cloudflare/loopin-edge-api`

Build command: leave empty.

Deploy command:

```bash
npx wrangler deploy
```

Before deploying, ensure the Hyperdrive ID has replaced the placeholder and
the `HEALTH_CHECK_TOKEN` secret is configured.

## Test

Public liveness:

```bash
curl https://loopin.vishnusajan71.workers.dev/health
```

Authenticated database connectivity:

```bash
curl https://loopin.vishnusajan71.workers.dev/health/database \
  -H "Authorization: Bearer $HEALTH_CHECK_TOKEN"
```

Expected database response includes `status: healthy`,
`database: connected`, and `connection: cloudflare-hyperdrive`.

## Safety notes

- No production Flutter API URL is changed by this Worker.
- No Django routes or application models are modified.
- No database migrations are run.
- The database health check performs only `SELECT 1`.
- The database check is protected by a Worker secret.
- Do not expose connection strings or credentials in logs or responses.
