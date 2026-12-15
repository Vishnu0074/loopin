# Loopin

**Because one play is never enough.**

Loopin is a local-first music player built with Flutter. The project is currently under active development, and features and service integrations may change as development continues.

> **Development status:** Music streaming is currently unavailable in this repository's current development state. The streaming integration is being worked on and should not be considered functional at this time. For music streaming, use the updated pre-release builds available on the [Loopin_Dir releases page](https://github.com/Vishnu0074/Loopin_Dir/releases).

## What Loopin is working towards

### Music discovery
- Search for songs and explore artists, albums, playlists and music categories.
- Browse homepage sections based on preferred languages and artists.
- Get related tracks and radio-style recommendations.
- Reopen recently viewed discovery sections from the on-device cache.

Music discovery and streaming depend on third-party services and are subject to ongoing development. **Streaming is currently unavailable in this repository's development build.**

### Playback
The app's playback experience is under development. Planned and existing player capabilities include:
- A manageable, reorderable playback queue.
- Background playback and system media controls on supported platforms.
- Track information and lyrics where providers make them available.
- Local audio-file playback on supported devices.

These capabilities do not mean online music streaming is currently working. For the latest pre-release with music streaming, visit the [Loopin_Dir releases](https://github.com/Vishnu0074/Loopin_Dir/releases).

### Your library, on your device
- Like and unlike songs.
- Create, rename, reorder and delete playlists.
- Add and remove tracks, with duplicate protection.
- View recent listening activity, play counts and listening statistics.
- Keep your library available when signed out or offline.

Likes, playlists, listening history and listening aggregates are stored locally first. They do not require an account or a continuous connection to Loopin's backend.

### Local files and offline listening
- Play audio files already available on your device.
- Save eligible direct audio files that you own or are licensed to download.
- Check the next three queue entries for an existing local download and use that file when available.
- Export and restore a portable library backup using Android's system document picker.

Loopin does **not** download or cache YouTube-hosted audio for offline playback. Cached song details and artwork links are metadata, not offline audio.

### Personal recommendations
- Use your liked songs, recent listening and cached discovery results as local recommendation signals.
- Personalize discovery with preferred languages and artists.
- Keep local recommendation fallbacks available when the network is unavailable.

### Listen Together
- An optional realtime mode can share playback state between connected Loopin clients.
- Standalone mode is enabled by default. When it is enabled, the realtime player connection and its heartbeat are disabled.
- Listen Together requires a network connection and sends the playback information needed for synchronization. See [Privacy & Security](#privacy--security).

## Privacy & Security

**Your personal library is local-first. Loopin is designed not to require centralized collection of your listening history or library to work.** The following describes what the current implementation does; it is not a claim that no data ever leaves your device.

### What stays on your device

The local store holds:
- Liked-song metadata and playlist details/song lists.
- Recent listening history and locally calculated listening statistics.
- Cached homepage and discovery metadata.
- Downloaded-file references and playback preferences.

On Android, this data is stored in the app's local database/app storage. On Web, the app uses browser local storage. Android removes app-private data when the app is uninstalled. Use the in-app backup export before uninstalling if you want to keep your library.

Listening history and statistics are calculated locally. The current client does not periodically upload listening events or send a listening-statistics heartbeat to Loopin's backend.

### What may be sent to services

Some features need network requests:
- **Music discovery and playback:** When available, search terms, provider IDs and playback-resolution requests are sent to third-party music services. Music streaming is currently unavailable in this repository's development state. Third-party services may receive normal request metadata such as your IP address and browser/client information under their own policies.
- **Optional account features:** If you register or sign in, your email address and phone number are sent to Loopin's backend for account functionality. Session tokens are stored by the app and sent with authenticated requests.
- **Legacy library migration:** An authenticated one-time import can retrieve an older server-backed library into local storage. Normal likes, playlist edits and listening statistics are local-first after migration.
- **Listen Together:** If you turn off Standalone mode and connect realtime features, Loopin sends playback state and synchronization data — such as the current track, queue, playback position and, when used, lyrics — to the realtime service so your connected clients can stay in sync.

Network providers and hosting infrastructure may process request metadata or operational logs. Their handling is governed by their own policies and settings.

### What Loopin does not do by design

- No in-app advertising.
- No third-party analytics or advertising-tracking SDK is configured in the Flutter client.
- No periodic listening-history or listening-statistics upload is required for local playback and library features.
- No location or contacts permission is requested by the Android app.
- No automatic YouTube audio downloading or offline stream caching.
- No credentials are included in the portable library backup.

### Android permissions

The Android app declares permissions for internet access, playback/background operation, notifications, startup restoration and related media-player behavior. It does not request broad file-management access, location access or contacts access. Backup uses Android's system document picker, and eligible audio-file writes use Android MediaStore.

### Security notes

- Keep your device and operating system updated and use a device screen lock.
- Treat exported backup files as personal data: anyone with access to the file can read its contents. Store it somewhere you trust.
- Signing out removes the app's active session from the client; it does not delete an account or records held by a backend provider.
- Local-first storage does not mean every feature is offline: online discovery, account services and Listen Together need a network.
- This README is a description of the current codebase, not a guarantee that third-party services retain no request data. Review the policies of the services you choose to use.

## Platforms

- **Android** — primary mobile experience.
- **Web** — browser-based experience using browser local storage.
- **Desktop builds** — platform support depends on the current Flutter runner and plugin availability; Android and Web are the primary supported targets.

## Technology

- Flutter and Dart.
- just_audio for audio playback and platform audio integrations.
- Local SQLite-backed storage on native platforms, with browser local storage on Web.
- YouTube Music WEB_REMIX / InnerTube-based discovery and stream-resolution integration (unofficial, unsupported and currently unavailable for streaming in this development state).
- Optional Django-backed account and realtime services.

## Run locally

1. Install the Flutter stable SDK.
2. Clone the repository.
3. Fetch dependencies and run the target you want to test.

```bash
git clone https://github.com/Vishnu0074/loopin.git
cd loopin
flutter pub get

# Android
flutter run

# Web
flutter run -d chrome
```

Build commands:

```bash
flutter build apk --release
flutter build web --release
```

Some account and realtime functionality depends on the configured backend. Music discovery and playback depend on third-party service availability; online music streaming is currently unavailable in this repository's development state. For a pre-release build with music streaming, use the [Loopin_Dir releases page](https://github.com/Vishnu0074/Loopin_Dir/releases).

## Project documentation

- [Local-first music architecture](docs/LOCAL_FIRST_MUSIC_ARCHITECTURE.md)
- [YouTube Music integration and migration notes](docs/YOUTUBE_MUSIC_MIGRATION.md)

## Important integration notice

Loopin's YouTube Music discovery and stream-resolution path uses unofficial, reverse-engineered interfaces. These are not stable public APIs and are not an official YouTube playback SDK. Their behavior and availability can change, and use may be subject to third-party terms and policies. Do not assume that this integration is approved, supported or policy-cleared by YouTube.

---

Made for people who always have one more song to play.
