# Loopin container-free Cloudflare migration

Status: **audit baseline / migration not production-ready**  
Branch: `migration/cloudflare-native-worker`

This document records the Django surface inspected before replacing the container runtime. It is a migration contract, not a claim that the Worker already implements these routes.

## Non-negotiable rollout rules

- Keep the existing Neon PostgreSQL project, schema, rows, and configured Hyperdrive binding. Do not recreate Hyperdrive, reset data, or run Django migrations from a Worker.
- Do not change Flutter, web-player, or IDE API/WebSocket base URLs until parity tests pass.
- Do not deploy a partial Worker to the production Worker name.
- Keep the current container-backed deployment configuration untouched until the replacement has passed contract, auth, WebSocket, and smoke tests.
- Never commit secrets, database URLs, Hyperdrive IDs, or production user data.

## Current Django HTTP route inventory

The root URL configuration mounts the following route groups. App-level route names below are relative to the mount prefix.

| Prefix | Methods / route suffixes | Responsibility | Migration gate |
|---|---|---|---|
| `/api/auth/` | `preferences/`, `admin/users/`, `admin/user-limit/`, `register/`, `login/`, `token/`, `me/`, `data/` | Registration, login, JWT identity, profile/preferences, user data controls and admin controls | Preserve existing Django users/password hashes, JWT claims/lifetimes, ownership and staff checks |
| `/api/auth/token/refresh/` | POST | Refresh JWT | Match SimpleJWT refresh validation and response shape |
| `/api/catalog/` | `health/`, `config/`, `app-update/`, `installation/`, `installation/download/<kind>/`, `admin/services/`, `music/search/`, `music/stream/<song_id>/` | App configuration, update/install metadata, music provider search/stream resolution, admin service flags | Preserve public/admin access, headers, redirects and provider payloads |
| `/api/listening/` | `events/`, `likes/`, `lyrics/`, `settings/audio/`, `history/`, `stats/`, `admin/likes/`, `admin/listening/` | Listening events/batches, likes, lyrics, audio preferences, history and stats | Preserve idempotency, pagination, aggregation, per-user ownership and admin restrictions |
| `/api/recommendations/` | `discover/`, root, `rank/`, `next/`, `mix/`, `repeat/` | Existing recommendation engine and shared YouTube Music V2 routes | Preserve request/response envelopes, limits, authentication for personalized routes and provider fallback |
| `/api/playlists/` | root, `<playlist_id>/`, `<playlist_id>/songs/`, `<playlist_id>/reorder/`, `sources/` | Playlist CRUD, songs, ordering, visibility and sources | Enforce owner/public visibility and atomic reorder/add/remove semantics |
| `/api/listen-together/` | `rooms/`, `rooms/<code>/` | Listen-together room create/read/control | Preserve host/co-host permissions, participant presence and persisted room state |

Other Django web routes also exist: `/player/`, `/downloads/`, `/queue/`, `/lyrics/`, `/login/`, `/register/`, `/profile/`, root home, `/admin/`, and `/media/<path>`. These need an explicit client-usage decision before decommissioning Django. Do not assume all are unused.

## WebSocket contract inventory

Django ASGI exposes two authenticated WebSocket routes:

### `/ws/player/`

- JWT authentication from the query string / Django Channels authentication implementation.
- Per-user player state: track, position, duration, playing, queue, lyrics and monotonically increasing revision.
- Single authoritative player client per user; other clients receive owner status and send commands to that owner.
- Actions include `subscribe`, `state`, `lyrics`, `queue`, `playback_event`, `next`, `previous`, `play`, `pause`, `toggle`, `seek`, `append_track`, `play_track`, and `command_result`.
- Existing implementation stores live state and client ownership in process memory. This is not safe across restarts or multiple instances and must not be copied as-is into stateless Worker isolates.

### `/ws/listen-together/<6-char-code>/`

- JWT authentication, active-room validation, host/co-host/listener roles.
- Welcome snapshot includes room code, host identity, state, suggestions, participants and server time.
- Actions include `ping`, `presence`, `suggest`, `set_role`, `heartbeat`, `playback`, `queue_update`, `suggestion_decision`, and `end_room`.
- Host-only audio-frame relay exists; frames are limited to 4096 bytes.
- Room state and participant presence are persisted through Django model operations; broadcasts include participant, snapshot, playback, queue, suggestion and room-ended events.
- Migration must define durable coordination and concurrency semantics. An isolate-local map is not an acceptable replacement.

## Target container-free architecture

