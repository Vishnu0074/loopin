# Loopin — YouTube Music Search

## Provider

YouTube Music WEB_REMIX is Loopin's single music discovery/catalogue source. Flutter search and browse call `YouTubeMusicService` directly. The Django metadata search endpoint is retained only for the browser companion player.

## Implemented behavior

- Search song results and video IDs.
- Search artists, albums and playlists through entity renderers.
- Browse entity pages and continuation tokens.
- Autocomplete suggestions.
- Normalize provider results to Loopin `Song` and `YouTubeMusicEntity` models.
- Store provider IDs as `ytm:<videoId>`.
- Resolve old saved track IDs by title/artist metadata search rather than treating old provider IDs as YouTube IDs.
- Discover radio candidates through YouTube Music `next` / related-track responses.
- Keep playback resolution separate from search metadata.

## Data flow

```text
Flutter Search / Discover / Playlists / Pool
                 |
                 v
         SmartSearchService
                 |
                 v
        YouTubeMusicService
          WEB_REMIX / InnerTube
                 |
                 v
   Normalized Song + MusicEntity models
                 |
        +--------+--------+
        |                 |
        v                 v
   Local library     Playback provider
   and queue         (stream resolver)
```

## Important constraints

A video ID is not a playable media URL. Search returns metadata; Android resolves a fresh stream URL separately. The browser player uses the YouTube IFrame Player API instead of the Django stream proxy.

WEB_REMIX is undocumented and unstable. If YouTube stream resolution fails, the Android playback resolver may search JioSaavn for a strict title/artist/duration match and use its direct stream URL as a secondary fallback. If both providers fail, show an error and preserve the local library and queue.

Offline YouTube media caching is disabled. Store metadata and provider IDs, not copies of audiovisual content.

See [docs/YOUTUBE_MUSIC_MIGRATION.md](docs/YOUTUBE_MUSIC_MIGRATION.md) for the full migration guide.
