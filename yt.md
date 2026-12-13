# Loopin — YouTube Music Migration

The previous version of this document described a hybrid architecture where YouTube Music discovery was matched against JioSaavn for playback. That architecture is being retired.

The canonical, current research and migration specification is:

- [YouTube Music Migration Guide](docs/YOUTUBE_MUSIC_MIGRATION.md)

The guide covers:
- Official YouTube Data API v3 metadata/search capabilities.
- YouTube IFrame Player API and embedded video playback.
- YouTube Music InnerTube / WEB_REMIX (unofficial and unstable).
- Audio/video playback constraints.
- Download, caching and offline-storage restrictions.
- Lyrics and captions.
- SimpMusic architecture research.
- Loopin's target provider abstraction and migration checklist.

**Current repository status:** `youtube_music_service.dart` already implements part of YouTube Music discovery, but `monochrome_api.dart`, Django's music catalogue API and the recommendation engine still contain JioSaavn dependencies. The code migration is not complete until those call sites are removed and Android/Web playback behavior is verified.
