# Loopin IDE Extension

## 0.1.11

- Make Refresh restart the WebSocket connection instead of only resubscribing.
- Add a working account menu with the signed-in account and sign-out action.
- Improve Search and Queue tab click handling.
- Surface webview JavaScript errors in extension logs.

## 0.1.10

- Improved playback ownership synchronization when a player connects or reconnects.
- Notify connected controllers when the active playback device changes.
- Recover stale playback ownership and surface failed playback-control sends.
- Improve realtime connection diagnostics for Play, Pause, Next, Previous, and Seek.

## 0.1.9

- Made the reconnect button request a fresh authoritative player snapshot even when the socket is already connected.
- Exposed backend command errors and active playback-device status in the sidebar instead of silently ignoring them.
- Automatically opens the sign-in view when no valid session is available.
- Added a bounded timeout and clearer error messages to song search.

# Loopin IDE Extension

## 0.1.8

- Hardened WebSocket connection and reconnection handling.
- Prevented playback commands from blocking extension activation and UI updates.
- Improved synchronization of the authoritative playback state and controls.
- Refined current-track, queue, and lyrics updates in the sidebar player.
