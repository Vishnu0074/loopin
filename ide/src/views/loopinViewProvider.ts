import * as vscode from 'vscode';
import { AuthManager } from '../auth/authManager';
import { PlayerStateManager } from '../services/playerStateManager';
import { LoopinWsClient } from '../ws/loopinWsClient';
import { getWebviewContent } from './webviewHtml';
import { log } from '../utils/logger';

export class LoopinViewProvider implements vscode.WebviewViewProvider {
  public static readonly viewType = 'loopin.playerView';
  private _view?: vscode.WebviewView;
  private _playTrackTimeouts = new Map<string, NodeJS.Timeout>();

  constructor(
    private readonly context: vscode.ExtensionContext,
    private readonly authManager: AuthManager,
    private readonly stateManager: PlayerStateManager,
    private readonly wsClient: LoopinWsClient
  ) {
    this.wsClient.setCommandResultHandler((result) => {
      const requestId = result.request_id;
      const timer = requestId ? this._playTrackTimeouts.get(requestId) : undefined;
      if (timer && requestId) {
        clearTimeout(timer);
        this._playTrackTimeouts.delete(requestId);
        this.postMessage({ type: 'playTrackResult', ...result });
      } else if (!result.success) {
        this.postMessage({
          type: 'commandError',
          message: result.error || 'The playback command could not be completed.'
        });
      }
    });

    this.wsClient.setServerErrorHandler((message) => {
      this.postMessage({ type: 'commandError', message });
    });

    this.wsClient.setPlaybackOwnerHandler((isOwner, ownerId) => {
      this.postMessage({ type: 'playbackOwner', isOwner, ownerId });
    });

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
    });
  }

  public resolveWebviewView(
    webviewView: vscode.WebviewView,
    _context: vscode.WebviewViewResolveContext,
    _token: vscode.CancellationToken
  ) {
    this._view = webviewView;
    log.log('[Webview] View resolved; configuring message bridge.');

    webviewView.webview.options = {
      enableScripts: true,
      localResourceRoots: [this.context.extensionUri]
    };

    const nonce = getNonce();
    const logoUri = webviewView.webview.asWebviewUri(
      vscode.Uri.joinPath(this.context.extensionUri, 'media', 'Lloopin.png')
    );

    // Register the host message bridge before the webview script can emit its ready handshake.
    webviewView.webview.onDidReceiveMessage(async (data) => {
      log.log('[Webview <-] Message received:', data?.command || data?.type || 'unknown');
      switch (data.command) {
        case 'ready': {
          log.log('[Webview] Ready handshake received.');
          this.postMessage({ type: 'bridgeReady' });
          await this.sendInitialState();
          break;
        }

        case 'togglePlay':
          this.sendControl(() => this.wsClient.togglePlay(), 'Play/Pause');
          break;

        case 'play':
          this.sendControl(() => this.wsClient.play(), 'Play');
          break;

        case 'pause':
          this.sendControl(() => this.wsClient.pause(), 'Pause');
          break;

        case 'next':
          this.sendControl(() => this.wsClient.next(), 'Next track');
          break;

        case 'previous':
          this.sendControl(() => this.wsClient.previous(), 'Previous track');
          break;

        case 'seek':
          if (typeof data.position_ms === 'number') {
            this.sendControl(() => this.wsClient.seek(data.position_ms), 'Seek');
          }
          break;

        case 'searchSongs':
          try {
            const results = await this.authManager.searchSongs(String(data.query || ''));
            this.postMessage({ type: 'searchResults', results });
          } catch (err: any) {
            this.postMessage({ type: 'searchResults', results: [], error: err?.message || 'Search failed' });
          }
          break;

        case 'playTrack': {
          const requestId = String(data.requestId || `${Date.now()}-${Math.random().toString(36).slice(2)}`);
          if (data.track && this.wsClient.playTrack(data.track, requestId)) {
            const timer = setTimeout(() => {
              this._playTrackTimeouts.delete(requestId);
              this.postMessage({
                type: 'playTrackResult',
                request_id: requestId,
                success: false,
                error: 'No playback acknowledgement received. Check that the Loopin app is online and connected.'
              });
            }, 15000);
            this._playTrackTimeouts.set(requestId, timer);
            this.postMessage({ type: 'playTrackPending', requestId });
          } else {
            this.postMessage({ type: 'playTrackResult', request_id: requestId, success: false, error: 'WebSocket is not connected. Reconnect Loopin and try again.' });
          }
          break;
        }

        case 'reconnect':
          this.postMessage({ type: 'refreshStarted' });
          await this.wsClient.restart();
          break;

        case 'requestProfile': {
          const username = this.authManager.getSavedUsername() || 'Loopin account';
          const isAuthed = await this.authManager.isAuthenticated();
          if (!isAuthed) {
            this.postMessage({ type: 'auth', isAuthenticated: false, username: null });
            break;
          }
          const selection = await vscode.window.showQuickPick(
            [
              { label: '$(account) ' + username, description: 'Signed in to Loopin' },
              { label: '$(sign-out) Sign out', description: 'Disconnect this Loopin account' }
            ],
            { placeHolder: 'Loopin account' }
          );
          if (selection?.label.includes('Sign out')) {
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
          }
          break;
        }

        case 'webviewError':
          console.error('[Loopin Webview]', String(data.message || 'Unknown webview error'));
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

    webviewView.webview.html = getWebviewContent(webviewView.webview, logoUri.toString(), nonce);

    // Initial push once HTML is set
    this.sendInitialState();

    webviewView.onDidChangeVisibility(() => {
      if (webviewView.visible) {
        this.sendInitialState();
      }
    });

;
  }

  private sendControl(send: () => boolean, label: string): void {
    if (send()) return;
    const message = `${label} could not be sent because Loopin is disconnected. Reconnect and try again.`;
    this.postMessage({ type: 'commandError', message });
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

    this.refreshAmbientMode();

    this.postMessage({
      type: 'state',
      state: this.stateManager.getState(),
      parsedLyrics: this.stateManager.getParsedLyrics(),
      activeLyricIndex: this.stateManager.getActiveLyricIndex()
    });
  }

  public refreshAmbientMode() {
    const enabled = vscode.workspace.getConfiguration('loopin').get<boolean>('illuminateIdeTheme', false);
    this.postMessage({ type: 'ambientMode', enabled });
  }

  public dispose() {
    for (const timer of this._playTrackTimeouts.values()) clearTimeout(timer);
    this._playTrackTimeouts.clear();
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
