import * as vscode from 'vscode';
import { AuthManager } from './auth/authManager';
import { PlayerStateManager } from './services/playerStateManager';
import { ThemeIlluminator } from './services/themeIlluminator';
import { EditorTwinkleManager } from './services/editorTwinkleManager';
import { LoopinViewProvider } from './views/loopinViewProvider';
import { LoopinWsClient } from './ws/loopinWsClient';
import { log } from './utils/logger';

let activeThemeIlluminator: ThemeIlluminator | undefined;

export async function activate(context: vscode.ExtensionContext) {
  log.init();
  log.log('Extension activating...');

  const authManager = new AuthManager(context);
  const stateManager = new PlayerStateManager();
  const themeIlluminator = new ThemeIlluminator(stateManager);
  const editorTwinkleManager = new EditorTwinkleManager(stateManager);
  themeIlluminator.onDidChangeColors((colors) => editorTwinkleManager.setColors(colors));
  activeThemeIlluminator = themeIlluminator;

  const wsClient = new LoopinWsClient(authManager, stateManager);
  stateManager.onDidRequestRepeat((trackToReplay) => {
    if (trackToReplay) {
      wsClient.playTrack(trackToReplay);
    } else {
      wsClient.seek(0);
    }
  });
  const viewProvider = new LoopinViewProvider(context, authManager, stateManager, wsClient, themeIlluminator);

  // Register Webview View
  context.subscriptions.push(
    vscode.window.registerWebviewViewProvider(LoopinViewProvider.viewType, viewProvider, {
      webviewOptions: { retainContextWhenHidden: true }
    })
  );

  // Status bar live lyrics + playback controls (near Ln/Col/Spaces in bottom bar).
  const statusBarLyric = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  statusBarLyric.command = 'loopin.showSidebar';
  statusBarLyric.tooltip = 'Loopin: Focus Sidebar Player & Lyrics';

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

  const statusBarRepeat = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 96);
  statusBarRepeat.command = 'loopin.toggleRepeat';
  statusBarRepeat.text = '$(sync)';
  statusBarRepeat.tooltip = 'Loopin: Repeat Song (OFF)';

  context.subscriptions.push(
    statusBarLyric,
    statusBarPrev,
    statusBarPlay,
    statusBarNext,
    statusBarRepeat,
    stateManager,
    wsClient,
    themeIlluminator,
    editorTwinkleManager
  );

  function updateStatusBar() {
    const config = vscode.workspace.getConfiguration('loopin');
    const showControls = config.get<boolean>('statusBar.showControls', true);
    const showLyrics = config.get<boolean>('statusBar.showLyrics', true);
    const state = stateManager.getState();

    if (state.track && showLyrics) {
      const parsed = stateManager.getParsedLyrics();
      const idx = stateManager.getActiveLyricIndex();
      const activeText = idx >= 0 && idx < parsed.length ? parsed[idx].text.trim() : '';
      const fallback = `${state.track.title}${state.track.artist ? ' — ' + state.track.artist : ''}`;
      const raw = activeText || fallback;
      const clipped = raw.length > 48 ? raw.slice(0, 47) + '…' : raw;
      const nextText = `$(music) ${clipped}`;
      if (statusBarLyric.text !== nextText) {
        statusBarLyric.text = nextText;
      }
      statusBarLyric.tooltip = activeText
        ? `${activeText}\n${state.track.title} — ${state.track.artist || ''}`
        : fallback;
      statusBarLyric.show();
    } else {
      statusBarLyric.hide();
    }

    if (showControls && state.track) {
      statusBarPlay.text = state.playing ? '$(debug-pause)' : '$(play)';
      const repeatOn = stateManager.getRepeatOne();
      statusBarRepeat.text = repeatOn ? '$(sync) 1' : '$(sync)';
      statusBarRepeat.tooltip = repeatOn ? 'Loopin: Repeat Song (ON)' : 'Loopin: Repeat Song (OFF)';
      statusBarRepeat.color = repeatOn ? new vscode.ThemeColor('statusBarItem.prominentForeground') : undefined;
      statusBarRepeat.backgroundColor = repeatOn ? new vscode.ThemeColor('statusBarItem.prominentBackground') : undefined;
      statusBarPrev.show();
      statusBarPlay.show();
      statusBarNext.show();
      statusBarRepeat.show();
    } else {
      statusBarPrev.hide();
      statusBarPlay.hide();
      statusBarNext.hide();
      statusBarRepeat.hide();
    }
  }

  stateManager.onDidChangeState(() => updateStatusBar());
  stateManager.onDidChangeTick(() => updateStatusBar());
  stateManager.onDidChangeRepeat(() => updateStatusBar());
  stateManager.onDidChangeStatus(() => updateStatusBar());
  context.subscriptions.push(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration('loopin.statusBar.showControls') || e.affectsConfiguration('loopin.statusBar.showLyrics')) {
        updateStatusBar();
      }
    })
  );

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

    vscode.commands.registerCommand('loopin.toggleRepeat', () => {
      stateManager.toggleRepeatOne();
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

    vscode.commands.registerCommand('loopin.toggleThemeIllumination', async () => {
      const config = vscode.workspace.getConfiguration('loopin');
      const current = config.get<boolean>('illuminateIdeTheme', false);
      const nextVal = !current;
      await config.update('illuminateIdeTheme', nextVal, vscode.ConfigurationTarget.Global);
      vscode.window.showInformationMessage(`Loopin: IDE Theme Illumination ${nextVal ? 'Enabled' : 'Disabled'}.`);
    }),

    vscode.commands.registerCommand('loopin.showSidebar', () => {
      vscode.commands.executeCommand('loopin.playerView.focus');
    }),

    vscode.commands.registerCommand('loopin.showLogs', () => {
      log.show();
    })
  );

  // Finish activation immediately. Token refresh and WebSocket connection must
  // never block the IDE extension host from completing activation.
  stateManager.setConnectionStatus('connecting');
  updateStatusBar();

  void (async () => {
    try {
      const hasToken = await authManager.isAuthenticated();
      if (hasToken) {
        log.log('[Loopin] Saved session found. Connecting to WebSocket...');
        await wsClient.connect();
      } else {
        stateManager.setConnectionStatus('unauthorized');
      }
    } catch (error) {
      log.log('[Loopin] Background session restore failed:', error);
      stateManager.setConnectionStatus('error');
    }
  })();
}

export function deactivate() {
  if (activeThemeIlluminator) {
    activeThemeIlluminator.restoreOriginals();
  }
}
