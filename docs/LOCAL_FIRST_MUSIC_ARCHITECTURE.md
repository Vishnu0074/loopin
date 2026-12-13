# Loopin — Local-First Music Architecture

## Goal

The Flutter app should render the user's library, homepage snapshots, recent listening activity and listening statistics from on-device data first. YouTube Music is used for discovery and online stream resolution, not as the database for user-owned state.

## Storage adapters

- Android/native: SQLite database `loopin_music.db`, table `local_documents`, keyed compact JSON documents.
- Flutter Web: browser localStorage through the existing `AppStorage` adapter.
- Native SQLite initialization has a persistent key-value fallback through `AppStorage` if the database plugin is unavailable.

The store is exposed through `LocalMusicStore`; screens and BLoCs do not access SQLite/localStorage directly.

## Compact song record

Only metadata needed to identify and render a song is stored:

| Field | Purpose |
|---|---|
| `id` | Canonical `ytm:<videoId>` or local-file identifier |
| `title` | Track title |
| `subtitle` | Compact display subtitle, usually album or artist |
| `artist` | Artist name |
| `album` | Album name when available |
| `cover_image` | Artwork URL |
| `duration_seconds` | Track duration |
| `language`, `genre` | Optional discovery metadata |

**Never persist `mediaUrl` / signed stream URLs.** They expire and must be resolved again immediately before playback. The local store contains metadata, not copies of YouTube audiovisual content.

## Local documents

- `liked_songs_v1`: compact liked-song records.
- `playlists_v1`: playlist ID, name, artwork URL, owner, visibility and song count.
- `playlist_songs_<id>`: ordered compact song records for each playlist.
- `homepage_sections_v1`: query-keyed YouTube Music section results for featured cards, preferred languages and artists.
- `listening_history_v1`: most recent 40 unique songs, with last-played timestamp, play count and accumulated listening seconds.
- `remote_library_imported_v1`: one-time migration marker for importing the previous server-backed likes, playlists, history and listening aggregate.

## Startup and refresh flow

1. App startup hydrates the local library immediately.
2. Homepage restores cached preferences, stats, language/artist sections and artwork URLs.
3. Category and Discover pages render cached results first.
4. When online, YouTube Music WEB_REMIX refreshes the homepage section snapshots in the background (30-minute refresh window).
5. New section results replace the matching query cache; an empty/failed refresh does not erase valid local results.
6. A one-time authenticated migration imports the previous server library after the local library has already rendered.

## Local user data

- Likes and playlist mutations write to local storage; no login or API request is required.
- Playlist detail and song order are stored locally.
- Player like controls refresh the shared Library BLoC after local persistence.
- Listening history is updated from actual playback progress, deduplicated by song ID and capped at 40 unique songs.
- Listening time, daily activity, streaks, total plays and top tracks are computed from local aggregates. No periodic Django stats heartbeat or listening-event upload is required.
- Personal Mix, Repeat and offline recommendation fallback use local likes, history, stats and cached homepage songs first.

## YouTube Music dependency

- Homepage sections and search results are discovered using the existing unofficial YouTube Music WEB_REMIX client (the selected SimpMusic-style approach).
- The local cache stores IDs and display metadata only.
- Stream resolution remains online and on demand. A temporary stream URL is never a durable identifier.
- If the device is offline, saved library metadata, playlists, history, statistics and cached search/category previews remain available. YouTube-hosted tracks cannot be streamed without a connection.
- User-owned local audio files remain eligible for offline playback through the existing local-file path.

## WebSocket boundary

The local library and statistics do not require WebSockets. Listen Together can continue to use the existing optional realtime transport when enabled. Local playback, likes, playlists, homepage cache and history must remain usable when realtime is disabled or disconnected.

## Current implementation files

- `lib/services/local_music_database.dart` and platform adapters — persistent storage backend.
- `lib/services/local_music_store.dart` — compact data models and local operations.
- `lib/services/playlist_service.dart` and `lib/bloc/library_bloc.dart` — local-first library and one-time migration.
- `lib/services/stats_service.dart` — on-device listening aggregates and history updates.
- `lib/services/recommendation_service.dart` — local-first discovery fallback and YouTube Music radio.
- `lib/screens/home.dart` — cached homepage sections and YouTube Music refresh.
- `lib/screens/discover_page.dart` and `lib/screens/category_grid_page.dart` — cached-first result rendering.

## Verification still required

