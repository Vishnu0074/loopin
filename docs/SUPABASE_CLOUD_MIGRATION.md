# Supabase cloud migration

## Target operating modes

- **Standalone (signed out):** local database is authoritative. No Supabase requests are made. Likes, playlists, history, settings, downloads and playback remain local. Listen Together is unavailable.
- **Cloud (signed in):** local database remains the immediate playback/UI source. Supabase synchronizes account-owned metadata and enables Listen Together. Offline mutations are queued locally and retried when connectivity returns.
- Signing out never deletes local library data. Account-scoped cloud data must not leak into another account.

## Current migration status

This branch adds the optional Supabase SDK bootstrap and the first database/RLS migration. It does not yet replace Django authentication or API calls. The existing AuthService is still Django-backed, so switching authentication before the Supabase project is configured would break existing accounts and account screens.

## Configure the Flutter client

Pass the Supabase project URL and publishable key at build time:

    flutter run \
      --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
      --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY

The publishable key is intended for client applications. Never put a Supabase secret/service-role key in Flutter, GitHub Actions artifacts, or the repository.

If either value is missing or initialization fails, Loopin continues in local-only mode.

## Database setup

Apply supabase/migrations/202612150001_loopin_cloud_sync.sql in the Supabase SQL Editor. RLS is enabled for every user-owned table. The client must use the authenticated Supabase session; never bypass RLS with a service-role key.

The initial schema stores metadata only:
- profiles
- liked song metadata
- playlists and ordered playlist tracks
- listening history events
- user preferences

Do not upload audio, downloaded files, stream URLs, temporary playback URLs, or device cache.

## Required implementation phases

1. **Foundation (this branch):** optional SDK bootstrap and secure initial schema.
2. **Auth migration:** move login, registration, session restore and logout to Supabase Auth. Decide how existing Django accounts are migrated before removing Django auth.
3. **Sync engine:** add a durable local outbox, account-scoped sync cursors, idempotent upserts and conflict rules. Merge local guest data with existing cloud data on first sign-in; never replace either side wholesale.
4. **Mode policy:** signed-out users remain standalone. Signed-in users use cloud mode and cannot manually enable Standalone Mode; local playback still works offline.
5. **Listen Together:** replace Django room REST/WebSocket transport with Supabase Realtime Broadcast and Presence. Send only user actions and room state changes, not continuous position pings. Reconcile room state after reconnect.
6. **Retirement:** remove Django endpoints and deployment only after feature parity, migration tests and rollback validation.

## Data merge rules

- Likes: union by song_id.
- Playlists: preserve stable playlist IDs; merge by playlist ID and track ID; retain explicit track ordering.
- History: deduplicate by immutable event_id, then retain the latest 40 events per user/device policy.
- Preferences: resolve per setting using an explicit updated-at/version rule, not device clock alone.
- Downloads and cached audio: remain device-local and are never uploaded.
- Sync failures: keep local changes and retry with bounded backoff; cloud unavailability must never block playback.

## Security requirements

- Every account-owned row has a user ownership key and RLS policy based on auth.uid().
- Never ship service-role/secret keys in the Flutter app.
- Validate room membership and playback control permissions server-side.
- Do not log passwords, access tokens, refresh tokens, or private user content.
