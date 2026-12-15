# Loopin — YouTube / YouTube Music Integration Guide

> Status: migration research and implementation specification  
> Scope: Flutter Android + Web client, with Django retained only for account, playlist-sync, social/realtime and optional telemetry features.  
> Last reviewed: 2026-12-13

## 1. Migration objective

Loopin is migrating away from JioSaavn as its music catalogue and playback provider. YouTube and YouTube Music are intended to become the primary source for:

- Song and video search.
- Artist, album and playlist discovery.
- Track metadata, thumbnails and duration.
- Radio / related-track discovery.
- Music and video playback.
- Search suggestions.
- Video metadata and supported captions/subtitle experiences.

Loopin should own its user experience, queue, player state, recommendations, listening history, likes and locally created playlists. Provider identifiers must remain attached to tracks so that a saved item can be resolved against YouTube again.

**Important architecture distinction:** YouTube Data API v3, YouTube embedded playback, and YouTube Music's internal InnerTube interface are different products/interfaces. They do not provide interchangeable capabilities.

## 2. Baseline code findings before this branch's migration changes (master inspected 2026-12-13)

The repository already has a partial YouTube Music integration:

- `lib/services/youtube_music_service.dart` — WEB_REMIX/InnerTube discovery client; currently implements search, browse, suggestions, lyrics lookup, radio candidates and a stream resolver.
- `lib/services/smart_search_service.dart` — currently combines YouTube Music discovery with `MonochromeApi` catalogue search and matches YouTube results to JioSaavn tracks.
- `lib/services/monochrome_api.dart` — JioSaavn search, encrypted URL decoding, stream resolution and web catalogue calls.
- `lib/services/audio_service.dart` — player orchestration; currently imports the Monochrome service for stream resolution.
- `backend/catalog/music_api.py` — Django JioSaavn search and stream endpoints.
- `backend/recommendations/engine.py` — Django-side recommendation candidate search still calls JioSaavn.
- `lib/services/lyrics_service.dart` — contains JioSaavn-specific lyric lookup/fallback logic.
- `yt.md` and `search.md` — older design notes that describe the hybrid YouTube-discovery + JioSaavn-playback architecture.

The current discovery client returns IDs in the form `ytm:<videoId>` and intentionally leaves `mediaUrl` empty. This is why replacing only the search UI will not complete the migration.

## 3. Official YouTube developer interfaces

### 3.1 YouTube Data API v3

Official documentation: https://developers.google.com/youtube/v3

Use this API for permitted metadata and catalogue operations. Common resources:

| Resource / method | Intended use | Typical fields |
|---|---|---|
| `search.list` | Search videos, channels and playlists | id, snippet |
| `videos.list` | Retrieve video metadata and status | snippet, contentDetails, status, statistics |
| `channels.list` | Channel / creator metadata | snippet, contentDetails, statistics |
| `playlists.list` | Playlist metadata | snippet, contentDetails |
| `playlistItems.list` | Items in a playlist | snippet, contentDetails |
| `commentThreads.list` | Public comment threads where permitted | snippet, replies |
| `captions.list` | Caption track metadata, subject to authorization | caption resource |
| `captions.download` | Download a caption track only when the caller has the required permissions | caption content |

References:
- Search: https://developers.google.com/youtube/v3/docs/search/list
- Videos: https://developers.google.com/youtube/v3/docs/videos/list
- Channels: https://developers.google.com/youtube/v3/docs/channels/list
- Playlists: https://developers.google.com/youtube/v3/docs/playlists/list
- Playlist items: https://developers.google.com/youtube/v3/docs/playlistItems/list
- Captions: https://developers.google.com/youtube/v3/docs/captions

The Data API does **not** return a direct MP3/AAC/Opus media URL. It is a metadata and management API, not an audio-stream extraction API.

### 3.2 YouTube IFrame Player API

Official documentation: https://developers.google.com/youtube/iframe_api_reference