- Android: install, restart, airplane-mode startup, likes, playlist CRUD/reorder, history cap, statistics and local-file playback.
- Web: browser refresh/reopen, localStorage persistence, cached sections and offline fallback.
- Online: one-time migration of old likes/playlists/history/stats; homepage refresh; YouTube stream URL expiry/re-resolution.
- Regression: Listen Together when enabled, background playback, queue refill and account logout/login behavior.

This branch has been edited remotely; Flutter analysis, Android/Web builds and device-level tests have not yet been run.


## YouTube policy warning

The current WEB_REMIX discovery and direct stream resolver are unofficial reverse-engineered integrations. Local caching does not make them an approved YouTube integration. YouTube's published Developer Policies prohibit scraping YouTube applications, accessing API Data through non-API technology, and background playback through YouTube API clients; they also restrict storing audiovisual copies and offline playback without prior written approval. The current SimpMusic-style provider path therefore carries material policy and service-availability risk and must not be described as an officially supported or policy-cleared production integration. See the [YouTube API Services Developer Policies](https://developers.google.com/youtube/terms/developer-policies).


## Storage management and reinstall recovery

The Settings page includes a Manage storage screen. It reports logical UTF-8 payload sizes for liked songs, playlist metadata and song lists, homepage cache, listening history and listening statistics. These are estimates of stored records, not the full SQLite file allocation or Android's total app-size figure. Download size and file count are queried from the shared media collection.

### Portable backup

- Export uses Android's Storage Access Framework `ACTION_CREATE_DOCUMENT`; the user chooses where to save `Loopin_Backup.json` (for example Documents, Downloads or removable storage).
- Restore uses `ACTION_OPEN_DOCUMENT`; it validates the backup format/version before restoring likes, playlists, per-playlist song lists, homepage cache, history and local listening statistics.
- Credentials and session tokens are not exported.
- The backup is an ordinary JSON file controlled by the user. Copy it to cloud storage or another device if cross-device recovery is required.
- The app-private SQLite database is deleted by Android on uninstall. The portable backup is the recovery mechanism; users must export it before uninstalling and restore it after reinstalling.

### Audio file downloads

The player overflow menu has a Download action for direct HTTPS audio files that the user owns or is licensed to save. Android writes these files through MediaStore into the shared `Music/Loopin` folder. It uses scoped storage and does not request broad file-management permissions. Download metadata and content URIs are stored locally, and the Downloads page can play saved files through the Android content URI. The folder's audio files remain in shared storage after the app is uninstalled. The JSON backup includes the downloaded-track metadata so it can be restored with the library.

YouTube Music IDs (`ytm:<videoId>`) are deliberately rejected by the download action. The app does not extract or save YouTube-hosted streams as offline audio. This is separate from the app's metadata backup and avoids treating a temporary stream URL as a downloadable asset.

### Play Protect and storage permissions

The implementation does not add `MANAGE_EXTERNAL_STORAGE`, legacy broad external-storage permissions, or accessibility permissions. Backup uses the system document picker and audio writes use MediaStore's app-scoped shared-media access. This follows Android's scoped-storage model, but no implementation can guarantee that Play Protect will never flag an app; sideloaded apps may still be scanned. Distribution outside Play Store does not waive copyright or YouTube service restrictions.


## Offline playback and library interaction hardening

- The playback look-ahead window is three upcoming queue entries. Before those entries are attached or advanced, Loopin checks the local download index and uses an existing MediaStore `content://` or local `file://` URI when the matching track has already been downloaded.
- Restoring the current track and preparing queued tracks also check the local download index before attempting online stream resolution. This allows already-downloaded tracks in a playlist to play without a network connection.
- This look-ahead does **not** automatically download YouTube Music streams. YouTube-hosted audio remains stream-only; local metadata and artwork URLs are not playable audio.
- Player likes use immediate optimistic state, duplicate-tap protection and serialized local writes. Library BLoC refreshes cannot overwrite an in-flight like mutation.
- Playlist create/add/remove/reorder/rename/delete/visibility operations use the local store. Playlist mutations are serialized to avoid concurrent read-modify-write loss. Duplicate additions are detected, song counts are derived from saved song lists, and the player shows which playlists already contain the current track.
- The Add Songs sheet now reads Liked and Recent directly from local storage. It does not require a backend source endpoint.
- The first-run legacy account import is moved out of the library event handler; it cannot hold the local library UI waiting on a network request. If no session exists yet, a later library refresh can retry the import after sign-in.
- Playlist search still needs internet because it queries YouTube Music. Existing playlist contents and local library sources remain available offline.
