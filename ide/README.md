Loopin for VS Code & Antigravity

Bring your music experience directly into your development environment.
Downloads:Link:https://loopin-api.vishnusajan71.workers.dev/downloads/

Loopin integrates your music player with Visual Studio Code and Google Antigravity IDE, allowing you to monitor and control playback in real time without leaving your workspace.

Stream live playback information, browse your upcoming queue, follow synchronized lyrics, and manage playback directly from your IDE.

Web Player: [https://loopin-api.vishnusajan71.workers.dev/](https://loopin-player-web-preview.onrender.com/)

Playback from the Loopin Web Player or Mobile App is synchronized automatically with your connected IDE.
Install Loopin from the Visual Studio Code Marketplace or the supported Antigravity IDE extension marketplace.
Link:https://loopin-api.vishnusajan71.workers.dev/downloads/

Authenticate using either of the following methods:

Sidebar Authentication

Open the Loopin sidebar and enter your username or email address and password.

Command Palette
1. Open the Command Palette using Ctrl+Shift+P on Windows/Linux or Cmd+Shift+P on macOS.
2. Search for Loopin: Login.
3. Enter your credentials when prompted.
Once authenticated:
1. Open the [Loopin Web Player](https://loopin-api.vishnusajan71.workers.dev/) or launch the Loopin Mobile App.
2. Sign in using your Loopin account.
3. Start playing a track.
Your IDE will automatically receive playback updates, including track information, album artwork, playback position, queue, and synchronized lyrics.

No additional configuration is required when using the default server settings.
Access these commands through the IDE Command Palette.
Command	Description
Loopin: Login	Authenticate with your Loopin account.
Loopin: Logout	Sign out and securely clear stored credentials.
Loopin: Reconnect WebSocket	Manually reconnect to the live playback stream.
Loopin: Play / Pause	Toggle playback state.
Loopin: Play	Resume playback.
Loopin: Pause	Pause playback.
Loopin: Next Track	Skip to the next track.
Loopin: Previous Track	Return to the previous track.
Loopin: Focus Sidebar Player & Lyrics	Open and focus the Loopin sidebar.
Loopin provides configurable settings to customize the connection and playback experience.
Setting	Description	Default
loopin.serverUrl	Base URL of the Loopin REST API.	https://loopin-api.vishnusajan71.workers.dev
loopin.wsUrl	WebSocket endpoint for live playback synchronization.	wss://loopin-api.vishnusajan71.workers.dev/ws/player/
loopin.statusBar.showControls	Show or hide playback controls in the Status Bar.	true
loopin.autoScrollLyrics	Automatically scroll to the currently active lyric.	true
Settings can be modified through the IDE Settings interface or directly in settings.json.
Loopin is a music streaming application focused on delivering a seamless listening experience across platforms.

The IDE extension extends that experience into your development workflow, allowing you to stay connected to your music while you code.

Listen. Code. Stay in Flow.

Web Player: https://loopin-api.vishnusajan71.workers.dev/

Developer: https://github.com/Vishnu0074
IDE Integration:https://github.com/BingVader
Found a bug, have a feature request, or want to contribute?

Please report issues and share suggestions through the project's GitHub repository.
https://github.com/Vishnu0074/Loopin_Dir

Contributions and feedback are welcome.