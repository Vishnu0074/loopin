# OriginOS Origin Island compatibility

Loopin exposes playback through Android's standard media session and media-style notification. This is the supported interoperability path for Origin Isle and other notification-based OriginOS integrations.

## What Loopin publishes

- Track title, artist and album through the `MediaItem` attached to each audio source.
- Album artwork through `MediaItem.artUri`.
- Playback state and standard media controls through `just_audio_background` / `audio_service`.
- A persistent media-playback foreground service while audio is active.

Loopin deliberately keeps its real Android application ID. It does not impersonate AMap or call Vivo's hidden, package-whitelisted SuperX registration API directly.

## Set up on a supported Vivo/iQOO phone

1. Install Origin Isle only from its official repository: https://github.com/fvhde/origin-isle
2. Grant Origin Isle **Notification access**.
3. In Origin Isle's **Apps** settings, allow **Loopin**.
4. Enable **Media sessions** casting in Origin Isle.
5. Enable **OriginOS Navigation** in Origin Island settings.
6. If cards stop appearing after the screen turns off, allow Origin Isle unrestricted battery use and auto-start as described by its documentation.

Origin Isle documents support for Vivo/iQOO devices running OriginOS 6. Its media card is driven by the source app's Android `MediaSession`, not by a custom Loopin-only channel.

## Important limitations

- Loopin cannot force Origin Island to render on unsupported firmware.
- Origin Isle is a separate companion app and needs its own notification-access permission.
- Do not change Loopin's `applicationId` to `com.autonavi.minimap`. Origin Isle documents that package spoof as a load-bearing workaround for its own standalone app; applying it to Loopin would conflict with the real AMap app and break Loopin's app identity.
- Origin Isle's repository is source-available under a no-redistribution license. Loopin references its public interoperability behavior and does not copy or bundle its implementation.

## Validation

On device, start a track and confirm that Loopin's media notification shows title, artist, artwork and play/pause state. Then check Origin Isle's log tab: it should report a media-player cast for Loopin. If it reports that media casting is disabled or Loopin is turned off, adjust those settings in Origin Isle.
