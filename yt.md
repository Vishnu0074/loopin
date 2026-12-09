# YouTube Music API Integration – Loopin V2

## 1. Overview

Loopin V2 uses YouTube Music's undocumented InnerTube API (`WEB_REMIX`) for music discovery and recommendations.

The integration is based on the implementation in the open-source **BlackHole** project.

The objective is to combine YouTube Music's discovery capabilities with Monochrome's music catalogue and stream resolution.

### Architecture goals

- Use YouTube Music for discovering songs and related tracks.
- Use Monochrome/JioSaavn for catalogue matching and playable stream URLs.
- Keep music discovery and recommendation processing on the client.
- Avoid depending on the Loopin Django backend for core music functionality.
- Preserve Monochrome as a fallback when YouTube Music is unavailable.

**Important:** YouTube Music results are discovery metadata, not direct playable audio URLs.

---

## 2. Reference implementation

**Repository:** [BrightDV/BlackHole](https://github.com/BrightDV/BlackHole)

**Primary implementation file:**

[lib/Services/yt_music.dart](https://github.com/BrightDV/BlackHole/blob/main/lib/Services/yt_music.dart)

BlackHole implements YouTube Music communication through the WEB_REMIX client.

Loopin V2 uses the same general API configuration and request model, adapted to its own provider architecture.

---

## 3. API configuration

### Base URL

```text
https://music.youtube.com/youtubei/v1/
```

### API parameters

```dart
static const baseApiEndpoint = '/youtubei/v1/';

static const ytmParams = {
  'alt': 'json',
  'key': 'YOUR_YOUTUBE_MUSIC_API_KEY',
};
```

The BlackHole source currently contains this public WEB_REMIX client key:

```text
AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30
```

This is a publicly visible key, not a private credential belonging to Loopin.

Its availability, quota and continued validity are not guaranteed.

### Client configuration

```json
{
  "context": {
    "client": {
      "clientName": "WEB_REMIX",
      "clientVersion": "1.YYYYMMDD.01.00",
      "hl": "en",
      "gl": "IN"
    },
    "user": {}
  }
}
```

The client version should be kept current. The reference implementation constructs a date-based version dynamically.

---

## 4. HTTP headers

A typical request uses:

```dart
final headers = {
  'Content-Type': 'application/json',
  'Origin': 'https://music.youtube.com',
  'Referer': 'https://music.youtube.com/',
};
```

The BlackHole implementation also initializes browser-like headers, including:

```dart
{
  'user-agent': 'Mozilla/5.0 ...',
  'accept': '*/*',
  'accept-encoding': 'gzip, deflate',
  'content-type': 'application/json',
  'origin': 'https://music.youtube.com',
  'cookie': 'CONSENT=YES+1',
}
```

Headers may need adjustment if the upstream service changes its requirements.

---

## 5. API endpoints

The following endpoints are defined in BlackHole's implementation.

| Endpoint | Purpose |
|---|---|
| `/search` | Search songs, artists, albums and playlists |
| `/browse` | Browse artist and music catalogue content |
| `/player` | Retrieve player metadata |
| `/playlist` | Retrieve playlist information |
| `/album` | Retrieve album information |
| `/artist` | Retrieve artist information |
| `/video` | Retrieve video information |
| `/channel` | Retrieve channel information |
| `/lyrics` | Retrieve lyrics |
| `/next` | Retrieve related tracks and continuation data |
| `/music/get_search_suggestions` | Retrieve search suggestions |

These are undocumented endpoints. Their availability and response formats may change.

### 5.1 Search

```http
POST https://music.youtube.com/youtubei/v1/search?alt=json&key=API_KEY
```

Example request:

```json
{
  "context": {
    "client": {
      "clientName": "WEB_REMIX",
      "clientVersion": "1.YYYYMMDD.01.00"
    }
  },
  "query": "Malare Malayalam song"
}
```

The response can contain music shelves and responsive list renderers.

Useful information includes:

- Video ID
- Song title
- Artist
- Album
- Thumbnail
- Duration

### 5.2 Related tracks / Radio

```http
POST https://music.youtube.com/youtubei/v1/next?alt=json&key=API_KEY
```

Example request:

```json
{
  "context": {
    "client": {
      "clientName": "WEB_REMIX",
      "clientVersion": "1.YYYYMMDD.01.00"
    }
  },
  "videoId": "YOUTUBE_VIDEO_ID",
  "playlistId": "RDAMVMYOUTUBE_VIDEO_ID"
}
```

This endpoint can provide continuation or radio-related data.

### 5.3 Browse

```http
POST https://music.youtube.com/youtubei/v1/browse?alt=json&key=API_KEY
```

Used for retrieving browsable catalogue content. The required browse identifiers and request structure depend on the operation.

### 5.4 Lyrics

```http
POST https://music.youtube.com/youtubei/v1/lyrics?alt=json&key=API_KEY
```

Lyrics availability and response structures are not guaranteed.

---

## 6. Search filters

BlackHole defines these search categories:

| Filter | Description |
|---|---|
| `songs` | Song search |
| `videos` | Video search |
| `albums` | Album search |
| `artists` | Artist search |
| `playlists` | Playlist search |
| `community_playlists` | Community playlists |
| `featured_playlists` | Featured playlists |

The WEB_REMIX API uses encoded `params` values to select different search filters.

The values must be maintained according to the reference implementation rather than assuming that a normal query parameter will work for every filter.

---

## 7. Loopin V2 implementation

The YouTube Music integration is already present in the merged Loopin V2 architecture.

**Repository:** [Vishnu0074/Loopin-Musics](https://github.com/Vishnu0074/Loopin-Musics)

**Merged PR:** [#12 – Re-engineer Loopin V2 around client-side music architecture](https://github.com/Vishnu0074/Loopin-Musics/pull/12)

### Main implementation file

```text
lib/services/youtube_music_discovery_provider.dart
```

### Provider responsibilities

- Initialize the WEB_REMIX request context.
- Search YouTube Music.
- Extract song metadata.
- Extract video IDs.
- Extract artist and album information.
- Extract thumbnails and durations.
- Retrieve radio/related-track candidates.
- Handle network errors and malformed responses.
- Return an empty result when YouTube Music discovery fails.

### Existing configuration

```dart
static const _apiKey = String.fromEnvironment(
  'YOUTUBE_MUSIC_API_KEY',
  defaultValue: 'PUBLIC_BLACKHOLE_WEB_REMIX_KEY',
);
```

```dart
static const _baseUrl =
    'https://music.youtube.com/youtubei/v1';
```

```dart
static const _clientVersion = String.fromEnvironment(
  'YOUTUBE_MUSIC_CLIENT_VERSION',
  defaultValue: '1.20261201.01.00',
);
```

The default key is already configured in the current repository source.

No additional key is required just to test the existing fallback integration.

---

## 8. Loopin V2 music architecture

The current architecture separates discovery from playback.

```text
Flutter UI
    |
    v
GlobalAudioService
    |
    v
MusicCatalogRepository
    |
    +-----------------------------+
    |                             |
    v                             v
MonochromeMusicProvider     YouTubeMusicDiscoveryProvider
    |                             |
    |                             |
    v                             v
JioSaavn catalogue           YouTube Music WEB_REMIX
and stream resolution        search / radio discovery
    |                             |
    +--------------+--------------+
                   |
                   v
          Recommendation Engine
                   |
                   v
           Local Candidate Ranking
                   |
                   v
           Deduplication and Filter
                   |
                   v
             Audio Queue
                   |
                   v
           Monochrome Stream URL
                   |
                   v
             just_audio
```

### Provider responsibilities

**YouTube Music**

- Discovery
- Search
- Related tracks
- Radio recommendations
- Song metadata

**Monochrome/JioSaavn**

- Catalogue matching
- Playable stream URL resolution
- Playback metadata
- Audio source fallback

**Recommendation engine**

- Merge candidates from multiple providers.
- Deduplicate tracks.
- Apply language preferences.
- Apply artist preferences.
- Consider listening history and likes.
- Reduce repeated recommendations.
- Maintain artist diversity.
- Refill the playback queue.

---

## 9. Important playback restriction

YouTube Music video IDs must never be treated as direct audio URLs.

For example:

```dart
Song(
  id: 'ytm:VIDEO_ID',
  title: 'Song Title',
  artist: 'Artist Name',
  mediaUrl: '',
);
```

The YouTube Music provider intentionally returns an empty `mediaUrl`.

The candidate must be matched against Monochrome before playback.

### Recommended matching procedure

1. Receive a YouTube Music discovery result.
2. Extract its title and artist.
3. Search Monochrome using title and artist.
4. Compare normalized song titles.
5. Compare normalized artist names.
6. Reject weak or ambiguous matches.
7. Use the matched Monochrome song ID and stream resolver.
8. Add only playable, validated results to the audio queue.

Never silently substitute an unrelated track when the matching score is low.

---

## 10. Credential management

Loopin V2 supports build-time configuration.

### GitHub Actions configuration

Navigate to:

```text
Repository
  → Settings
  → Secrets and variables
  → Actions
```

Add the following repository secret:

```text
YOUTUBE_MUSIC_API_KEY
```

Optionally add this repository variable:

```text
YOUTUBE_MUSIC_CLIENT_VERSION
```

The APK workflow reads these values and passes them using Dart defines.

Example:

```bash
flutter build apk --release --flavor production \
  --dart-define=YOUTUBE_MUSIC_API_KEY=YOUR_KEY \
  --dart-define=YOUTUBE_MUSIC_CLIENT_VERSION=YOUR_CLIENT_VERSION
```

### Security considerations

A Flutter APK is a client application. Build-time Dart defines do not make API keys secret.

A key embedded in an APK can be extracted.

Therefore:

- Never embed private server credentials.
- Use only keys intended for public client usage.
- Apply API restrictions wherever supported.
- Monitor quota consumption.
- Avoid committing personal credentials.
- Do not assume a public BlackHole key will remain usable indefinitely.

---

## 11. Error handling and fallback

YouTube Music is an optional discovery provider.

The application must continue working if YouTube Music is unavailable.

| Failure | Expected behavior |
|---|---|
| HTTP 400 | Log and return no candidates |
| HTTP 403 | Check key restrictions or access restrictions |
| HTTP 429 | Back off and retry later |
| HTTP 500 | Return no candidates |
| Timeout | Return no candidates |
| Empty response | Return no candidates |
| Invalid JSON | Handle parsing error |
| Missing video ID | Discard result |
| Missing title | Discard result |
| No Monochrome match | Do not play candidate |
| Expired stream URL | Resolve again before playback |

Monochrome should remain available as the primary music catalogue and playback fallback.

---

## 12. Limitations

1. WEB_REMIX is undocumented and can change without notice.
2. Public API keys may be shared and rate-limited.
3. Client versions may become outdated.
4. YouTube search results may not have a corresponding Monochrome track.
5. YouTube Music discovery does not guarantee playback availability.
6. YouTube IDs are metadata references, not direct stream URLs.
7. The integration does not eliminate third-party service dependencies.
8. Lyrics and browse endpoints may require additional request structures.
9. API behavior may differ between clients, regions and account states.

The official YouTube Data API v3 is a separate product and should not be confused with this WEB_REMIX integration.

---

## 13. Testing checklist

### Discovery

- [ ] Search Malayalam songs.
- [ ] Search Tamil songs.
- [ ] Search Hindi songs.
- [ ] Search English songs.
- [ ] Search artists.
- [ ] Search albums.
- [ ] Search playlists.
- [ ] Test empty search responses.
- [ ] Test malformed responses.

### Radio and recommendations

- [ ] Retrieve related tracks.
- [ ] Verify song metadata extraction.
- [ ] Verify video ID extraction.
- [ ] Verify artist extraction.
- [ ] Verify deduplication.
- [ ] Verify language preference ranking.
- [ ] Verify artist diversity.
- [ ] Verify cooldown filtering.

### Playback

- [ ] Match YouTube discoveries against Monochrome.
- [ ] Reject weak matches.
- [ ] Reject ambiguous matches.
- [ ] Resolve Monochrome stream URLs.
- [ ] Verify playback on Android.
- [ ] Verify queue refill.
- [ ] Verify expired URL recovery.

### Reliability

- [ ] Test HTTP 429.
- [ ] Test HTTP 403.
- [ ] Test timeout.
- [ ] Test empty responses.
- [ ] Test unavailable YouTube Music.
- [ ] Verify Monochrome-only fallback.

---

## 14. Source references

- [BlackHole GitHub repository](https://github.com/BrightDV/BlackHole)
- [BlackHole YouTube Music implementation](https://github.com/BrightDV/BlackHole/blob/main/lib/Services/yt_music.dart)
- [Loopin V2 repository](https://github.com/Vishnu0074/Loopin-Musics)
- [Loopin V2 merged architecture PR #12](https://github.com/Vishnu0074/Loopin-Musics/pull/12)
- [Loopin V2 YouTube Music provider](https://github.com/Vishnu0074/Loopin-Musics/blob/main/lib/services/youtube_music_discovery_provider.dart)

---

## 15. Final architecture decision

Loopin V2 uses YouTube Music as an additional discovery and recommendation source, not as its primary audio-streaming provider.

Monochrome/JioSaavn remains responsible for resolving playable music.

This separation keeps the music architecture provider-neutral and allows Loopin to replace or add discovery providers without rewriting its playback engine.

**Current implementation status:** YouTube Music search and radio discovery are integrated in the merged Loopin V2 PR #12. Additional endpoint coverage, compatibility testing and ongoing maintenance remain necessary because WEB_REMIX is undocumented.