Use the IFrame Player API to embed and control YouTube video playback in supported web views/browsers. It exposes player state, playback controls, current time, duration, volume and events.

Player parameters: https://developers.google.com/youtube/player_parameters

Important constraints:
- The player must be presented in the supported embedded-player experience.
- Player branding, controls, attribution and required UI must not be hidden or misrepresented.
- Autoplay behavior is browser-controlled and may require a user gesture.
- Playback availability can depend on region, age restrictions, embedding permissions and account state.
- The IFrame API is not a general-purpose raw audio URL provider.
- It does not provide a supported way to extract an audio-only URL for `just_audio`.

For web, use an embedded player when implementing a fully official playback path. Do not assume that a YouTube video ID can be passed directly to `just_audio`.

### 3.3 YouTube Android playback

YouTube's public Data API is not a native background-audio SDK. Do not design an Android service around the assumption that Data API v3 can produce a background audio stream.

For a compliant native experience, use an officially supported YouTube playback surface/SDK if one is available for the required platform and use case, or open/hand off playback to the official YouTube application. Verify current Google documentation and platform terms before selecting a native integration.

## 4. YouTube Music InnerTube / WEB_REMIX

YouTube Music's web client communicates with internal endpoints commonly referred to as InnerTube. These endpoints are not a stable, public developer API and are not covered by the same compatibility guarantees as YouTube Data API v3.

Loopin's existing `YouTubeMusicService` uses the `WEB_REMIX` client context and currently contains calls such as:

| InnerTube operation | Use in Loopin | Stability |
|---|---|---|
| `search` | Search songs and music entities | Undocumented |
| `browse` | Artist, album, playlist and home shelves | Undocumented |
| `music/get_search_suggestions` | Autocomplete | Undocumented |
| `next` | Radio / related tracks / continuation | Undocumented |
| `lyrics` | Lyrics metadata/content where returned | Undocumented |
| `player` | Player response metadata | Undocumented |

Typical base path used by web clients:

```text
https://music.youtube.com/youtubei/v1/
```

A WEB_REMIX request commonly carries a client context containing a client name/version and locale. Exact request bodies, headers, response renderer paths, continuation tokens and client versions can change without notice.

**Do not treat these endpoints as official, supported YouTube API contracts.** Isolate them behind a provider interface, parse defensively, add timeouts/backoff, and ensure the rest of Loopin remains usable when they fail.

Existing implementation to inspect:
- `lib/services/youtube_music_service.dart`

Reference projects for architectural study:
- SimpMusic: https://github.com/maxrave-dev/SimpMusic
- InnerTune (inspiration acknowledged by SimpMusic): https://github.com/Malopieds/InnerTune
- BlackHole (earlier Flutter reference): https://github.com/BrightDV/BlackHole

Do not copy request credentials or assume public keys embedded in other projects are available for Loopin's production use. Client-side keys are extractable from APKs and web bundles.

## 5. Streaming audio and video

### 5.1 Supported official path

- Use the official embedded YouTube player for YouTube video playback where supported.
- Use Data API metadata only to identify and describe content.
- Do not convert Data API responses into fabricated media URLs.
- Do not route YouTube audiovisual bytes through Loopin's Django/Cloudflare infrastructure.
- Do not promise background audio, lock-screen playback, audio-only playback or offline playback unless the selected official playback product explicitly supports that use case.

### 5.2 Unofficial extraction path (research only; not an official API)

Projects such as SimpMusic use unofficial YouTube Music interfaces and media-client techniques. SimpMusic's README states that it uses hidden YouTube Music APIs and credits SmartTube for stream URL extraction. Its project guide describes a dedicated scraper service and a player/media layer.

This approach has material risks:
- Internal client behavior and signatures change without notice.
- Direct media URLs may expire and may be region/account/client dependent.
- Signature/cipher handling can break independently of search.
- A successful request today is not a stable service-level guarantee.
- It may conflict with YouTube's terms and developer policies.
- A provider outage can break playback for all Loopin users.

