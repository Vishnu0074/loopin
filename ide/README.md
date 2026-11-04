# Loopin for VS Code & Antigravity IDE 🎵

Stream live music player state, queue, synchronized LRC lyrics, and direct player controls seamlessly within VS Code and Google Antigravity IDE.

---

## 🌟 Features

- **⚡ Real-Time Player Sync**: Connected via WebSockets to the Loopin server and Flutter app. Updates dynamically with track changes, seek positions, and play/pause state.
- **🎤 Synchronized Lyrics**: High-precision LRC timestamp parsing, automatic active-line scrolling, smooth size transitions, clean white active text (without a background highlight), and clickable timestamps to seek.
- **⏯️ Full Playback Controls**: Control playback directly from the sidebar or VS Code Status Bar (Play, Pause, Next, Previous, Interactive Seek Bar), with an animated equalizer while music is playing.
- **📋 Live Queue Viewer**: See the currently playing track at the top, followed by deduplicated upcoming songs with clear spacing.
- **🔒 Secure Authentication**: Native JWT login stored in VS Code `SecretStorage` with auto-reconnect and refresh support.
- **✨ Ultra-Modern Glassmorphic UI**: Sleek sidebar matching VS Code dark/light themes with smooth animations, neon accents, and responsive layout.

---

## 🚀 Getting Started

### 1. Sign In
You can sign in either:
- Directly inside the Loopin sidebar view (Username / Email & Password)
- Or via the Command Palette (`Ctrl+Shift+P` / `Cmd+Shift+P`):
  ```
  Loopin: Login
  ```

### 2. Live Sync
Once authenticated:
1. Start playing a track on your **Loopin Flutter App**.
2. The extension automatically syncs playback status, album art, duration, queue, and real-time scrolling lyrics in VS Code!

---

## 🎮 Commands

| Command | Description |
|---|---|
| `Loopin: Login` | Authenticate with your Loopin account |
| `Loopin: Logout` | Sign out and clear stored tokens securely |
| `Loopin: Reconnect WebSocket` | Force reconnect the WebSocket stream |
| `Loopin: Play / Pause` | Toggle playback state |
| `Loopin: Play` | Resume playback |
| `Loopin: Pause` | Pause playback |
| `Loopin: Next Track` | Skip to next song in queue |
| `Loopin: Previous Track` | Skip to previous song |
| `Loopin: Focus Sidebar Player & Lyrics` | Open and focus the Loopin sidebar view |

---

## ⚙️ Extension Settings

- `loopin.serverUrl`: Base REST API URL (Default: `https://loopin-api-xuaf.onrender.com`)
- `loopin.wsUrl`: WebSocket stream endpoint (Default: `wss://loopin-api-xuaf.onrender.com/ws/player/`)
- `loopin.statusBar.showCurrentSong`: Toggle track name in status bar (Default: `true`)
- `loopin.statusBar.showControls`: Toggle quick playback buttons in status bar (Default: `true`)
- `loopin.statusBar.showEqualizer`: Show the animated status bar equalizer while playing (Default: `true`)
- `loopin.autoScrollLyrics`: Auto-center active lyric lines (Default: `true`)

---

## 🏗️ Architecture

```
Flutter Loopin App (Playback Authority)
         │
         │ WebSocket (Live State / Lyrics / Queue)
         ▼
 Loopin Backend (Render)
         │
         ├──────────────► VS Code Extension (Client)
         │
         └──────────────► Antigravity IDE Extension (Client)
```
