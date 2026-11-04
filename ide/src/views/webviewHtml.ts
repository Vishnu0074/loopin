import * as vscode from 'vscode';

export function getWebviewContent(webview?: vscode.Webview, logoUri?: string, nonce?: string): string {
  const cspMeta = webview && nonce
    ? `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src ${webview.cspSource} https: http: data:; style-src ${webview.cspSource} 'unsafe-inline'; script-src 'nonce-${nonce}';">`
    : '';

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  ${cspMeta}
  <title>Loopin</title>
  <style>
    :root {
      --loopin-primary: #ff2a6d;
      --loopin-primary-hover: #ff0f59;
      --loopin-accent: #ff4d79;
      --loopin-accent-glow: rgba(255, 42, 109, 0.45);
      --loopin-bg-dark: #09090b;
      --loopin-bg-card: rgba(20, 20, 26, 0.75);
      --loopin-bg-card-border: rgba(255, 42, 109, 0.16);
      --loopin-text-active: #ffffff;
      --loopin-text-dim: rgba(255, 255, 255, 0.38);
      --loopin-text-muted: rgba(255, 255, 255, 0.65);
    }

    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }

    body {
      font-family: var(--vscode-font-family, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif);
      font-size: var(--vscode-font-size, 13px);
      color: var(--vscode-foreground, #cccccc);
      background: var(--vscode-sideBar-background, #09090b);
      padding: 12px;
      overflow-x: hidden;
      display: flex;
      flex-direction: column;
      height: 100vh;
      user-select: none;
    }

    /* Scrollbars */
    ::-webkit-scrollbar {
      width: 4px;
    }
    ::-webkit-scrollbar-track {
      background: transparent;
    }
    ::-webkit-scrollbar-thumb {
      background: rgba(255, 42, 109, 0.25);
      border-radius: 4px;
    }
    ::-webkit-scrollbar-thumb:hover {
      background: rgba(255, 42, 109, 0.5);
    }

    /* Top Bar */
    .top-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding-bottom: 10px;
      border-bottom: 1px solid var(--loopin-bg-card-border);
      margin-bottom: 12px;
      flex-shrink: 0;
    }

    .brand {
      display: flex;
      align-items: center;
      min-height: 28px;
    }

    .brand-logo {
      display: flex;
      align-items: center;
      background: transparent;
      height: 28px;
    }

    .brand-logo-img {
      height: 24px;
      max-width: 125px;
      width: auto;
      object-fit: contain;
      display: block;
      filter: drop-shadow(0 2px 8px rgba(255, 42, 109, 0.35));
    }

    .brand-logo svg {
      width: 18px;
      height: 18px;
      fill: #ffffff;
    }

    .brand-name {
      font-weight: 700;
      font-size: 0.95rem;
      letter-spacing: 0.5px;
      background: linear-gradient(120deg, #ffffff 40%, #ff6384);
      -webkit-background-clip: text;
      -webkit-text-fill-color: transparent;
    }

    .status-badge {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 3px 8px;
      border-radius: 12px;
      font-size: 0.72rem;
      font-weight: 500;
      background: rgba(255, 255, 255, 0.05);
      border: 1px solid var(--loopin-bg-card-border);
      color: var(--loopin-text-muted);
    }

    .status-dot {
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: #6b7280;
    }

    .status-dot.connected {
      background: #10b981;
      box-shadow: 0 0 8px #10b981;
    }

    .status-dot.connecting {
      background: #f59e0b;
      box-shadow: 0 0 8px #f59e0b;
      animation: pulse 1.2s infinite;
    }

    .status-dot.unauthorized,
    .status-dot.error {
      background: #ff2a6d;
      box-shadow: 0 0 8px #ff2a6d;
    }

    @keyframes pulse {
      0%, 100% { opacity: 1; }
      50% { opacity: 0.4; }
    }

    .auth-actions {
      display: flex;
      align-items: center;
      gap: 6px;
    }

    .icon-btn {
      background: transparent;
      border: none;
      color: var(--loopin-text-muted);
      cursor: pointer;
      padding: 4px;
      border-radius: 4px;
      display: flex;
      align-items: center;
      justify-content: center;
      transition: all 0.2s;
    }

    .icon-btn:hover {
      color: #ffffff;
      background: rgba(255, 42, 109, 0.15);
    }

    .icon-btn svg {
      width: 14px;
      height: 14px;
      fill: currentColor;
    }

    /* Navigation Tabs */
    .tabs {
      display: flex;
      background: rgba(0, 0, 0, 0.4);
      border-radius: 8px;
      padding: 2px;
      margin-bottom: 12px;
      border: 1px solid var(--loopin-bg-card-border);
      flex-shrink: 0;
    }

    .tab-btn {
      flex: 1;
      padding: 6px 10px;
      background: transparent;
      border: none;
      color: var(--loopin-text-muted);
      font-size: 0.78rem;
      font-weight: 500;
      cursor: pointer;
      border-radius: 6px;
      transition: all 0.2s;
      text-align: center;
    }

    .tab-btn.active {
      background: rgba(255, 42, 109, 0.16);
      color: #ffffff;
      border: 1px solid rgba(255, 42, 109, 0.35);
      box-shadow: 0 2px 8px rgba(255, 42, 109, 0.25);
    }

    /* Player Card */
    .player-card {
      background: var(--loopin-bg-card);
      border: 1px solid var(--loopin-bg-card-border);
      border-radius: 12px;
      padding: 12px;
      margin-bottom: 12px;
      backdrop-filter: blur(12px);
      box-shadow: 0 8px 24px rgba(0, 0, 0, 0.4);
      flex-shrink: 0;
    }

    .track-info {
      display: flex;
      align-items: center;
      gap: 12px;
      margin-bottom: 12px;
    }

    .album-art {
      width: 52px;
      height: 52px;
      border-radius: 8px;
      background: linear-gradient(135deg, #1f1f23, #0d0d0f);
      border: 1px solid rgba(255, 42, 109, 0.2);
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
      flex-shrink: 0;
      box-shadow: 0 4px 12px rgba(0, 0, 0, 0.5);
      position: relative;
    }

    .album-art img {
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: none;
    }

    .album-art.has-image img {
      display: block;
    }

    .album-art.has-image svg {
      display: none;
    }

    .album-art svg {
      width: 24px;
      height: 24px;
      fill: rgba(255, 42, 109, 0.4);
    }

    .track-details {
      flex: 1;
      min-width: 0;
    }

    .track-title {
      font-weight: 600;
      font-size: 0.95rem;
      color: #ffffff;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      margin-bottom: 2px;
    }

    .track-artist {
      font-size: 0.8rem;
      color: var(--loopin-text-muted);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      margin-bottom: 2px;
    }

    .track-album {
      font-size: 0.72rem;
      color: var(--loopin-text-dim);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    /* Progress bar */
    .progress-section {
      margin-bottom: 10px;
    }

    .progress-bar-container {
      width: 100%;
      height: 6px;
      background: rgba(255, 255, 255, 0.08);
      border-radius: 3px;
      cursor: pointer;
      position: relative;
      overflow: hidden;
      transition: height 0.15s ease;
    }

    .progress-bar-container:hover {
      height: 8px;
    }

    .progress-bar-fill {
      height: 100%;
      width: 0%;
      background: linear-gradient(90deg, #ff2a6d, #ff5c8a);
      box-shadow: 0 0 10px rgba(255, 42, 109, 0.6);
      border-radius: 3px;
      transition: width 0.1s linear;
      position: relative;
    }

    .progress-times {
      display: flex;
      justify-content: space-between;
      font-size: 0.7rem;
      color: var(--loopin-text-dim);
      margin-top: 4px;
    }

    /* Playback Controls */
    .controls {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 16px;
    }

    .ctrl-btn {
      background: transparent;
      border: none;
      color: var(--loopin-text-muted);
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: center;
      border-radius: 50%;
      transition: all 0.2s;
    }

    .ctrl-btn:hover {
      color: #ff4d79;
      transform: scale(1.08);
    }

    .ctrl-btn:active {
      transform: scale(0.95);
    }

    .ctrl-btn.play-pause {
      width: 38px;
      height: 38px;
      background: linear-gradient(135deg, #ff2a6d, #d90429);
      color: #ffffff;
      box-shadow: 0 4px 16px rgba(255, 42, 109, 0.45);
    }

    .ctrl-btn.play-pause:hover {
      box-shadow: 0 6px 22px rgba(255, 42, 109, 0.75);
      transform: scale(1.06);
    }

    .ctrl-btn svg {
      width: 18px;
      height: 18px;
      fill: currentColor;
    }

    .ctrl-btn.play-pause svg {
      width: 18px;
      height: 18px;
      fill: #ffffff;
    }

    /* Tab Content Area */
    .tab-content {
      flex: 1;
      overflow-y: auto;
      position: relative;
      min-height: 0;
      border-radius: 10px;
    }

    /* Lyrics Container */
    #lyrics-view {
      display: flex;
      flex-direction: column;
      gap: 12px;
      padding: 16px 8px 32px 8px;
    }

    #lyrics-lines {
      display: flex;
      flex-direction: column;
      gap: 10px;
    }

    .lyric-line {
      font-size: 1.05rem;
      line-height: 1.5;
      font-weight: 500;
      color: var(--loopin-text-dim);
      padding: 8px 12px;
      border-radius: 8px;
      cursor: pointer;
      transition: color 280ms ease, font-size 280ms ease, font-weight 280ms ease, transform 280ms ease;
      transform-origin: left center;
      background: transparent;
      border: 0;
      text-shadow: none;
    }

    .lyric-line:hover {
      color: rgba(255, 255, 255, 0.8);
      background: transparent;
    }

    .lyric-line.active {
      font-size: 1.24rem;
      font-weight: 700;
      color: #ffffff;
      background: transparent;
      border: 0;
      text-shadow: none;
      transform: scale(1.015);
    }

    .lyric-line.passed {
      color: rgba(255, 255, 255, 0.28);
    }

    .empty-state {
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      text-align: center;
      padding: 40px 16px;
      color: var(--loopin-text-dim);
      gap: 12px;
    }

    .empty-state svg {
      width: 42px;
      height: 42px;
      fill: rgba(255, 42, 109, 0.25);
    }

    .empty-state-title {
      font-size: 0.95rem;
      font-weight: 600;
      color: var(--loopin-text-muted);
    }

    .empty-state-subtitle {
      font-size: 0.8rem;
      line-height: 1.4;
      max-width: 220px;
    }

    /* Queue Container */
    #queue-view {
      display: none;
      flex-direction: column;
      gap: 12px;
      padding: 10px 4px 18px;
    }

    #queue-list {
      display: flex;
      flex-direction: column;
      gap: 10px;
    }

    .queue-section-label {
      margin: 4px 2px 2px;
      color: var(--loopin-text-dim);
      font-size: 0.68rem;
      font-weight: 700;
      letter-spacing: 1.1px;
      text-transform: uppercase;
    }

    .queue-item {
      display: flex;
      align-items: center;
      gap: 10px;
      padding: 11px 10px;
      background: var(--loopin-bg-card);
      border: 1px solid var(--loopin-bg-card-border);
      border-radius: 9px;
      transition: border-color 0.2s ease, transform 0.2s ease;
    }

    .queue-item.current {
      border-color: rgba(255, 42, 109, 0.38);
      background: rgba(255, 42, 109, 0.055);
    }

    .queue-current-label {
      margin-left: auto;
      flex-shrink: 0;
      color: #ff6b94;
      font-size: 0.62rem;
      font-weight: 700;
      letter-spacing: 0.7px;
    }

    .queue-item:hover {
      background: rgba(255, 42, 109, 0.08);
      border-color: rgba(255, 42, 109, 0.3);
    }

    .queue-idx {
      font-size: 0.75rem;
      font-weight: 600;
      color: var(--loopin-primary);
      width: 18px;
      text-align: center;
    }

    .queue-details {
      flex: 1;
      min-width: 0;
    }

    .queue-title {
      font-size: 0.85rem;
      font-weight: 600;
      color: #ffffff;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    .queue-artist {
      font-size: 0.75rem;
      color: var(--loopin-text-muted);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    /* Login Form View */
    #login-view {
      display: none;
      flex-direction: column;
      justify-content: center;
      align-items: center;
      padding: 24px 16px;
      text-align: center;
    }

    .login-card {
      width: 100%;
      max-width: 300px;
      background: var(--loopin-bg-card);
      border: 1px solid var(--loopin-bg-card-border);
      border-radius: 12px;
      padding: 20px 16px;
      box-shadow: 0 8px 24px rgba(0, 0, 0, 0.5);
    }

    .login-logo-container {
      display: flex;
      justify-content: center;
      margin-bottom: 12px;
    }

    .login-logo-img {
      width: 52px;
      height: 52px;
      object-fit: contain;
      filter: drop-shadow(0 4px 12px rgba(255, 42, 109, 0.4));
    }

    .login-title {
      font-size: 1.1rem;
      font-weight: 700;
      color: #ffffff;
      margin-bottom: 6px;
    }

    .login-subtitle {
      font-size: 0.78rem;
      color: var(--loopin-text-muted);
      margin-bottom: 16px;
    }

    .form-group {
      display: flex;
      flex-direction: column;
      gap: 6px;
      margin-bottom: 12px;
      text-align: left;
    }

    .form-group label {
      font-size: 0.75rem;
      font-weight: 500;
      color: var(--loopin-text-muted);
    }

    .form-control {
      background: rgba(0, 0, 0, 0.5);
      border: 1px solid var(--loopin-bg-card-border);
      border-radius: 6px;
      padding: 8px 10px;
      color: #ffffff;
      font-family: inherit;
      font-size: 0.85rem;
      outline: none;
      transition: border-color 0.2s, box-shadow 0.2s;
    }

    .form-control:focus {
      border-color: #ff2a6d;
      box-shadow: 0 0 0 1px #ff2a6d;
    }

    .btn-submit {
      width: 100%;
      padding: 9px;
      border: none;
      border-radius: 6px;
      background: linear-gradient(135deg, #ff2a6d, #d90429);
      color: #ffffff;
      font-weight: 600;
      font-size: 0.85rem;
      cursor: pointer;
      margin-top: 6px;
      box-shadow: 0 4px 14px rgba(255, 42, 109, 0.4);
      transition: opacity 0.2s, transform 0.1s;
    }

    .btn-submit:hover {
      opacity: 0.92;
      transform: translateY(-1px);
    }

    .btn-submit:active {
      transform: translateY(0);
    }

    .btn-submit:disabled {
      opacity: 0.5;
      cursor: not-allowed;
    }

    .login-error {
      margin-top: 10px;
      font-size: 0.75rem;
      color: #ff2a6d;
      display: none;
    }
  </style>
</head>
<body>

  <!-- Top Bar -->
  <div class="top-bar">
    <div class="brand">
      <div class="brand-logo">
        ${logoUri ? `<img src="${logoUri}" alt="Loopin" class="brand-logo-img" />` : `<span class="brand-name">Loopin</span>`}
      </div>
    </div>

    <div class="auth-actions">
      <div class="status-badge" id="status-badge">
        <span class="status-dot" id="status-dot"></span>
        <span id="status-text">Connecting...</span>
      </div>
      <button class="icon-btn" id="btn-reconnect" title="Reconnect">
        <svg viewBox="0 0 24 24"><path d="M17.65 6.35C16.2 4.9 14.21 4 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08c-.82 2.33-3.04 4-5.65 4-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z"/></svg>
      </button>
      <button class="icon-btn" id="btn-auth" title="Account / Login">
        <svg id="auth-icon" viewBox="0 0 24 24"><path d="M12 12c2.21 0 4-1.79 4-4s-1.79-4-4-4-4 1.79-4 4 1.79 4 4 4zm0 2c-2.67 0-8 1.34-8 4v2h16v-2c0-2.66-5.33-4-8-4z"/></svg>
      </button>
    </div>
  </div>

  <!-- Tabs -->
  <div class="tabs" id="tabs-container">
    <button class="tab-btn active" data-tab="lyrics">Lyrics</button>
    <button class="tab-btn" data-tab="queue">Queue (<span id="queue-count">0</span>)</button>
  </div>

  <!-- Player Card -->
  <div class="player-card" id="player-card">
    <div class="track-info">
      <div class="album-art" id="album-art">
        <img id="album-art-img" src="" alt="Album Artwork" />
        <svg viewBox="0 0 24 24"><path d="M12 3v10.55c-.59-.34-1.27-.55-2-.55-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4V7h4V3h-6z"/></svg>
      </div>
      <div class="track-details">
        <div class="track-title" id="track-title">No song playing</div>
        <div class="track-artist" id="track-artist">Open Loopin app to sync</div>
        <div class="track-album" id="track-album"></div>
      </div>
    </div>

    <!-- Progress Bar -->
    <div class="progress-section">
      <div class="progress-bar-container" id="progress-container">
        <div class="progress-bar-fill" id="progress-fill"></div>
      </div>
      <div class="progress-times">
        <span id="time-current">0:00</span>
        <span id="time-total">0:00</span>
      </div>
    </div>

    <!-- Controls -->
    <div class="controls">
      <button class="ctrl-btn" id="btn-prev" title="Previous">
        <svg viewBox="0 0 24 24"><path d="M6 6h2v12H6zm3.5 6l8.5 6V6z"/></svg>
      </button>
      <button class="ctrl-btn play-pause" id="btn-play-pause" title="Play/Pause">
        <svg id="play-pause-icon" viewBox="0 0 24 24"><path d="M8 5v14l11-7z"/></svg>
      </button>
      <button class="ctrl-btn" id="btn-next" title="Next">
        <svg viewBox="0 0 24 24"><path d="M6 18l8.5-6L6 6v12zM16 6v12h2V6h-2z"/></svg>
      </button>
    </div>
  </div>

  <!-- Tab Content -->
  <div class="tab-content">
    <!-- Lyrics View -->
    <div id="lyrics-view">
      <div class="empty-state" id="lyrics-empty">
        <svg viewBox="0 0 24 24"><path d="M12 3v10.55c-.59-.34-1.27-.55-2-.55-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4V7h4V3h-6z"/></svg>
        <div class="empty-state-title">No Lyrics Available</div>
        <div class="empty-state-subtitle">Start playback in the Loopin app to follow synced LRC lyrics in real-time.</div>
      </div>
      <div id="lyrics-lines" style="display: none;"></div>
    </div>

    <!-- Queue View -->
    <div id="queue-view">
      <div class="empty-state" id="queue-empty">
        <svg viewBox="0 0 24 24"><path d="M4 10h12v2H4zm0-4h12v2H4zm0 8h8v2H4zm10 0v6l5-3-5-3z"/></svg>
        <div class="empty-state-title">Queue is Empty</div>
        <div class="empty-state-subtitle">Upcoming tracks queued in your Loopin app will appear here.</div>
      </div>
      <div id="queue-list"></div>
    </div>

    <!-- Login View -->
    <div id="login-view">
      <div class="login-card">
        ${logoUri ? `<div class="login-logo-container"><img src="${logoUri}" alt="Loopin Logo" class="login-logo-img" /></div>` : ''}
        <div class="login-title">Sign in to Loopin</div>
        <div class="login-subtitle">Connect your VS Code extension to your live Loopin player</div>
        
        <form id="login-form">
          <div class="form-group">
            <label for="input-username">Username or Email</label>
            <input type="text" id="input-username" class="form-control" required placeholder="user@example.com" />
          </div>
          <div class="form-group">
            <label for="input-password">Password</label>
            <input type="password" id="input-password" class="form-control" required placeholder="••••••••" />
          </div>
          <button type="submit" class="btn-submit" id="btn-login-submit">Sign In</button>
        </form>
        <div class="login-error" id="login-error"></div>
      </div>
    </div>
  </div>

  <script ${nonce ? `nonce="${nonce}"` : ''}>
    const vscode = acquireVsCodeApi();

    // State
    let currentTab = 'lyrics';
    let currentState = {
      track: null,
      position_ms: 0,
      duration_ms: 0,
      playing: false,
      queue: [],
      lyrics: null
    };
    let parsedLyrics = [];
    let activeLineIdx = -1;
    let isAuthenticated = false;
    let currentStatus = 'disconnected';

    // Elements
    const statusBadge = document.getElementById('status-badge');
    const statusDot = document.getElementById('status-dot');
    const statusText = document.getElementById('status-text');
    const btnReconnect = document.getElementById('btn-reconnect');
    const btnAuth = document.getElementById('btn-auth');
    const tabsContainer = document.getElementById('tabs-container');
    const tabBtns = document.querySelectorAll('.tab-btn');
    const lyricsView = document.getElementById('lyrics-view');
    const queueView = document.getElementById('queue-view');
    const loginView = document.getElementById('login-view');
    const lyricsEmpty = document.getElementById('lyrics-empty');
    const lyricsLines = document.getElementById('lyrics-lines');
    const queueEmpty = document.getElementById('queue-empty');
    const queueList = document.getElementById('queue-list');
    const queueCount = document.getElementById('queue-count');

    const albumArt = document.getElementById('album-art');
    const albumArtImg = document.getElementById('album-art-img');
    const trackTitle = document.getElementById('track-title');
    const trackArtist = document.getElementById('track-artist');
    const trackAlbum = document.getElementById('track-album');
    const progressContainer = document.getElementById('progress-container');
    const progressFill = document.getElementById('progress-fill');
    const timeCurrent = document.getElementById('time-current');
    const timeTotal = document.getElementById('time-total');

    const btnPrev = document.getElementById('btn-prev');
    const btnPlayPause = document.getElementById('btn-play-pause');
    const playPauseIcon = document.getElementById('play-pause-icon');
    const btnNext = document.getElementById('btn-next');

    const loginForm = document.getElementById('login-form');
    const inputUsername = document.getElementById('input-username');
    const inputPassword = document.getElementById('input-password');
    const btnLoginSubmit = document.getElementById('btn-login-submit');
    const loginError = document.getElementById('login-error');

    // Tab Switching
    tabBtns.forEach(btn => {
      btn.addEventListener('click', () => {
        const tab = btn.dataset.tab;
        switchTab(tab);
      });
    });

    function switchTab(tab) {
      currentTab = tab;
      tabBtns.forEach(b => {
        b.classList.toggle('active', b.dataset.tab === tab);
      });

      if (tab === 'lyrics') {
        lyricsView.style.display = 'flex';
        queueView.style.display = 'none';
        loginView.style.display = 'none';
      } else if (tab === 'queue') {
        lyricsView.style.display = 'none';
        queueView.style.display = 'flex';
        loginView.style.display = 'none';
      } else if (tab === 'login') {
        lyricsView.style.display = 'none';
        queueView.style.display = 'none';
        loginView.style.display = 'flex';
      }
    }

    // Playback Controls
    btnPlayPause.addEventListener('click', () => {
      vscode.postMessage({ command: 'togglePlay' });
    });

    btnPrev.addEventListener('click', () => {
      vscode.postMessage({ command: 'previous' });
    });

    btnNext.addEventListener('click', () => {
      vscode.postMessage({ command: 'next' });
    });

    btnReconnect.addEventListener('click', () => {
      vscode.postMessage({ command: 'reconnect' });
    });

    btnAuth.addEventListener('click', () => {
      if (isAuthenticated) {
        vscode.postMessage({ command: 'requestLogout' });
      } else {
        switchTab('login');
      }
    });

    // Seek Click
    progressContainer.addEventListener('click', (e) => {
      if (!currentState.duration_ms) return;
      const rect = progressContainer.getBoundingClientRect();
      const clickX = e.clientX - rect.left;
      const ratio = Math.max(0, Math.min(1, clickX / rect.width));
      const seekMs = Math.round(ratio * currentState.duration_ms);
      vscode.postMessage({ command: 'seek', position_ms: seekMs });
    });

    // Login Form Submit
    loginForm.addEventListener('submit', (e) => {
      e.preventDefault();
      const username = inputUsername.value.trim();
      const password = inputPassword.value;
      if (!username || !password) return;

      btnLoginSubmit.disabled = true;
      btnLoginSubmit.innerText = 'Signing in...';
      loginError.style.display = 'none';

      vscode.postMessage({
        command: 'login',
        username,
        password
      });
    });

    // Format mm:ss
    function formatTime(ms) {
      if (isNaN(ms) || ms < 0) return '0:00';
      const totalSec = Math.floor(ms / 1000);
      const min = Math.floor(totalSec / 60);
      const sec = totalSec % 60;
      return min + ':' + (sec < 10 ? '0' : '') + sec;
    }

    // Update Player View
    function renderPlayer(state) {
      currentState = state;
      if (state.track) {
        trackTitle.innerText = state.track.title || 'Unknown Title';
        trackArtist.innerText = state.track.artist || 'Unknown Artist';
        trackAlbum.innerText = state.track.album || '';

        if (state.track.image_url) {
          albumArtImg.src = state.track.image_url;
          albumArt.classList.add('has-image');
        } else {
          albumArt.classList.remove('has-image');
          albumArtImg.src = '';
        }
      } else {
        trackTitle.innerText = 'No song playing';
        trackArtist.innerText = 'Open Loopin app to sync';
        trackAlbum.innerText = '';
        albumArt.classList.remove('has-image');
        albumArtImg.src = '';
      }

      // Play/Pause icon
      if (state.playing) {
        playPauseIcon.innerHTML = '<path d="M6 19h4V5H6v14zm8-14v14h4V5h-4z"/>';
      } else {
        playPauseIcon.innerHTML = '<path d="M8 5v14l11-7z"/>';
      }

      updateProgress(state.position_ms, state.duration_ms);
      renderQueue(state.queue || []);
    }

    function updateProgress(posMs, durMs) {
      timeCurrent.innerText = formatTime(posMs);
      timeTotal.innerText = formatTime(durMs);

      if (durMs > 0) {
        const pct = Math.min(100, Math.max(0, (posMs / durMs) * 100));
        progressFill.style.width = pct + '%';
      } else {
        progressFill.style.width = '0%';
      }
    }

    // Render Lyrics
    function renderLyrics(lines) {
      parsedLyrics = lines || [];
      // The DOM is rebuilt on each state update, so re-apply the active class
      // even when playback is still within the same lyric line.
      activeLineIdx = -1;
      lyricsLines.innerHTML = '';

      if (!parsedLyrics || parsedLyrics.length === 0) {
        lyricsEmpty.style.display = 'flex';
        lyricsLines.style.display = 'none';
        return;
      }

      lyricsEmpty.style.display = 'none';
      lyricsLines.style.display = 'flex';

      parsedLyrics.forEach((line, idx) => {
        const div = document.createElement('div');
        div.className = 'lyric-line';
        div.id = 'lyric-line-' + idx;
        div.innerText = line.text;

        if (line.timeMs >= 0) {
          div.title = formatTime(line.timeMs);
          div.addEventListener('click', () => {
            vscode.postMessage({ command: 'seek', position_ms: line.timeMs });
          });
        }

        lyricsLines.appendChild(div);
      });
    }

    function highlightLyricIndex(idx) {
      if (idx === activeLineIdx) return;
      activeLineIdx = idx;

      const lineEls = lyricsLines.querySelectorAll('.lyric-line');
      lineEls.forEach((el, i) => {
        if (i === idx) {
          el.classList.add('active');
          el.classList.remove('passed');
          el.scrollIntoView({ behavior: 'smooth', block: 'center' });
        } else if (i < idx) {
          el.classList.remove('active');
          el.classList.add('passed');
        } else {
          el.classList.remove('active');
          el.classList.remove('passed');
        }
      });
    }

    // Render Queue
    function renderQueue(queue) {
      const upcoming = Array.isArray(queue) ? queue : [];
      const currentTrack = currentState.track;
      const sameTrack = (a, b) => a && b && String(a.id) === String(b.id);
      // Queue payloads may include the active track or only upcoming tracks.
      // Normalize both payload shapes and avoid showing the current track twice.
      const upcomingWithoutCurrent = currentTrack
        ? upcoming.filter(item => !sameTrack(item, currentTrack))
        : upcoming;
      const displayCount = upcomingWithoutCurrent.length + (currentTrack ? 1 : 0);
      queueCount.innerText = displayCount;
      queueList.innerHTML = '';

      if (!currentTrack && upcomingWithoutCurrent.length === 0) {
        queueEmpty.style.display = 'flex';
        queueList.style.display = 'none';
        return;
      }

      queueEmpty.style.display = 'none';
      queueList.style.display = 'flex';

      if (currentTrack) {
        const currentLabel = document.createElement('div');
        currentLabel.className = 'queue-section-label';
        currentLabel.innerText = 'Now playing';
        queueList.appendChild(currentLabel);

        const currentItem = document.createElement('div');
        currentItem.className = 'queue-item current';
        currentItem.innerHTML =
          '<div class="queue-idx">♫</div>' +
          '<div class="queue-details">' +
            '<div class="queue-title">' + escapeHtml(currentTrack.title || 'Untitled') + '</div>' +
            '<div class="queue-artist">' + escapeHtml(currentTrack.artist || 'Unknown Artist') + '</div>' +
          '</div>' +
          '<div class="queue-current-label">PLAYING</div>';
        queueList.appendChild(currentItem);
      }

      if (upcomingWithoutCurrent.length > 0) {
        const upcomingLabel = document.createElement('div');
        upcomingLabel.className = 'queue-section-label';
        upcomingLabel.innerText = 'Up next';
        queueList.appendChild(upcomingLabel);
      }

      upcomingWithoutCurrent.forEach((item, idx) => {
        const div = document.createElement('div');
        div.className = 'queue-item';
        div.innerHTML =
          '<div class="queue-idx">' + (idx + 1) + '</div>' +
          '<div class="queue-details">' +
            '<div class="queue-title">' + escapeHtml(item.title || 'Untitled') + '</div>' +
            '<div class="queue-artist">' + escapeHtml(item.artist || 'Unknown Artist') + '</div>' +
          '</div>';
        queueList.appendChild(div);
      });
    }

    function escapeHtml(str) {
      return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;');
    }

    // Status updates
    function setConnectionStatus(status) {
      currentStatus = status;
      statusDot.className = 'status-dot ' + status;
      if (status === 'connected') {
        statusText.innerText = 'Live';
      } else if (status === 'connecting') {
        statusText.innerText = 'Connecting...';
      } else if (status === 'unauthorized') {
        statusText.innerText = 'Auth Required';
        if (currentTab !== 'login') {
          switchTab('login');
        }
      } else if (status === 'error') {
        statusText.innerText = 'Error';
      } else {
        statusText.innerText = 'Offline';
      }
    }

    function setAuthStatus(authed, username) {
      isAuthenticated = authed;
      if (authed) {
        btnAuth.title = 'Logged in as ' + (username || 'User') + ' (Click to Log out)';
        if (currentTab === 'login') {
          switchTab('lyrics');
        }
      } else {
        btnAuth.title = 'Sign in to Loopin';
      }
    }

    // Messages from extension
    window.addEventListener('message', (event) => {
      const msg = event.data;
      if (!msg) return;

      switch (msg.type) {
        case 'state':
          renderPlayer(msg.state);
          renderLyrics(msg.parsedLyrics);
          highlightLyricIndex(msg.activeLyricIndex);
          break;

        case 'tick':
          currentState.position_ms = msg.position_ms;
          updateProgress(msg.position_ms, currentState.duration_ms);
          highlightLyricIndex(msg.activeLyricIndex);
          break;

        case 'status':
          setConnectionStatus(msg.status);
          break;

        case 'auth':
          setAuthStatus(msg.isAuthenticated, msg.username);
          break;

        case 'loginResult':
          btnLoginSubmit.disabled = false;
          btnLoginSubmit.innerText = 'Sign In';
          if (msg.success) {
            loginError.style.display = 'none';
            inputPassword.value = '';
            switchTab('lyrics');
          } else {
            loginError.innerText = msg.error || 'Authentication failed';
            loginError.style.display = 'block';
          }
          break;
      }
    });

    // Notify extension ready
    vscode.postMessage({ command: 'ready' });
  </script>
</body>
</html>`;
}