This guide records the architecture for evaluation only. Do not represent unofficial extraction as an official YouTube capability or as guaranteed production support. Before shipping it, review the current YouTube Terms, applicable copyright/licensing obligations and distribution model.

## 6. Downloading, caching and offline storage

YouTube API Services Developer Policies: https://developers.google.com/youtube/terms/developer-policies

The policy states that API clients must not download, import, back up, cache or store copies of YouTube audiovisual content, or make it available for offline playback, without YouTube's prior written approval.

Therefore Loopin must distinguish the following:

| Data | Local persistence approach |
|---|---|
| Loopin-owned playlists, likes, queue, settings, listening history | Store locally in app database; sync only when user enables it |
| YouTube video IDs and user-created references | Store IDs and minimal permitted metadata, subject to current API data retention/refresh rules |
| Search results / API metadata | Follow the relevant YouTube API storage, refresh and deletion policies |
| Artwork thumbnails | Do not assume permanent caching rights; follow API policy and attribution/refresh requirements |
| YouTube audio/video bytes | Do not download or retain for offline playback without written permission |
| User-owned local audio files | May be indexed/played under the user's rights and platform permissions |
| Content licensed directly to Loopin | Store only according to the explicit licence terms |

YouTube Premium's own offline feature is not permission for a third-party app to implement its own downloader.

For Loopin's local-first architecture, persist the user's library and app state—not copies of YouTube media.

## 7. Lyrics and captions

Lyrics are not guaranteed by YouTube Music search or player responses.

Possible sources:
- YouTube Music internal lyrics operation (undocumented; may be absent or change).
- YouTube captions/transcripts, only where accessible through a permitted route.
- A separately licensed lyrics provider.
- User-provided LRC files or user-edited lyrics.

The official captions API is permission-restricted. Caption download is not a generic public transcript endpoint; authorization and ownership requirements apply. Do not scrape or download captions for videos the user does not control by assuming `captions.download` is open.

Loopin should keep lyrics provider-agnostic:
1. Resolve the track's stable YouTube video ID.
2. Query the configured lyrics source.
3. Match title, artist and duration.
4. Store user-created or otherwise permitted lyrics locally.
5. Keep timed-LRC parsing and display independent from the source provider.

## 8. SimpMusic architecture study

Repository: https://github.com/maxrave-dev/SimpMusic  
Default development branch at time of inspection: `dev`  
License shown by GitHub: GPL-3.0

The current project guide describes these architectural areas:

| Area | Responsibility | Loopin takeaway |
|---|---|---|
| `core/service/kotlinYtmusicScraper` | YouTube Music internal API client | Keep provider protocol isolated |
| `core/domain` | Models, use cases and repository contracts | Keep UI independent from provider payloads |
| `core/data` | Repository implementations and Room persistence | Separate local library from remote discovery |
| `core/media/media3` | Android Media3/ExoPlayer integration | Keep playback engine separate from discovery |
| `core/media/media-jvm` | Desktop media playback | Platform-specific player adapters |
| `core/service/lyricsService` | Multiple lyrics providers | Use a provider chain and matching |
| `listenTogether` | Realtime synchronized sessions | Keep collaboration transport independent of music source |

The README lists search, radio, music/video playback, playlists, lyrics providers, caching and offline playback among its features. These are feature descriptions, not proof that every mechanism is officially supported by YouTube.

**License warning:** SimpMusic is GPL-3.0. Study its public architecture and independently implement compatible concepts. Do not copy or port its source code into Loopin without a deliberate GPL compatibility and distribution decision. Do not copy its assets, branding or credentials.

## 9. Recommended Loopin target architecture

```text
Flutter UI
   |
   v
Loopin domain models / use cases
   |
   +----------------------+-----------------------+
   |                      |                       |
   v                      v                       v
YouTube discovery     Local library          Lyrics providers
provider              database               (independent)
   |                      |
   v                      v
YouTube IDs          playlists / likes /
metadata             history / queue
   |
   v
Playback provider abstraction
   |
   +--> Official embedded YouTube player (web/video path)
   |
   +--> Approved native playback path (only if supported)
   |
   +--> User-owned / licensed local media
```

