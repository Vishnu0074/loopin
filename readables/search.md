# Loopin — YouTube-Style Smart Search

## 1. Overview

Implement a YouTube Music-style search experience in the original Loopin Flutter application using the existing YouTube Music WEB_REMIX API implementation inspired by BlackHole.

No additional Django search backend or paid search API is required.

## 2. API Endpoints

Base URL:

```text
https://music.youtube.com/youtubei/v1/
```

| Endpoint | Purpose |
|---|---|
| `/search` | Search songs, artists, albums and playlists |
| `/music/get_search_suggestions` | Search autocomplete and suggestions |
| `/browse` | Browse music catalogue and discovery |
| `/artist` | Artist information |
| `/album` | Album information |
| `/playlist` | Playlist information |
| `/lyrics` | Retrieve song lyrics |
| `/next` | Related tracks and radio continuation |
| `/player` | Player metadata |

Use the WEB_REMIX client context and request headers implemented in the BlackHole reference.

Reference: https://github.com/BrightDV/BlackHole/blob/main/lib/Services/yt_music.dart

## 3. Search Features

- Search by song title.
- Search by artist name.
- Search by album and playlist.
- Search suggestions while typing.
- Search music by browsing artists and albums.
- Display trending and popular music through available discovery results.
- Retrieve song lyrics.
- Search previously retrieved lyrics using a local index.

## 4. Lyrics-Based Search

The `/lyrics` endpoint retrieves lyrics for a known song. It does not guarantee searching arbitrary lyrics across the entire YouTube Music catalogue.

Implement local lyrics indexing using SQLite:

1. Retrieve lyrics when available.
2. Normalize and store lyrics with the associated song ID.
3. Search stored lyrics for matching phrases.
4. Display matching songs.
5. Expand the index as users discover and play more songs.

This provides middle-lyrics search for songs whose lyrics have already been indexed locally.

## 5. Architecture

```text
User Search
    |
    v
Search Service
    |
    +---- YouTube Music API
    |       |
    |       +---- Search
    |       +---- Suggestions
    |       +---- Browse
    |       +---- Lyrics
    |       +---- Related Tracks
    |
    +---- Local SQLite Lyrics Index
    |
    v
Unified Search Results
    |
    v
Monochrome / JioSaavn
    |
    v
Music Playback
```

YouTube Music is used for discovery and metadata. Resolve playable tracks through Monochrome/JioSaavn rather than treating YouTube Music video IDs as playable audio URLs.

## 6. Implementation Requirements

- Debounce search requests (approximately 300 ms).
- Show suggestions while typing.
- Support loading, empty and error states.
- Deduplicate results using track IDs and metadata matching.
- Cache recent searches and lyrics.
- Implement pagination where supported.
- Keep search independent of the existing playback service.
- Provide fallback when YouTube Music requests fail.

## 7. Final Decision

Use the existing BlackHole-inspired YouTube Music API integration for catalogue search and discovery, and SQLite for locally indexed lyrics.

**No Django backend changes are required.**

Note: WEB_REMIX is an unofficial internal YouTube Music API and can change without notice. Keep the integration isolated behind a search provider interface.