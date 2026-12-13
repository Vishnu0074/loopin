# Loopin — YouTube Music Search

## Goal

Use YouTube / YouTube Music as Loopin's primary discovery provider. Search must not call JioSaavn or depend on the Django music catalogue.

## Existing implementation

- `lib/services/youtube_music_service.dart` — existing WEB_REMIX discovery client.
- `lib/services/smart_search_service.dart` — currently combines YouTube Music discovery with the old Monochrome/JioSaavn catalogue. This hybrid behavior must be removed during the provider migration.

## Required search behavior

- Search songs and videos.
- Search artists, albums and playlists.
- Provide autocomplete suggestions.
- Support browse pages and continuation tokens where available.
- Parse provider metadata defensively.
- Deduplicate by provider + video ID.
- Handle unavailable, private, age-restricted and region-restricted content.
- Keep search UI independent of the provider response schema.

## Target flow

```text
Search UI
   |
   v
MusicDiscoveryProvider
   |
   v
YouTubeMusicService
   |
   v
Normalized Loopin Song / MusicEntity models
   |
   +--> Local search history / library
   |
   +--> PlaybackProvider (separate contract)
```

## Important

A YouTube Music video ID is an identifier, not a playable media URL. Search and metadata APIs do not return a direct audio stream. Playback must use a separately selected playback integration appropriate to Android and Web.

Do not use JioSaavn as a fallback. If YouTube discovery fails, show a provider error/empty state and preserve the user's local library and queue.

See [docs/YOUTUBE_MUSIC_MIGRATION.md](docs/YOUTUBE_MUSIC_MIGRATION.md) for official API references, playback options, data-retention/download restrictions, SimpMusic architecture research and the full migration checklist.