Recommended contracts:

- `MusicDiscoveryProvider`: search, suggestions, browse, artist/album/playlist results.
- `MusicPlaybackProvider`: prepare, play, pause, seek, duration, position and errors. A provider must explicitly declare supported capabilities such as background playback, audio-only, video and offline.
- `LyricsProvider`: lyrics lookup and matching.
- `LocalLibraryRepository`: playlists, likes, history, queue snapshots and user preferences.
- `MusicIdentity`: provider name + stable provider ID (for YouTube, video ID). Never rely on title alone as a primary key.

Do not put short-lived stream URLs in the persistent Song model or local library. Resolve playback resources at playback time and keep them in transient memory only.

## 10. Data model migration

Use provider-qualified IDs to avoid collisions:

```json
{
  "provider": "youtube",
  "provider_id": "VIDEO_ID",
  "id": "youtube:VIDEO_ID",
  "title": "Track title",
  "artists": ["Artist"],
  "album": "Album",
  "thumbnail_url": "https://...",
  "duration_seconds": 210,
  "is_video": false
}
```

Migration rules:
- Existing JioSaavn IDs must not be reinterpreted as YouTube IDs.
- For existing saved tracks, attempt metadata matching only as a one-time migration and ask for user confirmation where ambiguous.
- Keep original IDs in a migration field until the user library migration has been verified.
- Deduplicate by provider + provider ID, not title.
- Store playback resources only in transient playback state.
- Keep the user's playlist/like/history records even if a provider item becomes unavailable.

## 11. Backend responsibilities after migration

The Django backend does not need to proxy music search or audiovisual streams.

Retain backend functionality only where Loopin actually needs cross-device or account features:
- Authentication and account profile.
- Optional playlist/library synchronization.
- Listen Together room coordination and WebSocket signaling.
- Optional aggregated telemetry, with consent and low-frequency batching.
- Administrative operations.

Retire the JioSaavn-specific catalogue endpoints and recommendation scraping only after the Flutter client no longer calls them. Do not delete unrelated account, listening-history, playlist-sync or realtime endpoints as part of the provider migration.

If standalone mode remains the default, core local playback and library operations must work without a Loopin backend connection.

## 12. Migration checklist

### Discovery and metadata
- [ ] Replace JioSaavn search with YouTube search/discovery.
- [ ] Search songs, artists, albums, playlists and videos.
- [ ] Add suggestions and pagination/continuation.
- [ ] Normalize artist, album, thumbnail and duration metadata.
- [ ] Update home/discover/category pages.
- [ ] Update recommendation candidate generation and ranking.
- [ ] Remove JioSaavn fallback paths.

### Playback
- [ ] Choose and document a supported playback mode for Android.
- [ ] Choose and document a supported playback mode for Web.
- [ ] Ensure the chosen mode supports required background/lock-screen behavior before promising it.
- [ ] Keep player controls, queue and audio effects independent from provider logic.
- [ ] Handle unavailable, private, age-restricted, region-restricted and embedding-disabled videos.
- [ ] Do not persist temporary media URLs.
- [ ] Remove JioSaavn stream resolution and Django stream proxy.

### Library and local-first
- [ ] Migrate stored IDs safely.
- [ ] Keep likes, playlists, history and queue local-first.
- [ ] Retain optional account sync separately from provider integration.
- [ ] Do not store YouTube audiovisual files offline without written permission.

### Lyrics and other features
- [ ] Remove JioSaavn-specific lyric ID resolution.
- [ ] Use a provider-independent lyrics chain.
- [ ] Verify video playback, captions, subtitles and transcript permissions separately.
- [ ] Update web player and IDE extension metadata integrations if they consume provider IDs.

