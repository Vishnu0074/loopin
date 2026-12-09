# Loopin Cloudflare Django staging

This deployment is deliberately separate from the Cloudflare production service.
It is a staging target for a dedicated Flutter APK and must not replace the
Render API until parity, data safety, and load tests pass.

## Architecture

- Cloudflare Worker: `loopin-django-staging`
- Cloudflare Container: existing Django 5.2 application with Daphne and the
  existing Channels ASGI application.
- Database: a **Neon staging branch**, reached directly by the container using
  its pooled PostgreSQL connection string.
- Existing Cloudflare production Django + Neon remain separate.

The existing lightweight Worker at `cloudflare/loopin-edge-api` is separate.
Hyperdrive bindings are available to Workers, not automatically to the Linux
Container process. Therefore this Django Container uses a Neon pooled
`DATABASE_URL` Worker secret forwarded to the container. Do not assume the
existing `HYPERDRIVE` binding is available inside Django.

## Staging limitations

1. Do not configure the production Neon connection string for this staging
   Worker. Create a Neon staging branch first and use its pooled connection
   string.
2. The Container currently uses one named instance. This is intentional for
   initial API and WebSocket compatibility testing, not a production scaling
   design.
3. `MEDIA_ROOT` is `/tmp/loopin-media`, which is ephemeral. Uploaded media
   will not survive container replacement or restart. Do not use staging for
   durable media acceptance until R2 storage is implemented and verified.
4. The current Django settings use an in-memory Channels layer when
   `REDIS_URL` is absent. This is suitable only for initial single-instance
   validation; multi-instance realtime requires a shared channel layer or a
   redesigned Durable Objects realtime service.
5. No migrations are run by the image build or Worker startup. Inspect and
   apply migrations explicitly to the staging branch only.
6. Do not change the production Neon branch,
   production DNS, or the default Flutter API URL as part of this staging
   setup.

## Local prerequisites

- Docker Desktop or another Docker-compatible engine.
- Node.js 20+.
- Python 3.12+ for local Django checks.
- Wrangler authenticated to the Cloudflare account.
- A Neon staging branch with a pooled connection string.

From the repository root:

```bash
cd backend
npm install
docker info
```

Build the Django image locally:

```bash
docker build -t loopin-django-staging .
```

The Docker build runs `collectstatic` only. It does not connect to Neon or run
`migrate`.

## Configure Cloudflare secrets

From `backend/`, set these Worker secrets. Use the Neon **staging branch**
pooled connection string, not the production connection string.

```bash
npx wrangler secret put DATABASE_URL --config wrangler.cloudflare.staging.jsonc
npx wrangler secret put DJANGO_SECRET_KEY --config wrangler.cloudflare.staging.jsonc
```

Optional values can be configured as Worker variables in the Cloudflare
dashboard (not credentials):

- `ALLOWED_HOSTS`: include `.workers.dev` and any staging custom hostname.
- `CSRF_TRUSTED_ORIGINS`: comma-separated HTTPS origins.
- `REDIS_URL`: optional staging Redis URL. Without it, Django uses the
  repository's in-memory Channels fallback.

Never commit secret values to Git.

## Deploy

Create/connect a **separate Cloudflare Worker** named
`loopin-django-staging`. Do not point the existing `loopin` Worker build at
this config.

For Cloudflare Workers Builds, configure this separate Worker with:

- Repository: `Vishnu0074/loopin`
- Root directory: `backend`
- Build command: `npm install`
- Deploy command: `npm run deploy:staging`
- Production branch: use the staging implementation branch until the PR is
  reviewed and merged; do not connect the existing `loopin` Worker to it.

From `backend/`:

```bash
npm run deploy:staging
npx wrangler containers list --config wrangler.cloudflare.staging.jsonc
```

The first Container deployment can take several minutes to provision. The
Worker URL is:

```text
https://loopin-django-staging.<account-subdomain>.workers.dev
```

Worker liveness:

```text
https://loopin-django-staging.<account-subdomain>.workers.dev/_cloudflare/health
```

Django health (must reach the Container):

```text
https://loopin-django-staging.<account-subdomain>.workers.dev/api/catalog/health/
```

## Staging database preparation

Before deploying, inspect migration state against the Neon staging branch:

```bash
DATABASE_URL='YOUR_NEON_STAGING_POOLED_URL' python manage.py showmigrations
DATABASE_URL='YOUR_NEON_STAGING_POOLED_URL' python manage.py migrate --plan
```

Review the plan before applying it. If the Neon branch was created from the
current production branch, it should already contain schema and data as of
the branch point. Only apply genuinely pending migrations to staging.

Do not run these commands against production Neon during staging.

## Build a dedicated Cloudflare APK

The Flutter project already supports `LOOPIN_API_URL` and `LOOPIN_WS_URL`
Dart defines. Build locally from the repository root:

```bash
flutter pub get
flutter build apk --release --flavor cloudflareStaging \
  --dart-define=LOOPIN_API_URL=https://loopin-django-staging.<account-subdomain>.workers.dev/api \
  --dart-define=LOOPIN_WS_URL=wss://loopin-django-staging.<account-subdomain>.workers.dev/ws/player/
```

The manual workflow `.github/workflows/cloudflare-staging-apk.yml` builds
the `cloudflareStaging` Android flavor and uploads the APK. Its package ID
has the `.staging` suffix and its launcher label is `Loopin Staging`, so it
can be installed alongside the production Loopin app. The existing Android
release workflow explicitly builds the `production` flavor.

## Validation checklist

- [ ] Worker liveness returns 200.
- [ ] Django catalog health returns 200 from the Container.
- [ ] Register and login work against staging data.
- [ ] JWT refresh and authenticated profile work.
- [ ] Preferences, likes, history and listening events work.
- [ ] Catalog search, music stream proxy and lyrics work.
- [ ] Recommendations and playlists work.
- [ ] WebSocket player state works across reconnects.
- [ ] Listen-together behavior is tested with multiple clients.
- [ ] Media upload/download behavior is tested (not durable until R2).
- [ ] No requests from the staging APK reach Render.
- [ ] No staging requests or test writes reach production Neon.

## Production cutover is separate

Only after API parity, realtime, media persistence, resource sizing, security,
and load tests are accepted should a separate production Worker and
production deployment configuration be created. Keep Render available as
the rollback target. Do not point existing users to Cloudflare in this
staging change.
