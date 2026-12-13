# Loopin — YouTube Music Provider

YouTube Music is now the primary catalogue and discovery provider for Loopin.

## Current implementation

- `lib/services/youtube_music_service.dart` — WEB_REMIX search, browse, suggestions, lyrics, radio discovery and unofficial stream resolution.
- `lib/services/youtube_music_catalog.dart` — normalized catalogue facade and legacy-track metadata matching.
- `lib/services/audio_service.dart` — existing just_audio player orchestration, resolving YouTube streams on demand.
- `backend/recommendations/engine.py` — YouTube Music metadata discovery plus Loopin's existing local personalization/ranking.
- `backend/catalog/views.py` — metadata-only search endpoint used by the browser player.
- `backend/templates/loopin/player.html` — YouTube IFrame embedded playback for the browser.
- `ide/src/auth/authManager.ts` — IDE companion YouTube Music search.

## Platform playback

- Android: unofficial WEB_REMIX / stream-manifest resolution feeds the existing native audio player. Background playback continues through the existing Android audio service.
- Django-hosted browser player: YouTube IFrame Player API is used for embedded video playback.
- Flutter Web app: still uses the direct resolver path and is not yet verified because browser CORS can block YouTube extraction requests. A dedicated Flutter IFrame adapter remains a follow-up.
- Local files: user-owned files remain a separate local playback source.

## Data retention

- Persist YouTube video IDs and track metadata, not direct stream URLs.
- Direct stream URLs are ephemeral and must be refreshed near playback.
- Automatic offline caching/downloading of YouTube audiovisual content is disabled.
- Queue snapshots, user playlists, likes and metadata can still be stored locally or synced through Loopin.

## Important

WEB_REMIX and stream extraction are undocumented, unofficial and may break without notice. This implementation is not an official YouTube Music SDK. The official API and IFrame Player API do not grant raw audio URLs or offline media download rights.

See [docs/YOUTUBE_MUSIC_MIGRATION.md](docs/YOUTUBE_MUSIC_MIGRATION.md) for the complete architecture, API references, SimpMusic research, limitations and verification checklist.
