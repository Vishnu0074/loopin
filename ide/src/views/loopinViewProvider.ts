import * as vscode from 'vscode';
import { AuthManager } from '../auth/authManager';
import { PlayerStateManager } from '../services/playerStateManager';
import { ThemeIlluminator } from '../services/themeIlluminator';
import { LoopinWsClient } from '../ws/loopinWsClient';
import { getWebviewContent } from './webviewHtml';

export class LoopinViewProvider implements vscode.WebviewViewProvider {
  public static readonly viewType = 'loopin.playerView';
  private _view?: vscode.WebviewView;

  constructor(
    private readonly context: vscode.ExtensionContext,
    private readonly authManager: AuthManager,
    private readonly stateManager: PlayerStateManager,
    private readonly wsClient: LoopinWsClient,
    private readonly themeIlluminator: ThemeIlluminator
  ) {
    // Listen to state changes
    this.stateManager.onDidChangeState((state) => {
      this.postMessage({
        type: 'state',
        state,
        parsedLyrics: this.stateManager.getParsedLyrics(),
        activeLyricIndex: this.stateManager.getActiveLyricIndex()
      });
    });

    // Listen to high-frequency ticks
    this.stateManager.onDidChangeTick(({ position_ms, activeLyricIndex }) => {
      this.postMessage({
        type: 'tick',
        position_ms,
        activeLyricIndex
      });
    });

    // Listen to connection status changes
    this.stateManager.onDidChangeStatus((status) => {
      this.postMessage({
        type: 'status',
        status
      });
    });

    // Listen to auth changes
    this.authManager.onDidChangeAuth(async (tokens) => {
      const isAuthed = !!tokens;
      const username = this.authManager.getSavedUsername();
      this.postMessage({
        type: 'auth',
        isAuthenticated: isAuthed,
        username
      });
      if (isAuthed) {
        void this.pushLikedSongIds();
      } else {
        this.postMessage({ type: 'likedSongs', songIds: [] });
      }
    });

    // Listen to theme settings changes
    this.themeIlluminator.onDidChangeSettings((settings) => {
      this.postMessage({
        type: 'themeSettings',
        ...settings
      });
    });

    // Listen to repeat mode changes
    this.stateManager.onDidChangeRepeat((repeatOne) => {
      this.postMessage({
        type: 'repeat',
        repeatOne
      });
    });
  }

  private async pushLikedSongIds() {
    try {
      const isAuthed = await this.authManager.isAuthenticated();
      if (!isAuthed) {
        this.postMessage({ type: 'likedSongs', songIds: [] });
        return;
      }
      const songIds = await this.authManager.getLikedSongIds();
      this.postMessage({ type: 'likedSongs', songIds });
    } catch {
      // Ignore transient network errors on initial liked songs fetch
    }
  }