1. **Cloudflare Worker (TypeScript)** as the public HTTP/API and WebSocket entrypoint. Use explicit route modules and shared request/response validation.
2. **Hyperdrive binding** to the existing Neon PostgreSQL database. Use parameterized SQL and bounded per-request database work. Keep the existing binding; inject its existing ID through deployment configuration rather than source control.
3. **JWT compatibility layer** that verifies existing HS256 access/refresh tokens and signs compatible tokens using a Worker secret. Preserve Django's user IDs and password hashes. Profile PBKDF2 CPU cost before choosing a password verification strategy; never silently weaken the hash.
4. **Durable Objects only where stateful coordination is required**, not Containers. Use a per-user Durable Object for player ownership/state and a per-room Durable Object for listen-together presence, ordering, and fan-out. These are lightweight state coordinators, not Docker workloads. If the target requires literally zero Durable Objects, a separate managed realtime service is required; ordinary Workers alone cannot provide reliable cross-isolate WebSocket fan-out.
5. **External music providers** remain external. Do not proxy audio bytes through the Worker. Return compatible provider metadata/URLs as current clients expect.
6. **No Django ORM, Daphne, Dockerfile, Container class, or @cloudflare/containers dependency** in the final deployment path.

## Database compatibility

The Worker must operate against the existing Django-created tables and constraints. Initial schema areas observed include Django `auth_user`, `accounts_userprofile`, listening events/likes/history/audio settings, playlists and playlist songs, and realtime room data. Before writing SQL, inspect every model, migration, constraint, index, and serializer/view implementation for the affected app. Do not infer missing columns or field semantics from model names alone.

Use transaction boundaries for operations that currently rely on Django transactions, especially:
- registration and profile creation;
- event batches and idempotency;
- like/unlike upserts;
- playlist create/update/song mutations/reorder;
- listen-together room creation, role changes and state persistence.

## Implementation phases and acceptance gates

### Phase A — route and contract audit
- Inventory every mounted Django route, methods, serializers, permission classes, pagination and response/error shapes.
- Inventory every Flutter, web-player and IDE call site and both WebSocket protocols.
- Extract schema/model constraints and create sanitized golden request/response fixtures.
- Result: checked-in route matrix and contract fixture set.

### Phase B — Worker foundation
- TypeScript Worker router, CORS, JSON errors, request IDs, bounded body sizes and structured logs.
- Hyperdrive connection helper, parameterized query helpers and transaction wrapper.
- JWT verification/signing and Django PBKDF2 compatibility tests.
- Durable Object protocols for player and room coordination.
- Result: health/auth/database integration tests on a disposable Neon branch.

### Phase C — HTTP parity
Implement and test catalog, accounts, listening, playlists, recommendations and admin endpoints. Preserve API prefixes, trailing-slash behavior, payloads, pagination and permission checks. No production URL change during this phase.

### Phase D — realtime parity
Implement both WebSocket protocols, auth, ownership/roles, revisions, presence expiry, fan-out, reconnect snapshots and room persistence. Add multi-client tests and disconnect/reconnect tests.

### Phase E — compatibility and rollout
- Run route-by-route contract tests against Django and Worker using the same fixture inputs and a disposable Neon branch.
- Test existing JWTs issued by Django against the Worker and Worker-issued tokens against existing client flows.
- Run Flutter integration tests and web/IDE smoke tests.
- Verify provider behavior, limits, CORS, error handling, latency and Cloudflare CPU/subrequest limits.
- Deploy the new Worker under a separate staging name first. Switch production routing only after every required gate passes and rollback is verified.

### Phase F — remove container infrastructure
Only after Phase E is signed off:
- Replace production Worker entrypoint/config with the container-free Worker and Durable Object bindings.
- Remove `containers`, `LoopinDjangoContainer`, `@cloudflare/containers`, Docker image config and unused Docker build files.
- Remove old Container migration bindings only with a reviewed Durable Object migration plan; never reuse or delete a live class binding casually.
- Remove container-specific scripts/dependencies and update deployment docs.
- Keep a rollback deployment and verify health/API/WebSocket behavior after cutover.

## Current blockers / evidence gaps

- The existing `cloudflare_worker/worker.py` is explicitly a partial implementation. Its README lists substantial missing API parity and says not to switch clients yet.
- The current production config still uses `cloudflare_worker/index.js`, `cloudflare_worker/container.js`, a Dockerfile image, and a Durable Object Container class.
- The Python Worker auth implementation is not yet proven compatible under Cloudflare runtime CPU limits; login hashing needs profiling.
- The two realtime protocols have behavior beyond simple broadcast and require durable state coordination.
- The complete Django view/serializer/permission implementations and all client call sites still need route-by-route inspection before SQL handlers can be considered equivalent.

**Production status: unchanged.** This branch is an isolated migration workstream. No production Worker configuration, Flutter base URL, Neon schema, or production data has been changed by this audit.
