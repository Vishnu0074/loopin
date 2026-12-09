# Loopin Cloudflare production deployment

## Production endpoints

- API: `https://loopin-api.vishnusajan71.workers.dev/api`
- WebSocket: `wss://loopin-api.vishnusajan71.workers.dev/ws/player/`
- Worker health: `https://loopin-api.vishnusajan71.workers.dev/_cloudflare/health`

The Flutter app and IDE defaults now point to these endpoints. Do not distribute a production APK until the Worker has been deployed and the checks below pass.

## Architecture

- Cloudflare Worker `loopin-api` routes HTTP and WebSocket traffic to a Django 5.2 + Daphne ASGI Container.
- Neon PostgreSQL remains the only application database. Use the existing production Neon branch only after verifying the schema and taking a restore point.
- The Worker uses one Container instance initially. This is a constrained launch configuration, not a horizontal-scaling target.
- `MEDIA_ROOT=/tmp/loopin-media` is temporary. Implement and verify Cloudflare R2-backed media storage before relying on user-uploaded or generated durable media.
- If realtime must work across more than one Container, configure a shared Redis-compatible Channels layer or redesign realtime around Durable Objects before increasing `max_instances`.

## Cloudflare Workers Builds

Connect a separate Worker named `loopin-api` to `Vishnu0074/loopin`:

- Root directory: `backend`
- Build command: `npm install`
- Deploy command: `npm run deploy:production`
- Production branch: `cloudflare/production-cutover` for the initial rollout; change to `master` after merging.

Do not connect the existing lightweight `loopin` Worker to this Django Container configuration.

## Secrets

From `backend/`, configure secrets on the `loopin-api` Worker:

```bash
npx wrangler secret put DATABASE_URL --config wrangler.cloudflare.jsonc
npx wrangler secret put DJANGO_SECRET_KEY --config wrangler.cloudflare.jsonc
```

`DATABASE_URL` must be the pooled Neon PostgreSQL connection string. Never commit it or paste it into source control. Set non-secret Worker variables:

- `ALLOWED_HOSTS=loopin-api.vishnusajan71.workers.dev`
- `CSRF_TRUSTED_ORIGINS=https://loopin-api.vishnusajan71.workers.dev`
- `REDIS_URL` if a shared Channels layer is provisioned.
- `LOOPIN_WEB_PLAYER_URL` only when the separate Flutter Web frontend has a stable deployed origin.

## Database cutover safety

1. Take a Neon restore point/branch before the first production deployment.
2. Run `python manage.py showmigrations` and `python manage.py migrate --plan` against the production Neon URL from a secure local environment.
3. Review the plan. Do not run migrations automatically during image build or Worker startup.
4. Apply only approved pending migrations using the production Neon connection string.
5. Verify user counts and critical records before opening public traffic.

## Deploy and verify

```bash
cd backend
npm ci
npm run deploy:production
npx wrangler containers list --config wrangler.cloudflare.jsonc
```

Verify in this order:

1. Worker liveness returns 200.
2. Django health endpoint `/api/catalog/health/` returns 200 (not merely the edge liveness response).
3. Login, JWT refresh, profile, preferences, likes, playlists and listening history work.
4. Catalog, recommendation, lyrics and audio stream proxy work.
5. WebSocket player sync works across reconnects and multiple devices.
6. Admin/static assets and download endpoints work.
7. R2-backed media is verified before enabling durable media flows.
8. Review Cloudflare Container CPU, memory, disk and egress usage after real traffic.

## Rollback

Rollback by redeploying the last known-good Cloudflare Worker/container image and keeping the Neon schema backward-compatible. Do not assume the suspended Render service is a rollback option. Preserve Neon restore points and database backups.
