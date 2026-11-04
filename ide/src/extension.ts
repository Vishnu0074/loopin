import * as vscode from 'vscode';
import { AuthManager } from './auth/authManager';
import { LyricsParser } from './services/lyricsParser';
import { PlayerStateManager } from './services/playerStateManager';
import { LoopinViewProvider } from './views/loopinViewProvider';
import { LoopinWsClient } from './ws/loopinWsClient';
import { log } from './utils/logger';

export async function activate(context: vscode.ExtensionContext) {
  log.init();
  log.log('Extension activating...');

  const authManager = new AuthManager(context);
  const stateManager = new PlayerStateManager();
  const wsClient = new LoopinWsClient(authManager, stateManager);
  const viewProvider = new LoopinViewProvider(context, authManager, stateManager, wsClient);

  // Register Webview View
  context.subscriptions.push(
    vscode.window.registerWebviewViewProvider(LoopinViewProvider.viewType, viewProvider, {
      webviewOptions: { retainContextWhenHidden: true }
    })
  );

  // Status Bar items
  const statusBarEqualizer = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 101);
  statusBarEqualizer.tooltip = 'Loopin is playing';
  const equalizerFrames = ['▂▄▆█', '▄▆█▅', '▆█▅▃', '█▅▃▆', '▅▃▆█', '▃▆█▄'];
  let equalizerFrame = 0;
  const equalizerTimer = setInterval(() => {
    const state = stateManager.getState();
    const config = vscode.workspace.getConfiguration('loopin');
    const enabled = config.get<boolean>('statusBar.showEqualizer', true);
    if (enabled && state.playing && state.track) {
      statusBarEqualizer.text = equalizerFrames[equalizerFrame % equalizerFrames.length];
      equalizerFrame++;
    }
  }, 170);

  const statusBarSong = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  statusBarSong.command = 'loopin.showSidebar';
  statusBarSong.tooltip = 'Click to open Loopin Player & Synced Lyrics';
  statusBarSong.text = '$(music) Loopin';
  statusBarSong.show();

  const statusBarPrev = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 99);
  statusBarPrev.command = 'loopin.previous';
  statusBarPrev.text = '$(chevron-left)';
  statusBarPrev.tooltip = 'Loopin: Previous Track';

  const statusBarPlay = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 98);
  statusBarPlay.command = 'loopin.togglePlay';
  statusBarPlay.text = '$(play)';
  statusBarPlay.tooltip = 'Loopin: Play/Pause';

  const statusBarNext = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 97);
  statusBarNext.command = 'loopin.next';
  statusBarNext.text = '$(chevron-right)';
  statusBarNext.tooltip = 'Loopin: Next Track';

  context.subscriptions.push(
    statusBarEqualizer,
    statusBarSong,
    statusBarPrev,
    statusBarPlay,
    statusBarNext,
    { dispose: () => clearInterval(equalizerTimer) },
    stateManager,
    wsClient
  );

  function updateStatusBar() {
    const config = vscode.workspace.getConfiguration('loopin');
    const showSong = config.get<boolean>('statusBar.showCurrentSong', true);
    const showControls = config.get<boolean>('statusBar.showControls', true);
    const showEqualizer = config.get<boolean>('statusBar.showEqualizer', true);

    const state = stateManager.getState();
    const connStatus = stateManager.getConnectionStatus();

    if (!showSong) {
      statusBarSong.hide();
    } else {
      statusBarSong.show();
      if (connStatus === 'unauthorized') {
        statusBarSong.text = '$(sign-in) Loopin: Sign In';
        statusBarSong.tooltip = 'Click to sign in to Loopin';
      } else if (connStatus === 'connecting') {
        statusBarSong.text = '$(sync~spin) Loopin: Connecting...';
      } else if (state.track) {
        const icon = state.playing ? '$(play)' : '$(debug-pause)';
        const timeStr = `${LyricsParser.formatTime(state.position_ms)} / ${LyricsParser.formatTime(state.duration_ms)}`;
        statusBarSong.text = `${icon} ${state.track.title} - ${state.track.artist}`;
        statusBarSong.tooltip = `Song: ${state.track.title}\nArtist: ${state.track.artist}\nAlbum: ${state.track.album || 'N/A'}\nTime: ${timeStr}`;
      } else {
        statusBarSong.text = '$(music) Loopin: Idle';
        statusBarSong.tooltip = 'No track currently playing in Loopin';
      }
    }

    if (showEqualizer && state.playing && state.track) {
      statusBarEqualizer.show();
    } else {
      statusBarEqualizer.hide();
    }

    if (showControls && state.track) {
      statusBarPlay.text = state.playing ? '$(debug-pause)' : '$(play)';
      statusBarPrev.show();
      statusBarPlay.show();
      statusBarNext.show();
    } else {
      statusBarPrev.hide();
      statusBarPlay.hide();
      statusBarNext.hide();
    }
  }

  stateManager.onDidChangeState(() => updateStatusBar());
  stateManager.onDidChangeStatus(() => updateStatusBar());
  stateManager.onDidChangeTick(() => updateStatusBar());

  // Register Commands
  context.subscriptions.push(
    vscode.commands.registerCommand('loopin.login', async () => {
      const username = await vscode.window.showInputBox({
        prompt: 'Enter Loopin Username or Email',
        placeHolder: 'user@example.com',
        ignoreFocusOut: true
      });
      if (!username) {
        return;
      }

      const password = await vscode.window.showInputBox({
        prompt: 'Enter Loopin Password',
        password: true,
        ignoreFocusOut: true
      });
      if (!password) {
        return;
      }

      try {
        await vscode.window.withProgress(
          {
            location: vscode.ProgressLocation.Notification,
            title: 'Signing in to Loopin...'
          },
          async () => {
            await authManager.login(username, password);
            await wsClient.connect();
          }
        );
        vscode.window.showInformationMessage(`Loopin: Welcome, ${username}!`);
      } catch (err: any) {
        vscode.window.showErrorMessage(`Loopin Login Failed: ${err?.message || err}`);
      }
    }),

    vscode.commands.registerCommand('loopin.logout', async () => {
      const choice = await vscode.window.showWarningMessage(
        'Are you sure you want to log out of Loopin?',
        { modal: true },
        'Log Out'
      );
      if (choice === 'Log Out') {
        await authManager.logout();
        wsClient.disconnect();
        stateManager.reset();
        vscode.window.showInformationMessage('Loopin: Successfully logged out.');
      }
    }),

    vscode.commands.registerCommand('loopin.reconnect', async () => {
      vscode.window.showInformationMessage('Loopin: Reconnecting WebSocket...');
      await wsClient.connect();
    }),

    vscode.commands.registerCommand('loopin.togglePlay', () => {
      wsClient.togglePlay();
    }),

    vscode.commands.registerCommand('loopin.play', () => {
      wsClient.play();
    }),

    vscode.commands.registerCommand('loopin.pause', () => {
      wsClient.pause();
    }),

    vscode.commands.registerCommand('loopin.next', () => {
      wsClient.next();
    }),

    vscode.commands.registerCommand('loopin.previous', () => {
      wsClient.previous();
    }),

    vscode.commands.registerCommand('loopin.seek', async () => {
      const input = await vscode.window.showInputBox({
        prompt: 'Enter seek position in seconds or mm:ss (e.g. 90 or 1:30)',
        placeHolder: '1:30'
      });
      if (!input) {
        return;
      }

      let seconds = 0;
      if (input.includes(':')) {
        const parts = input.split(':').map((p) => parseInt(p, 10));
        if (parts.length === 2 && !isNaN(parts[0]) && !isNaN(parts[1])) {
          seconds = parts[0] * 60 + parts[1];
        }
      } else {
        seconds = parseFloat(input);
      }

      if (!isNaN(seconds) && seconds >= 0) {
        wsClient.seek(seconds * 1000);
      } else {
        vscode.window.showErrorMessage('Invalid seek time format. Use seconds or mm:ss.');
      }
    }),

    vscode.commands.registerCommand('loopin.showSidebar', () => {
      vscode.commands.executeCommand('loopin.playerView.focus');
    }),

    vscode.commands.registerCommand('loopin.showLogs', () => {
      log.show();
    })
  );

  // Auto-connect if token exists
  const hasToken = await authManager.isAuthenticated();
  if (hasToken) {
    console.log('[Loopin] Saved token found, connecting to WebSocket...');
    wsClient.connect();
  } else {
    stateManager.setConnectionStatus('unauthorized');
  }

  updateStatusBar();
}

export function deactivate() {}