  public resolveWebviewView(
    webviewView: vscode.WebviewView,
    _context: vscode.WebviewViewResolveContext,
    _token: vscode.CancellationToken
  ) {
    this._view = webviewView;

    webviewView.webview.options = {
      enableScripts: true,
      localResourceRoots: [this.context.extensionUri]
    };

    const nonce = getNonce();
    const logoUri = webviewView.webview.asWebviewUri(
      vscode.Uri.joinPath(this.context.extensionUri, 'media', 'Lloopin.png')
    );

    webviewView.webview.html = getWebviewContent(webviewView.webview, logoUri.toString(), nonce);

    // Initial push once HTML is set
    this.sendInitialState();

    webviewView.onDidChangeVisibility(() => {
      if (webviewView.visible) {
        this.sendInitialState();
      }
    });

    webviewView.webview.onDidReceiveMessage(async (data) => {
      switch (data.command) {
        case 'ready': {
          await this.sendInitialState();
          break;
        }

        case 'themeColorsUpdated':
          if (data.colors) {
            this.themeIlluminator.setColors(data.colors);
          }
          break;

        case 'toggleTheme':
          await this.themeIlluminator.setThemeEnabled(Boolean(data.enabled));
          break;

        case 'setThemeIntensity':
          if (typeof data.intensity === 'number') {
            await this.themeIlluminator.setThemeIntensity(data.intensity);
          }
          break;

        case 'togglePlay':
          this.wsClient.togglePlay();
          break;

        case 'play':
          this.wsClient.play();
          break;

        case 'pause':
          this.wsClient.pause();
          break;

        case 'next':
          this.wsClient.next();
          break;

        case 'previous':
          this.wsClient.previous();
          break;

        case 'seek':
          if (typeof data.position_ms === 'number') {
            this.wsClient.seek(data.position_ms);
          }
          break;

        case 'toggleRepeat':
          this.stateManager.toggleRepeatOne();
          break;

        case 'searchSongs':
          try {
            const results = await this.authManager.searchSongs(String(data.query || ''));
            this.postMessage({ type: 'searchResults', results });
          } catch (err: any) {
            this.postMessage({ type: 'searchResults', results: [], error: err?.message || 'Search failed' });
          }
          break;

        case 'playTrack':
          if (data.track && this.wsClient.playTrack(data.track)) {
            this.postMessage({ type: 'playTrackResult', success: true, trackId: String(data.track.id) });
          } else {
            this.postMessage({ type: 'playTrackResult', success: false, trackId: data.track ? String(data.track.id) : undefined, error: 'WebSocket is not connected.' });
          }
          break;

        case 'appendTrack':
          if (data.track && this.wsClient.appendTrack(data.track)) {
            this.postMessage({ type: 'appendTrackResult', success: true, trackId: String(data.track.id) });
          } else {
            this.postMessage({ type: 'appendTrackResult', success: false, trackId: data.track ? String(data.track.id) : undefined, error: 'WebSocket is not connected.' });
          }
          break;

        case 'reorderQueue':
          if (Array.isArray(data.queue)) {
            this.wsClient.reorderQueue(data.queue);
          }
          break;

        case 'toggleLike':
          if (data.track) {
            try {
              const liked = await this.authManager.toggleLike(data.track);
              this.postMessage({
                type: 'likeResult',
                success: true,
                songId: String(data.track.id),
                liked
              });
            } catch (err: any) {
              this.postMessage({
                type: 'likeResult',
                success: false,
                songId: String(data.track.id),
                error: err?.message || 'Failed to update like'
              });
            }
          }
          break;

        case 'reconnect':
          this.wsClient.connect();
          break;

        case 'login':
          try {
            await this.authManager.login(data.username, data.password);
            this.postMessage({ type: 'loginResult', success: true });
            vscode.window.showInformationMessage(`Loopin: Logged in successfully as ${data.username}!`);
            await this.wsClient.connect();
          } catch (err: any) {
            this.postMessage({
              type: 'loginResult',
              success: false,
              error: err?.message || 'Login failed'
            });
          }
          break;

        case 'requestLogout': {
          const choice = await vscode.window.showWarningMessage(
            'Are you sure you want to log out of Loopin?',
            { modal: true },
            'Log Out'
          );
          if (choice === 'Log Out') {
            await this.authManager.logout();
            this.wsClient.disconnect();
            this.stateManager.reset();
            vscode.window.showInformationMessage('Loopin: You have been logged out.');
          }
          break;
        }
      }
    });
  }

  public async sendInitialState() {
    const isAuthed = await this.authManager.isAuthenticated();
    const username = this.authManager.getSavedUsername();

    this.postMessage({
      type: 'auth',
      isAuthenticated: isAuthed,
      username
    });

    this.postMessage({
      type: 'status',
      status: this.stateManager.getConnectionStatus()
    });

    this.postMessage({
      type: 'themeSettings',
      ...this.themeIlluminator.getThemeSettings()
    });

    this.postMessage({
      type: 'repeat',
      repeatOne: this.stateManager.getRepeatOne()
    });

    this.postMessage({
      type: 'state',
      state: this.stateManager.getState(),
      parsedLyrics: this.stateManager.getParsedLyrics(),
      activeLyricIndex: this.stateManager.getActiveLyricIndex()
    });

    if (isAuthed) {
      void this.pushLikedSongIds();
    }
  }

  public postMessage(message: any) {
    if (this._view) {
      this._view.webview.postMessage(message);
    }
  }

  public show() {
    if (this._view) {
      this._view.show(true);
    }
  }
}

function getNonce(): string {
  let text = '';
  const possible = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  for (let i = 0; i < 32; i++) {
    text += possible.charAt(Math.floor(Math.random() * possible.length));
  }
  return text;
}