### Backend cleanup
- [ ] Search all clients for `/catalog/music/` calls.
- [ ] Search Django code for `jiosaavn.com`, DES decryption and provider-specific parsing.
- [ ] Remove recommendation scraping imports only after no caller remains.
- [ ] Remove obsolete catalog tests/migrations only after confirming no production data depends on them.
- [ ] Keep user playlists, likes, listening history, Listen Together and auth intact.

### Verification
- [ ] `flutter analyze`
- [ ] Flutter unit tests for metadata parsing and provider failure behavior.
- [ ] Android playback tests on real devices.
- [ ] Web playback tests in supported browsers.
- [ ] Test no-network startup and local library behavior.
- [ ] Test provider outage, HTTP 403/429, expired resources and unavailable videos.
- [ ] Confirm no JioSaavn references remain in active application code.

## 13. Official references

- YouTube Data API overview: https://developers.google.com/youtube/v3
- Search list: https://developers.google.com/youtube/v3/docs/search/list
- Videos list: https://developers.google.com/youtube/v3/docs/videos/list
- Channels list: https://developers.google.com/youtube/v3/docs/channels/list
- Playlists list: https://developers.google.com/youtube/v3/docs/playlists/list
- Playlist items list: https://developers.google.com/youtube/v3/docs/playlistItems/list
- Captions list: https://developers.google.com/youtube/v3/docs/captions/list
- Captions download: https://developers.google.com/youtube/v3/docs/captions/download
- IFrame Player API: https://developers.google.com/youtube/iframe_api_reference
- Player parameters: https://developers.google.com/youtube/player_parameters
- API Services Terms: https://developers.google.com/youtube/terms/api-services-terms-of-service
- Developer Policies: https://developers.google.com/youtube/terms/developer-policies
- Required Minimum Functionality: https://developers.google.com/youtube/terms/required-minimum-functionality
- SimpMusic: https://github.com/maxrave-dev/SimpMusic
- InnerTune: https://github.com/Malopieds/InnerTune
- BlackHole: https://github.com/BrightDV/BlackHole


## 13. Implementation status on `feature/youtube-provider-migration`

The first implementation pass has now been applied on this branch:

- Flutter search, browse, autocomplete and discovery use `YouTubeMusicService` and normalized `ytm:<videoId>` song IDs.
- Added `YouTubeMusicCatalog` as the common catalogue/playback facade. Legacy saved track IDs are resolved by title and artist search instead of being interpreted as YouTube IDs.
- Removed the Flutter `MonochromeApi` implementation and its DES/JioSaavn dependency.
- Removed JioSaavn-specific lyrics lookup and the Saavn Dev lyrics fallback. YouTube Music lyrics are attempted first, followed by LRCLIB, Better Lyrics and Lyrics.ovh.
- Django recommendation discovery now queries YouTube Music WEB_REMIX and returns YouTube video IDs and metadata for Loopin's existing personalization/ranking layer.
- Removed the Django JioSaavn search/stream module and its stream-proxy route. The remaining catalogue search route is metadata-only and now returns YouTube Music search results for the browser player.
- The web player uses the YouTube IFrame Player API for embedded playback rather than the retired direct-stream proxy.
- The IDE companion search uses YouTube Music WEB_REMIX directly.
- Disabled automatic offline media downloads/caching for provider streams. Queue snapshots and metadata can still be stored locally; user-owned local files are not affected.
- Removed unused JioSaavn prototype screens and the DES package dependency.

### Runtime limitations and verification still required

This branch has not yet been validated with Flutter analysis/builds or Django tests. Before merging, verify at minimum:

1. Flutter `pub get`, `flutter analyze`, Android debug/release builds and Web build.
2. YouTube search, entity browse, autocomplete and radio on Android.
3. Native stream resolution, expiry/403 recovery, queue auto-advance and background playback.
4. Legacy liked songs/playlists/history whose IDs were created by the old provider.
5. Listen Together host/follower playback with YouTube IDs.
6. Browser search, embedded playback, seek, play/pause, next/previous and WebSocket state synchronization.
7. Django recommendation tests, YouTube search endpoint tests and existing account/listening/realtime regressions.

