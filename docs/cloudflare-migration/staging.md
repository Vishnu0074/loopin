# Loopin native Cloudflare Worker APK testing

This document describes a dedicated Android test build for the container-free
native Worker. It is **not a production API cutover** and must not replace the
production API URL or production APK.

## Current deployed native Worker

- Worker: `loopin-api-native-staging`
- API base URL: `https://loopin-api-native-staging.vishnusajan71.workers.dev/api`
- Worker liveness: `https://loopin-api-native-staging.vishnusajan71.workers.dev/_native/health`
- Database health: `https://loopin-api-native-staging.vishnusajan71.workers.dev/api/catalog/health`
- Database: existing Neon database through the existing Cloudflare Hyperdrive binding.

The liveness and database health endpoints have returned HTTP 200. Database
health reported Neon connected through Cloudflare Hyperdrive.

## Important scope and data-safety limitations

The native Worker is an incremental migration. It currently implements:

- `POST /api/auth/login/` and `POST /api/auth/token/`
- `GET /api/auth/me/`
- `POST /api/auth/token/refresh/`
- `GET /api/catalog/health`
- `GET /_native/health` and `GET /healthz`

Other known API namespaces deliberately return `501 migration_incomplete`.
Registration, preferences, catalog search/streaming, listening, likes, history,
recommendations, playlists, listen-together and other Django APIs are not yet
ported. The native Worker also does **not** implement the player WebSocket or
listen-together WebSocket.

**This APK is for controlled authentication/API smoke testing only. It is not
a usable replacement for the production Loopin APK.** Do not distribute it to
regular users or use it for normal listening.

The existing Hyperdrive ID is reused and points to the existing Loopin Neon
database; this is not an isolated Neon staging branch. Do not use registration,
test accounts, or endpoints that could write production data. The currently
implemented login/profile/refresh flow is intended to be read-focused, but
verify all requests before broader testing.

## Android flavor and URL configuration

The Android `cloudflareStaging` flavor has a separate application ID suffix
and launcher label, so the test APK can be installed alongside production.
The production flavor and its default API URL remain unchanged.

Flutter reads:

- `LOOPIN_API_URL` for the REST API base URL (include `/api`).
- `LOOPIN_WS_URL` for the player WebSocket URL.

The native Worker WebSocket implementation is pending. The staging APK
workflow therefore defaults the WebSocket URL to the existing Django-backed
production player socket. This is a temporary mixed-target test configuration;
native-issued JWT compatibility with that socket must be verified before
relying on synchronized playback. You can override both workflow inputs when
running the workflow.

## Build locally

From the repository root:

```bash
flutter pub get
flutter build apk --release --flavor cloudflareStaging \
  --dart-define=LOOPIN_API_URL=https://loopin-api-native-staging.vishnusajan71.workers.dev/api \
  --dart-define=LOOPIN_WS_URL=wss://loopin-api.vishnusajan71.workers.dev/ws/player/
```

Output:

```text
build/app/outputs/flutter-apk/app-cloudflareStaging-release.apk
```

## Build through GitHub Actions

Run the manual workflow:

```text
.github/workflows/cloudflare-staging-apk.yml
```

It builds only when manually dispatched, runs Flutter analysis, builds the
`cloudflareStaging` flavor, and uploads the APK as
`loopin-cloudflare-staging-apk` for 14 days. The workflow defaults to the
native Worker API and the existing Django player WebSocket.

## Required validation before wider use

- [ ] Native login works against an existing account.
- [ ] Native access token is accepted by the existing Django API.
- [ ] Existing Django-issued access/refresh tokens are accepted by native API.
- [ ] Refresh behavior and expiry claims match SimpleJWT.
- [ ] Player WebSocket accepts a native-issued token and preserves the current protocol.
- [ ] Native Worker implements the required API contracts for Flutter.
- [ ] Native player and listen-together WebSockets are implemented and tested.
- [ ] API and WebSocket tests pass before production traffic is moved.

## Production policy

Do not change `AuthService.baseUrl`'s production default, the production
Android flavor, production DNS, or the existing production Worker as part of
this test-build change. Production cutover is a separate task after API,
authentication, WebSocket, security, data-safety and load-test parity.
