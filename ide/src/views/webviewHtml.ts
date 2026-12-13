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
      position: relative;
    }

    .twinkle-canvas {
      position: fixed;
      top: 0;
      left: 0;
      width: 100%;
      height: 100%;
      pointer-events: none;
      z-index: 0;
      opacity: 0.85;
      transition: opacity 0.5s ease;
    }

    .ambient-glow {
      position: fixed;
      top: -25%;
      left: -25%;
      width: 150%;
      height: 150%;
      pointer-events: none;
      z-index: 0;
      background: radial-gradient(circle at 50% 20%, var(--loopin-accent-glow) 0%, rgba(9, 9, 11, 0) 70%);
      opacity: 0.45;
      filter: blur(45px);
      transition: background 1.2s cubic-bezier(0.4, 0, 0.2, 1), opacity 0.8s ease;
      animation: ambientBreathe 5s ease-in-out infinite alternate;
    }

    body.playing .ambient-glow {
      opacity: 0.8;
      animation-duration: 2.8s;
    }

    @keyframes ambientBreathe {
      0% {
        transform: scale(0.95) translate3d(0, 0, 0);
        opacity: 0.4;
      }
      50% {
        transform: scale(1.06) translate3d(0, -8px, 0);
        opacity: 0.75;
      }
      100% {
        transform: scale(0.98) translate3d(0, 6px, 0);
        opacity: 0.45;
      }
    }

    .top-bar, .tabs, .player-card, .tab-content, #login-view {
      position: relative;
      z-index: 1;
    }

    body.playing .player-card {
      box-shadow: 0 8px 30px rgba(0, 0, 0, 0.5), 0 0 24px var(--loopin-accent-glow);
    }

    body.playing .album-art {
      box-shadow: 0 4px 20px var(--loopin-accent-glow);
      animation: artBeat 2.4s ease-in-out infinite alternate;
    }

    @keyframes artBeat {
      0% { transform: scale(1); }
      50% { transform: scale(1.03); }
      100% { transform: scale(1); }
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

    .icon-btn.active {
      color: var(--loopin-primary);
      background: rgba(255, 42, 109, 0.16);
    }

    .icon-btn svg {
      width: 14px;
      height: 14px;
      fill: currentColor;
    }

    /* Compact Theme Intensity Bar */
    .theme-bar {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 5px 10px;
      margin-bottom: 10px;
      border-radius: 8px;
      background: var(--loopin-bg-card);
      border: 1px solid var(--loopin-bg-card-border);
      font-size: 0.7rem;
      color: var(--loopin-text-muted);
      flex-shrink: 0;
    }

    .theme-bar.disabled {
      opacity: 0.45;
    }

    .theme-bar-label {
      white-space: nowrap;
      font-weight: 600;
    }

    .theme-slider {
      flex: 1;
      accent-color: var(--loopin-primary);
      cursor: pointer;
      height: 4px;
    }

    .theme-val {
      min-width: 34px;
      text-align: right;
      font-variant-numeric: tabular-nums;
      color: #ffffff;
      font-weight: 600;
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
      cursor: ew-resize;
      position: relative;
      overflow: hidden;
      touch-action: none;
      user-select: none;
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

    .ctrl-btn.like-btn {
      width: 28px;
      height: 28px;
      color: var(--loopin-text-muted);
    }

    .ctrl-btn.like-btn.liked {
      color: #ff2a6d;
      filter: drop-shadow(0 0 6px rgba(255, 42, 109, 0.55));
    }

    .ctrl-btn.like-btn:disabled {
      opacity: 0.35;
      cursor: default;
      transform: none;
    }

    .ctrl-btn.repeat-btn {
      width: 28px;
      height: 28px;
      color: var(--loopin-text-muted);
    }

    .ctrl-btn.repeat-btn.active {
      color: var(--loopin-primary);
      background: rgba(255, 42, 109, 0.14);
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
      transition: color 140ms ease, font-size 140ms ease, font-weight 140ms ease, transform 140ms ease;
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

    .queue-item.draggable {
      cursor: grab;
    }

    .queue-item.dragging {
      opacity: 0.45;
      cursor: grabbing;
    }

    .queue-item.drag-over {
      border-color: var(--loopin-primary);
      box-shadow: 0 0 0 1px var(--loopin-primary);
    }

    .queue-drag-handle {
      color: var(--loopin-text-dim);
      font-size: 0.85rem;
      line-height: 1;
      cursor: grab;
      user-select: none;
      padding: 0 2px;
    }

    .queue-play-btn {
      background: rgba(255, 42, 109, 0.12);
      border: 1px solid rgba(255, 42, 109, 0.3);
      color: #ff6b94;
      border-radius: 6px;
      width: 24px;
      height: 24px;
      display: flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      flex-shrink: 0;
      font-size: 0.68rem;
      transition: background 0.15s ease, transform 0.15s ease;
    }

    .queue-play-btn:hover {
      background: rgba(255, 42, 109, 0.28);
      color: #ffffff;
      transform: scale(1.06);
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

    /* Song Search */
    #search-view { display: none; flex-direction: column; gap: 10px; padding: 10px 4px 18px; }
    .search-form { display: flex; gap: 7px; }
    .search-input { flex: 1; min-width: 0; background: rgba(0,0,0,.42); border: 1px solid var(--loopin-bg-card-border); border-radius: 8px; padding: 9px 10px; color: #fff; font: inherit; outline: none; }
    .search-input:focus { border-color: var(--loopin-primary); box-shadow: 0 0 0 1px var(--loopin-primary); }
    .search-submit { border: 0; border-radius: 8px; padding: 0 12px; background: linear-gradient(135deg,#ff2a6d,#d90429); color: #fff; font-weight: 700; cursor: pointer; }
    .search-submit:disabled { opacity: .5; cursor: wait; }
    #search-status { color: var(--loopin-text-dim); font-size: .72rem; min-height: 16px; }
    #search-results { display: flex; flex-direction: column; gap: 8px; }
    .search-result { display: flex; align-items: center; gap: 9px; padding: 8px; border: 1px solid var(--loopin-bg-card-border); border-radius: 9px; background: var(--loopin-bg-card); }
    .search-result-art { width: 42px; height: 42px; border-radius: 6px; object-fit: cover; flex-shrink: 0; background: #19151d; }
    .search-result-info { flex: 1; min-width: 0; }
    .search-result-title { color: #fff; font-size: .8rem; font-weight: 650; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .search-result-artist { color: var(--loopin-text-muted); font-size: .7rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .search-actions { display: flex; gap: 5px; flex-shrink: 0; }
    .search-play { border: 1px solid rgba(255,42,109,.35); border-radius: 7px; padding: 6px 9px; color: #ff6b94; background: rgba(255,42,109,.1); cursor: pointer; font-size: .72rem; font-weight: 700; }
    .search-play:hover { background: rgba(255,42,109,.22); }
    .search-play:disabled { opacity: 0.55; cursor: wait; }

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

  <div id="ambient-glow" class="ambient-glow"></div>
  <canvas id="twinkle-canvas" class="twinkle-canvas"></canvas>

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
      <button class="icon-btn" id="btn-theme-toggle" title="Song Background Theme: OFF (Click to turn on)">
        <svg viewBox="0 0 24 24"><path d="M12 3a9 9 0 0 0 0 18c.83 0 1.5-.67 1.5-1.5 0-.39-.15-.74-.39-1.01-.23-.26-.38-.61-.38-.99 0-.83.67-1.5 1.5-1.5H16c2.76 0 5-2.24 5-5 0-4.42-4.03-8-9-8zm-5.5 9c-.83 0-1.5-.67-1.5-1.5S5.67 9 6.5 9 8 9.67 8 10.5 7.33 12 6.5 12zm3-4C8.67 8 8 7.33 8 6.5S8.67 5 9.5 5s1.5.67 1.5 1.5S10.33 8 9.5 8zm5 0c-.83 0-1.5-.67-1.5-1.5S13.67 5 14.5 5s1.5.67 1.5 1.5S15.33 8 14.5 8zm3 4c-.83 0-1.5-.67-1.5-1.5S16.67 9 17.5 9s1.5.67 1.5 1.5-.67 1.5-1.5 1.5z"/></svg>
      </button>
      <button class="icon-btn" id="btn-reconnect" title="Reconnect">
        <svg viewBox="0 0 24 24"><path d="M17.65 6.35C16.2 4.9 14.21 4 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08c-.82 2.33-3.04 4-5.65 4-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z"/></svg>
      </button>
      <button class="icon-btn" id="btn-auth" title="Account / Login">
        <svg id="auth-icon" viewBox="0 0 24 24"><path d="M12 12c2.21 0 4-1.79 4-4s-1.79-4-4-4-4 1.79-4 4 1.79 4 4 4zm0 2c-2.67 0-8 1.34-8 4v2h16v-2c0-2.66-5.33-4-8-4z"/></svg>
      </button>
    </div>
  </div>

  <!-- Theme Intensity Bar -->
  <div class="theme-bar disabled" id="theme-intensity-bar">
    <span class="theme-bar-label">Theme</span>
    <input type="range" id="theme-intensity-slider" class="theme-slider" min="0" max="200" step="5" value="40" disabled title="Adjust song background theme intensity" />
    <span class="theme-val" id="theme-intensity-val">40%</span>
  </div>

  <!-- Tabs -->
  <div class="tabs" id="tabs-container">
    <button class="tab-btn active" data-tab="lyrics">Lyrics</button>
    <button class="tab-btn" data-tab="queue">Queue (<span id="queue-count">0</span>)</button>
    <button class="tab-btn" data-tab="search">Search</button>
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
      <button class="ctrl-btn repeat-btn" id="btn-repeat" title="Repeat Song: OFF">
        <svg viewBox="0 0 24 24"><path d="M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4zm-4-2V9h-1l-2 1v1h1.5v4H13z"/></svg>
      </button>
      <button class="ctrl-btn" id="btn-prev" title="Previous">
        <svg viewBox="0 0 24 24"><path d="M6 6h2v12H6zm3.5 6l8.5 6V6z"/></svg>
      </button>
      <button class="ctrl-btn play-pause" id="btn-play-pause" title="Play/Pause">
        <svg id="play-pause-icon" viewBox="0 0 24 24"><path d="M8 5v14l11-7z"/></svg>
      </button>
      <button class="ctrl-btn" id="btn-next" title="Next">
        <svg viewBox="0 0 24 24"><path d="M6 18l8.5-6L6 6v12zM16 6v12h2V6h-2z"/></svg>
      </button>
      <button class="ctrl-btn like-btn" id="btn-like" title="Like Song" disabled>
        <svg id="like-icon" viewBox="0 0 24 24"><path d="M16.5 3c-1.74 0-3.41.81-4.5 2.09C10.91 3.81 9.24 3 7.5 3 4.42 3 2 5.42 2 8.5c0 3.78 3.4 6.86 8.55 11.54L12 21.35l1.45-1.32C18.6 15.36 22 12.28 22 8.5 22 5.42 19.58 3 16.5 3zm-4.4 15.55-.1.1-.1-.1C7.14 14.24 4 11.39 4 8.5 4 6.5 5.5 5 7.5 5c1.54 0 3.04.99 3.57 2.36h1.87C13.46 5.99 14.96 5 16.5 5c2 0 3.5 1.5 3.5 3.5 0 2.89-3.14 5.74-7.9 10.05z"/></svg>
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

    <!-- Search View -->
    <div id="search-view">
      <form id="search-form" class="search-form">
        <input id="search-input" class="search-input" type="search" placeholder="Search songs, artists…" autocomplete="off" />
        <button id="search-submit" class="search-submit" type="submit">Search</button>
      </form>
      <div id="search-status">Find a song and play it on your Loopin device.</div>
      <div id="search-results"></div>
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
    let themeEnabled = false;
    let themeIntensity = 0.4;
    let repeatOne = false;
    let likedSongIds = new Set();
    let lastLyricsSignature = '';
    const pendingSearchButtons = new Map();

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
    const searchView = document.getElementById('search-view');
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

    const btnRepeat = document.getElementById('btn-repeat');
    const btnPrev = document.getElementById('btn-prev');
    const btnPlayPause = document.getElementById('btn-play-pause');
    const playPauseIcon = document.getElementById('play-pause-icon');
    const btnNext = document.getElementById('btn-next');
    const btnLike = document.getElementById('btn-like');
    const likeIcon = document.getElementById('like-icon');
    const btnThemeToggle = document.getElementById('btn-theme-toggle');
    const themeIntensityBar = document.getElementById('theme-intensity-bar');
    const themeIntensitySlider = document.getElementById('theme-intensity-slider');
    const themeIntensityVal = document.getElementById('theme-intensity-val');

    const searchForm = document.getElementById('search-form');
    const searchInput = document.getElementById('search-input');
    const searchSubmit = document.getElementById('search-submit');
    const searchStatus = document.getElementById('search-status');
    const searchResults = document.getElementById('search-results');
    let isSeeking = false;
    let pendingSeekMs = 0;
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
        searchView.style.display = 'none';
      } else if (tab === 'queue') {
        lyricsView.style.display = 'none';
        queueView.style.display = 'flex';
        loginView.style.display = 'none';
        searchView.style.display = 'none';
      } else if (tab === 'search') {
        lyricsView.style.display = 'none';
        queueView.style.display = 'none';
        loginView.style.display = 'none';
        searchView.style.display = 'flex';
        searchInput.focus();
      } else if (tab === 'login') {
        lyricsView.style.display = 'none';
        queueView.style.display = 'none';
        searchView.style.display = 'none';
        loginView.style.display = 'flex';
      }
    }

    // Playback Controls
    btnPlayPause.addEventListener('click', () => {
      vscode.postMessage({ command: 'togglePlay' });
    });

    btnRepeat.addEventListener('click', () => {
      repeatOne = !repeatOne;
      updateRepeatButton();
      vscode.postMessage({ command: 'toggleRepeat' });
    });

    btnPrev.addEventListener('click', () => {
      vscode.postMessage({ command: 'previous' });
    });

    btnNext.addEventListener('click', () => {
      vscode.postMessage({ command: 'next' });
    });

    btnLike.addEventListener('click', () => {
      if (!currentState.track || !isAuthenticated) return;
      const trackId = String(currentState.track.id);
      const nextLiked = !likedSongIds.has(trackId);
      if (nextLiked) {
        likedSongIds.add(trackId);
      } else {
        likedSongIds.delete(trackId);
      }
      updateLikeButton();
      vscode.postMessage({ command: 'toggleLike', track: currentState.track });
    });

    btnThemeToggle.addEventListener('click', () => {
      themeEnabled = !themeEnabled;
      applyThemeUiState();
      vscode.postMessage({ command: 'toggleTheme', enabled: themeEnabled });
    });

    themeIntensitySlider.addEventListener('input', () => {
      const pct = parseInt(themeIntensitySlider.value, 10) || 0;
      themeIntensity = pct / 100;
      themeIntensityVal.innerText = pct + '%';
      applyThemeUiState();
      vscode.postMessage({ command: 'setThemeIntensity', intensity: themeIntensity });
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

    // Scrubbable playback seeker. Preview locally while dragging and commit
    // one seek command on release to avoid flooding the WebSocket.
    function previewSeek(clientX) {
      if (!currentState.duration_ms) return;
      const rect = progressContainer.getBoundingClientRect();
      const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
      pendingSeekMs = Math.round(ratio * currentState.duration_ms);
      updateProgress(pendingSeekMs, currentState.duration_ms, true);
    }
    progressContainer.addEventListener('pointerdown', (event) => {
      if (!currentState.duration_ms) return;
      isSeeking = true;
      progressContainer.setPointerCapture(event.pointerId);
      previewSeek(event.clientX);
    });
    progressContainer.addEventListener('pointermove', (event) => {
      if (isSeeking) previewSeek(event.clientX);
    });
    progressContainer.addEventListener('pointerup', (event) => {
      if (!isSeeking) return;
      previewSeek(event.clientX);
      isSeeking = false;
      vscode.postMessage({ command: 'seek', position_ms: pendingSeekMs });
    });
    progressContainer.addEventListener('pointercancel', () => { isSeeking = false; });

    searchForm.addEventListener('submit', (event) => {
      event.preventDefault();
      const query = searchInput.value.trim();
      if (!query) return;
      searchSubmit.disabled = true;
      searchStatus.innerText = 'Searching…';
      searchResults.innerHTML = '';
      vscode.postMessage({ command: 'searchSongs', query });
    });

    function renderSearchResults(results) {
      searchResults.innerHTML = '';
      if (!Array.isArray(results) || results.length === 0) return;
      results.forEach((song) => {
        const row = document.createElement('div');
        row.className = 'search-result';
        if (song.image_url) {
          const art = document.createElement('img');
          art.className = 'search-result-art';
          art.src = song.image_url;
          art.alt = '';
          row.appendChild(art);
        }
        const info = document.createElement('div');
        info.className = 'search-result-info';
        const title = document.createElement('div');
        title.className = 'search-result-title';
        title.textContent = song.title || 'Untitled';
        const artist = document.createElement('div');
        artist.className = 'search-result-artist';
        artist.textContent = song.artist || 'Unknown Artist';
        info.appendChild(title);
        info.appendChild(artist);
        row.appendChild(info);
        const actions = document.createElement('div');
        actions.className = 'search-actions';
        const trackPayload = {
          id: String(song.id),
          title: song.title || 'Untitled',
          artist: song.artist || 'Unknown Artist',
          album: song.album || '',
          image_url: song.image_url || '',
          duration: song.duration || 0,
          language: song.language || '',
          genre: song.genre || '',
          tempo: song.tempo || ''
        };
        const queueBtn = document.createElement('button');
        queueBtn.className = 'search-play';
        queueBtn.type = 'button';
        queueBtn.textContent = '+ Queue';
        queueBtn.addEventListener('click', () => {
          queueBtn.disabled = true;
          queueBtn.textContent = 'Adding…';
          pendingSearchButtons.set('queue:' + trackPayload.id, { btn: queueBtn, label: '+ Queue' });
          vscode.postMessage({ command: 'appendTrack', track: trackPayload });
        });
        const play = document.createElement('button');
        play.className = 'search-play';
        play.type = 'button';
        play.textContent = '▶ Play';
        play.addEventListener('click', () => {
          play.disabled = true;
          play.textContent = 'Sending…';
          pendingSearchButtons.set('play:' + trackPayload.id, { btn: play, label: '▶ Play' });
          vscode.postMessage({ command: 'playTrack', track: trackPayload });
        });
        actions.appendChild(queueBtn);
        actions.appendChild(play);
        row.appendChild(actions);
        searchResults.appendChild(row);
      });
    }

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

    // ==========================================
    // Ambient Illumination & Beat Twinkle Engine
    // ==========================================
    const twinkleCanvas = document.getElementById('twinkle-canvas');
    const twinkleCtx = twinkleCanvas ? twinkleCanvas.getContext('2d') : null;
    let canvasW = 0, canvasH = 0;
    let particles = [];
    let isTrackPlaying = false;
    let beatPulseIntensity = 0;
    let themeR = 255, themeG = 42, themeB = 109;
    let currentTrackKey = '';

    function resizeTwinkleCanvas() {
      if (!twinkleCanvas) return;
      canvasW = twinkleCanvas.width = window.innerWidth;
      canvasH = twinkleCanvas.height = window.innerHeight;
      initTwinkleParticles();
    }

    function initTwinkleParticles() {
      particles = [];
      const count = Math.min(72, Math.max(32, Math.floor((canvasW * canvasH) / 9000)));
      for (let i = 0; i < count; i++) {
        particles.push({
          x: Math.random() * canvasW,
          y: Math.random() * canvasH,
          baseRadius: Math.random() * 1.8 + 0.8,
          baseAlpha: Math.random() * 0.6 + 0.28,
          speed: Math.random() * 0.035 + 0.018,
          phase: Math.random() * Math.PI * 2,
          vx: (Math.random() - 0.5) * 0.25,
          vy: (Math.random() - 0.5) * 0.25 - 0.09
        });
      }
    }

    window.addEventListener('resize', resizeTwinkleCanvas);
    setTimeout(resizeTwinkleCanvas, 50);

    function beatPulse() {
      beatPulseIntensity = 1.0;
    }

    function setIsPlaying(playing) {
      isTrackPlaying = !!playing;
      document.body.classList.toggle('playing', isTrackPlaying);
    }

    function renderTwinkleLoop(now) {
      if (twinkleCtx && canvasW > 0 && canvasH > 0) {
        twinkleCtx.clearRect(0, 0, canvasW, canvasH);

        // Musical tempo breathing cycle (~125 BPM)
        const tempo = (now / 480) * Math.PI;
        const rhythmicBeat = isTrackPlaying ? Math.pow(Math.max(0, Math.sin(tempo)), 3) : 0;

        if (beatPulseIntensity > 0.01) {
          beatPulseIntensity *= 0.91;
        } else {
          beatPulseIntensity = 0;
        }

        const totalPulse = Math.min(1.6, rhythmicBeat * 0.75 + beatPulseIntensity * 1.3);

        for (let i = 0; i < particles.length; i++) {
          const p = particles[i];
          p.phase += p.speed * (isTrackPlaying ? 1.5 : 0.7);

          p.x += p.vx * (isTrackPlaying ? 1.2 : 0.7);
          p.y += p.vy * (isTrackPlaying ? 1.2 : 0.7);

          if (p.x < 0) p.x = canvasW;
          if (p.x > canvasW) p.x = 0;
          if (p.y < 0) p.y = canvasH;
          if (p.y > canvasH) p.y = 0;

          const twinkle = Math.sin(p.phase);
          const dynamicAlpha = Math.max(0.12, Math.min(1, p.baseAlpha + twinkle * 0.35 + totalPulse * 0.45));
          const currentRadius = p.baseRadius * (1 + totalPulse * 0.65 + Math.max(0, twinkle) * 0.3);

          // Glowing star aura in current song theme color
          const grad = twinkleCtx.createRadialGradient(p.x, p.y, 0, p.x, p.y, currentRadius * 3.5);
          grad.addColorStop(0, 'rgba(' + themeR + ',' + themeG + ',' + themeB + ',' + dynamicAlpha + ')');
          grad.addColorStop(0.35, 'rgba(' + themeR + ',' + themeG + ',' + themeB + ',' + (dynamicAlpha * 0.45) + ')');
          grad.addColorStop(1, 'rgba(0, 0, 0, 0)');

          twinkleCtx.fillStyle = grad;
          twinkleCtx.beginPath();
          twinkleCtx.arc(p.x, p.y, currentRadius * 3.5, 0, Math.PI * 2);
          twinkleCtx.fill();

          // Star bright core
          twinkleCtx.fillStyle = 'rgba(255, 255, 255, ' + Math.min(1, dynamicAlpha * 1.3) + ')';
          twinkleCtx.beginPath();
          twinkleCtx.arc(p.x, p.y, Math.max(0.6, currentRadius * 0.65), 0, Math.PI * 2);
          twinkleCtx.fill();
        }
      }

      requestAnimationFrame(renderTwinkleLoop);
    }
    requestAnimationFrame(renderTwinkleLoop);

    function extractAndApplyTheme(track) {
      if (!track) {
        applyDefaultTheme();
        return;
      }

      const trackKey = String(track.id || '') + '::' + String(track.title || '');
      if (trackKey === currentTrackKey) return;
      currentTrackKey = trackKey;

      if (track.image_url) {
        const img = new Image();
        img.crossOrigin = 'Anonymous';
        let done = false;

        img.onload = () => {
          if (done) return;
          done = true;
          try {
            const tempCanvas = document.createElement('canvas');
            tempCanvas.width = 32;
            tempCanvas.height = 32;
            const tempCtx = tempCanvas.getContext('2d');
            tempCtx.drawImage(img, 0, 0, 32, 32);
            const imgData = tempCtx.getImageData(0, 0, 32, 32).data;

            let bestR = 255, bestG = 42, bestB = 109, maxSat = 0;
            for (let i = 0; i < imgData.length; i += 16) {
              const r = imgData[i], g = imgData[i + 1], b = imgData[i + 2], a = imgData[i + 3];
              if (a < 128) continue;
              const max = Math.max(r, g, b);
              const min = Math.min(r, g, b);
              const sat = max === 0 ? 0 : (max - min) / max;
              const bright = max / 255;
              if (sat > maxSat && bright > 0.2 && bright < 0.95) {
                maxSat = sat;
                bestR = r; bestG = g; bestB = b;
              }
            }

            if (maxSat > 0.15) {
              applyThemeColors(bestR, bestG, bestB);
              return;
            }
          } catch (e) {
            // Fallback on cross-origin taint
          }
          applyHashFallbackTheme(String(track.title || '') + ' ' + String(track.artist || ''));
        };

        img.onerror = () => {
          if (done) return;
          done = true;
          applyHashFallbackTheme(String(track.title || '') + ' ' + String(track.artist || ''));
        };

        setTimeout(() => {
          if (!done) {
            done = true;
            applyHashFallbackTheme(String(track.title || '') + ' ' + String(track.artist || ''));
          }
        }, 1500);

        img.src = track.image_url;
      } else {
        applyHashFallbackTheme(String(track.title || '') + ' ' + String(track.artist || ''));
      }
    }

    function applyHashFallbackTheme(str) {
      let hash = 0;
      for (let i = 0; i < str.length; i++) {
        hash = (hash << 5) - hash + str.charCodeAt(i);
        hash |= 0;
      }
      const hue = Math.abs(hash) % 360;
      const rgb = hslToRgb(hue / 360, 0.88, 0.58);
      applyThemeColors(rgb[0], rgb[1], rgb[2]);
    }

    function hslToRgb(h, s, l) {
      let r, g, b;
      if (s === 0) {
        r = g = b = l;
      } else {
        const hue2rgb = (p, q, t) => {
          if (t < 0) t += 1;
          if (t > 1) t -= 1;
          if (t < 1/6) return p + (q - p) * 6 * t;
          if (t < 1/2) return q;
          if (t < 2/3) return p + (q - p) * (2/3 - t) * 6;
          return p;
        };
        const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
        const p = 2 * l - q;
        r = hue2rgb(p, q, h + 1/3);
        g = hue2rgb(p, q, h);
        b = hue2rgb(p, q, h - 1/3);
      }
      return [Math.round(r * 255), Math.round(g * 255), Math.round(b * 255)];
    }

    function applyThemeColors(r, g, b) {
      themeR = r;
      themeG = g;
      themeB = b;

      const primary = 'rgb(' + r + ', ' + g + ', ' + b + ')';
      const accent = 'rgb(' + Math.min(255, Math.round(r * 1.15)) + ', ' + Math.min(255, Math.round(g * 1.15)) + ', ' + Math.min(255, Math.round(b * 1.15)) + ')';
      const glow = 'rgba(' + r + ', ' + g + ', ' + b + ', 0.78)';
      const cardBorder = 'rgba(' + r + ', ' + g + ', ' + b + ', 0.38)';
      const darkR = Math.max(7, Math.round(r * 0.14));
      const darkG = Math.max(7, Math.round(g * 0.14));
      const darkB = Math.max(11, Math.round(b * 0.14));
      const dark = 'rgb(' + darkR + ', ' + darkG + ', ' + darkB + ')';

      const root = document.documentElement;
      root.style.setProperty('--loopin-primary', primary);
      root.style.setProperty('--loopin-accent', accent);
      root.style.setProperty('--loopin-accent-glow', glow);
      root.style.setProperty('--loopin-bg-card-border', cardBorder);

      const ambientGlow = document.getElementById('ambient-glow');
      if (ambientGlow) {
        ambientGlow.style.background = 'radial-gradient(circle at 50% 25%, ' + glow + ' 0%, rgba(' + darkR + ', ' + darkG + ', ' + darkB + ', 0.45) 48%, rgba(9, 9, 11, 0) 82%)';
        ambientGlow.style.opacity = themeEnabled ? String(Math.min(1, 0.45 * themeIntensity)) : '0';
      }

      const toHex = (n) => n.toString(16).padStart(2, '0');
      const primaryHex = '#' + toHex(r) + toHex(g) + toHex(b);
      const darkHex = '#' + toHex(darkR) + toHex(darkG) + toHex(darkB);
      const accentHex = '#' + toHex(Math.min(255, Math.round(r * 1.15))) + toHex(Math.min(255, Math.round(g * 1.15))) + toHex(Math.min(255, Math.round(b * 1.15)));

      vscode.postMessage({
        command: 'themeColorsUpdated',
        colors: {
          primary: primaryHex,
          secondary: accentHex,
          dark: darkHex,
          glow: glow
        }
      });
    }

    function applyDefaultTheme() {
      currentTrackKey = '';
      applyThemeColors(255, 42, 109);
    }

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
      setIsPlaying(!!state.playing);
      extractAndApplyTheme(state.track);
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
      updateLikeButton();
      renderQueue(state.queue || []);
    }

    function updateLikeButton() {
      const track = currentState.track;
      if (!track || !isAuthenticated) {
        btnLike.disabled = true;
        btnLike.classList.remove('liked');
        btnLike.title = isAuthenticated ? 'No song playing' : 'Sign in to like songs';
        likeIcon.innerHTML = '<path d="M16.5 3c-1.74 0-3.41.81-4.5 2.09C10.91 3.81 9.24 3 7.5 3 4.42 3 2 5.42 2 8.5c0 3.78 3.4 6.86 8.55 11.54L12 21.35l1.45-1.32C18.6 15.36 22 12.28 22 8.5 22 5.42 19.58 3 16.5 3zm-4.4 15.55-.1.1-.1-.1C7.14 14.24 4 11.39 4 8.5 4 6.5 5.5 5 7.5 5c1.54 0 3.04.99 3.57 2.36h1.87C13.46 5.99 14.96 5 16.5 5c2 0 3.5 1.5 3.5 3.5 0 2.89-3.14 5.74-7.9 10.05z"/>';
        return;
      }
      btnLike.disabled = false;
      const isLiked = likedSongIds.has(String(track.id));
      btnLike.classList.toggle('liked', isLiked);
      btnLike.title = isLiked ? 'Remove from Liked Songs' : 'Add to Liked Songs';
      if (isLiked) {
        likeIcon.innerHTML = '<path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"/>';
      } else {
        likeIcon.innerHTML = '<path d="M16.5 3c-1.74 0-3.41.81-4.5 2.09C10.91 3.81 9.24 3 7.5 3 4.42 3 2 5.42 2 8.5c0 3.78 3.4 6.86 8.55 11.54L12 21.35l1.45-1.32C18.6 15.36 22 12.28 22 8.5 22 5.42 19.58 3 16.5 3zm-4.4 15.55-.1.1-.1-.1C7.14 14.24 4 11.39 4 8.5 4 6.5 5.5 5 7.5 5c1.54 0 3.04.99 3.57 2.36h1.87C13.46 5.99 14.96 5 16.5 5c2 0 3.5 1.5 3.5 3.5 0 2.89-3.14 5.74-7.9 10.05z"/>';
      }
    }

    function updateRepeatButton() {
      btnRepeat.classList.toggle('active', repeatOne);
      btnRepeat.title = repeatOne ? 'Repeat Song: ON' : 'Repeat Song: OFF';
    }

    function applyThemeUiState() {
      btnThemeToggle.classList.toggle('active', themeEnabled);
      btnThemeToggle.title = themeEnabled ? 'Song Background Theme: ON (Click to turn off)' : 'Song Background Theme: OFF (Click to turn on)';
      themeIntensityBar.classList.toggle('disabled', !themeEnabled);
      themeIntensitySlider.disabled = !themeEnabled;
      const pct = Math.round(themeIntensity * 100);
      themeIntensitySlider.value = String(pct);
      themeIntensityVal.innerText = pct + '%';
      const ambientGlow = document.getElementById('ambient-glow');
      if (ambientGlow) {
        ambientGlow.style.display = themeEnabled ? 'block' : 'none';
      }
    }

    function updateProgress(posMs, durMs, force = false) {
      if (isSeeking && !force) return;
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
      const nextLines = lines || [];
      const sig = (currentState.track ? String(currentState.track.id) : '') + ':' + nextLines.length + ':' + (nextLines[0]?.text || '') + ':' + (nextLines[nextLines.length - 1]?.text || '');
      if (sig === lastLyricsSignature) {
        return;
      }
      lastLyricsSignature = sig;
      parsedLyrics = nextLines;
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
      if (idx >= 0 && typeof beatPulse === 'function') {
        beatPulse();
      }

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
      // Queue payloads may include already-played tracks and the active track,
      // or only upcoming tracks. When the active track is present, show only
      // tracks queued after it so already-played songs are omitted.
      const currentIdx = currentTrack
        ? upcoming.findIndex(item => sameTrack(item, currentTrack))
        : -1;
      const upcomingWithoutCurrent = currentIdx >= 0
        ? upcoming.slice(currentIdx + 1)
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

      let dragFromIdx = -1;

      upcomingWithoutCurrent.forEach((item, idx) => {
        const div = document.createElement('div');
        div.className = 'queue-item draggable';
        div.draggable = true;
        div.innerHTML =
          '<div class="queue-drag-handle" title="Drag to reorder">⋮⋮</div>' +
          '<div class="queue-idx">' + (idx + 1) + '</div>' +
          '<div class="queue-details">' +
            '<div class="queue-title">' + escapeHtml(item.title || 'Untitled') + '</div>' +
            '<div class="queue-artist">' + escapeHtml(item.artist || 'Unknown Artist') + '</div>' +
          '</div>';

        const playBtn = document.createElement('button');
        playBtn.type = 'button';
        playBtn.className = 'queue-play-btn';
        playBtn.title = 'Play this song';
        playBtn.textContent = '▶';
        playBtn.addEventListener('click', (e) => {
          e.stopPropagation();
          vscode.postMessage({ command: 'playTrack', track: item });
        });
        div.appendChild(playBtn);

        div.addEventListener('dragstart', (e) => {
          dragFromIdx = idx;
          div.classList.add('dragging');
          if (e.dataTransfer) {
            e.dataTransfer.effectAllowed = 'move';
            e.dataTransfer.setData('text/plain', String(idx));
          }
        });
        div.addEventListener('dragover', (e) => {
          e.preventDefault();
          if (e.dataTransfer) e.dataTransfer.dropEffect = 'move';
          if (dragFromIdx !== -1 && dragFromIdx !== idx) {
            div.classList.add('drag-over');
          }
        });
        div.addEventListener('dragleave', () => {
          div.classList.remove('drag-over');
        });
        div.addEventListener('drop', (e) => {
          e.preventDefault();
          div.classList.remove('drag-over');
          if (dragFromIdx < 0 || dragFromIdx === idx) return;
          const reorderedUpcoming = upcomingWithoutCurrent.slice();
          const [moved] = reorderedUpcoming.splice(dragFromIdx, 1);
          reorderedUpcoming.splice(idx, 0, moved);
          const prefix = currentIdx >= 0 ? upcoming.slice(0, currentIdx + 1) : [];
          const nextQueue = prefix.concat(reorderedUpcoming);
          currentState.queue = nextQueue;
          renderQueue(nextQueue);
          vscode.postMessage({ command: 'reorderQueue', queue: nextQueue });
        });
        div.addEventListener('dragend', () => {
          dragFromIdx = -1;
          div.classList.remove('dragging');
          queueList.querySelectorAll('.drag-over').forEach(el => el.classList.remove('drag-over'));
        });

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

        case 'searchResults':
          searchSubmit.disabled = false;
          searchStatus.innerText = msg.error || ((msg.results || []).length + ' songs found');
          renderSearchResults(msg.results || []);
          break;

        case 'playTrackResult': {
          const entry = msg.trackId ? pendingSearchButtons.get('play:' + msg.trackId) : null;
          if (entry) {
            entry.btn.disabled = false;
            entry.btn.textContent = entry.label;
            pendingSearchButtons.delete('play:' + msg.trackId);
          }
          if (msg.success) {
            searchStatus.innerText = 'Sent to Loopin. Playback will sync here.';
          } else {
            searchStatus.innerText = msg.error || 'Could not start playback.';
          }
          break;
        }

        case 'appendTrackResult': {
          const entry = msg.trackId ? pendingSearchButtons.get('queue:' + msg.trackId) : null;
          if (entry) {
            entry.btn.disabled = false;
            entry.btn.textContent = entry.label;
            pendingSearchButtons.delete('queue:' + msg.trackId);
          }
          if (msg.success) {
            searchStatus.innerText = 'Added to Loopin queue.';
          } else {
            searchStatus.innerText = msg.error || 'Could not add to queue.';
          }
          break;
        }

        case 'themeSettings':
          themeEnabled = Boolean(msg.enabled);
          themeIntensity = typeof msg.intensity === 'number' ? msg.intensity : 0.4;
          applyThemeUiState();
          break;

        case 'repeat':
          repeatOne = Boolean(msg.repeatOne);
          updateRepeatButton();
          break;

        case 'likedSongs':
          likedSongIds = new Set(Array.isArray(msg.songIds) ? msg.songIds.map(String) : []);
          updateLikeButton();
          break;

        case 'likeResult':
          if (msg.success && msg.songId) {
            if (msg.liked) {
              likedSongIds.add(String(msg.songId));
            } else {
              likedSongIds.delete(String(msg.songId));
            }
          }
          updateLikeButton();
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