WEB_REMIX and direct stream extraction are unofficial and unstable. A successful stream resolution today is not a guarantee that the same client, format or URL will remain available. Direct stream URLs are short-lived; resolve them close to playback and retry on expiry. The web client deliberately uses the embedded player because browser direct-stream playback and cross-origin behavior are not dependable.

**Offline YouTube media storage is intentionally disabled.** Do not re-enable it without prior written permission from YouTube or a separate, clearly licensed media source. Metadata, artwork URLs, playlist structure and queue state are separate from storing copies of audiovisual content.


### Flutter Web playback caveat

The Flutter Web app still shares the `just_audio` playback path and therefore attempts the direct stream resolver. This is not yet verified in a browser: `youtube_explode_dart` can encounter browser CORS restrictions when resolving YouTube pages/streams, and a server-side media proxy would add bandwidth and compliance concerns. The Django-hosted browser player is the current embedded-player path. A separate Flutter Web IFrame playback adapter is still required before claiming full Flutter Web playback parity.


## Local-first user data

The local-first storage, compact song metadata model, homepage section cache, 40-song history, on-device listening statistics and one-time migration from the old server library are documented separately in [LOCAL_FIRST_MUSIC_ARCHITECTURE.md](LOCAL_FIRST_MUSIC_ARCHITECTURE.md). YouTube remains the online discovery/stream provider; it is not the storage layer for Loopin's likes, playlists or listening history.


## Production policy status

The SimpMusic-style WEB_REMIX/direct-stream approach is unofficial. The current implementation uses reverse-engineered web requests and stream extraction rather than a supported YouTube Music SDK. YouTube's published Developer Policies prohibit scraping YouTube applications, obtaining API Data through non-API technology, and background playback through YouTube API clients. They also prohibit storing copies of audiovisual content and offline playback without prior written approval. The current Option A path therefore has material policy risk and is not an officially supported or policy-cleared production integration. Keep the provider migration draft until this is explicitly reviewed. [Official policy](https://developers.google.com/youtube/terms/developer-policies).

## 14. Secondary JioSaavn playback fallback

The Flutter client retains YouTube Music as its primary discovery and playback provider while using JioSaavn only as a secondary stream resolver when YouTube cannot provide a playable URL.

Implementation:
- lib/services/jiosaavn_service.dart queries the saavn.dev search API and reads returned song metadata and available stream URLs.
- A candidate must have a strong normalized title match, at least one matching credited artist, and a compatible duration when both durations are available. This avoids falling back to a same-title cover or unrelated recording.
- The resolver chooses the highest-quality stream URL exposed by the provider. If the search result does not contain a stream URL, it requests the matching song details once.
- GlobalAudioService uses the fallback for direct playback, recommendation queue resolution, recovery during YouTube provider cooldown, and one retry if an initially resolved YouTube URL fails when playback starts.
- Loopin Sync, Listen Together and listening-history previews also use the secondary resolver.
- The JioSaavn stream URL is used directly by the player. Audio bytes are not proxied through Loopin's Django backend.
- Temporary HTTP(S) provider stream URLs are removed from persisted playback snapshots. Provider IDs, track metadata, queue state and user-owned local file URLs remain intact. A fresh stream is resolved when restoring playback.

Scope boundaries:
- JioSaavn is not restored as the discovery catalogue, recommendation source, or default provider.
- Search, artist/album browsing, homepage sections and recommendations remain YouTube Music-based.
- This does not enable automatic downloads or offline caching of provider audio.
- The current Flutter Web path may still be affected by browser CORS restrictions on the JioSaavn API or media CDN. Android is the primary target for validating this fallback.
- The implementation uses an unofficial third-party API surface. Availability, response shape, rate limits, stream expiry and applicable rights/terms can change. Do not treat it as a guaranteed or licensed content source.

Reference API documentation: https://saavn.dev (unofficial API surface). Community API implementation and response examples: https://github.com/cyberboysumanjay/JioSaavnAPI.