import * as vscode from 'vscode';
import WebSocket from 'ws';
import { AuthManager } from '../auth/authManager';
import { OutboundWsMessage } from '../models/types';
import { PlayerStateManager } from '../services/playerStateManager';
import { log } from '../utils/logger';

export class LoopinWsClient implements vscode.Disposable {
  private _ws?: WebSocket;
  private _reconnectTimeout?: NodeJS.Timeout;
  private _reconnectAttempts = 0;
  private _isExplicitlyClosed = false;
  private _commandResultHandler?: (result: { request_id?: string; success: boolean; error?: string }) => void;

  public setCommandResultHandler(handler: (result: { request_id?: string; success: boolean; error?: string }) => void): void {
    this._commandResultHandler = handler;
  }

  constructor(
    private readonly authManager: AuthManager,
    private readonly stateManager: PlayerStateManager
  ) {}

  private getWsBaseUrl(): string {
    const config = vscode.workspace.getConfiguration('loopin');
    const wsUrl = config.get<string>('wsUrl', 'wss://loopin-api-xuaf.onrender.com/ws/player/');
    return wsUrl.replace(/\/+$/, '') + '/';
  }

  public async connect(): Promise<void> {
    this._isExplicitlyClosed = false;
    this.clearReconnectTimeout();

    const token = await this.authManager.getUsableAccessToken();
    if (!token) {
      log.log('[WS] No access token found. Marking unauthorized.');
      this.stateManager.setConnectionStatus('unauthorized');
      return;
    }

    if (this._ws && (this._ws.readyState === WebSocket.OPEN || this._ws.readyState === WebSocket.CONNECTING)) {
      log.log('[WS] Already connected or connecting.');
      return;
    }

    this.stateManager.setConnectionStatus('connecting');

    const baseUrl = this.getWsBaseUrl();
    const targetUrl = `${baseUrl}?token=${encodeURIComponent(token)}&role=controller`;
    log.log(`[WS] Connecting to ${baseUrl}?token=...`);

    try {
      this._ws = new WebSocket(targetUrl);

      this._ws.on('open', () => {
        log.log('[WS] Connected successfully! Sending initial subscribe...');
        this._reconnectAttempts = 0;
        this.stateManager.setConnectionStatus('connected');
        // Initial subscription
        this.send({ action: 'subscribe' });
      });

      this._ws.on('message', (data: WebSocket.RawData) => {
        try {
          const rawStr = data.toString();
          const message: any = JSON.parse(rawStr);
          log.log('[WS Incoming]', message);
          this.handleMessage(message);
        } catch (err) {
          log.log('[WS Parse Error]', err);
        }
      });

      this._ws.on('close', async (code: number, reason: Buffer) => {
        const reasonStr = reason ? reason.toString() : '';
        console.log(`[Loopin WS] Closed code: ${code}, reason: ${reasonStr}`);

        if (code === 4401) {
          console.warn('[Loopin WS] Authentication failed (4401). Attempting token refresh...');
          this.stateManager.setConnectionStatus('unauthorized');

          // Attempt token refresh
          const refreshedToken = await this.authManager.refreshAccessToken();
          if (refreshedToken) {
            console.log('[Loopin WS] Token refreshed successfully. Reconnecting...');
            this.connect();
            return;
          } else {
            vscode.window.showErrorMessage('Loopin session expired. Please log in again.');
            return;
          }
        }

        if (!this._isExplicitlyClosed) {
          this.stateManager.setConnectionStatus('disconnected');
          this.scheduleReconnect();
        } else {
          this.stateManager.setConnectionStatus('disconnected');
        }
      });

      this._ws.on('error', (err: Error) => {
        console.error('[Loopin WS] Error:', err);
        this.stateManager.setConnectionStatus('error');
      });
    } catch (err) {
      console.error('[Loopin WS] Exception in connect():', err);
      this.stateManager.setConnectionStatus('error');
      this.scheduleReconnect();
    }
  }

  private handleMessage(msg: any) {
    if (!msg || typeof msg !== 'object') {
      return;
    }

    const msgType = msg.type || msg.action;

    switch (msgType) {
      case 'player_state':
      case 'state': {
        const statePayload = msg.state || msg;
        this.stateManager.updatePlayerState({
          track: statePayload.track || null,
          position_ms: typeof statePayload.position_ms === 'number' ? statePayload.position_ms : 0,
          duration_ms: typeof statePayload.duration_ms === 'number' ? statePayload.duration_ms : 0,
          playing: Boolean(statePayload.playing),
          queue: Array.isArray(statePayload.queue) ? statePayload.queue : undefined,
          lyrics: statePayload.lyrics !== undefined ? statePayload.lyrics : undefined
        });
        break;
      }

      case 'lyrics': {
        const trackId = msg.track_id || (msg.track && msg.track.id);
        const lyrics = msg.lyrics;
        if (trackId !== undefined && lyrics !== undefined) {
          this.stateManager.updateLyrics(trackId, lyrics);
        }
        break;
      }

      case 'queue': {
        const queueList = Array.isArray(msg.queue) ? msg.queue : (msg.state && Array.isArray(msg.state.queue) ? msg.state.queue : []);
        this.stateManager.updateQueue(queueList);
        break;
      }

      case 'player_command':
      case 'command':
        this.stateManager.handleCommand(msg.command, msg.position_ms);
        break;

      case 'command_result':
        this._commandResultHandler?.({ request_id: msg.request_id, success: msg.success === true, error: msg.error });
        break;

      case 'error': {
        const errMsg = msg.message || msg.error || 'Unknown Loopin error';
        console.warn('[Loopin Server Error]', errMsg);
        if (msg.request_id) this._commandResultHandler?.({ request_id: msg.request_id, success: false, error: errMsg });
        break;
      }

      default:
        console.log('[Loopin WS] Received payload:', msg);
        break;
    }
  }

  public send(msg: OutboundWsMessage): boolean {
    if (this._ws && this._ws.readyState === WebSocket.OPEN) {
      log.log('[WS Outgoing]', msg);
      this._ws.send(JSON.stringify(msg));
      return true;
    } else {
      log.log('[WS Cannot send - socket not OPEN]', msg);
      return false;
    }
  }

  public play(): boolean {
    return this.send({ action: 'play' });
  }

  public pause(): boolean {
    return this.send({ action: 'pause' });
  }

  public togglePlay(): boolean {
    return this.send({ action: 'toggle' });
  }

  public next(): boolean {
    return this.send({ action: 'next' });
  }

  public previous(): boolean {
    return this.send({ action: 'previous' });
  }

  public seek(positionMs: number): boolean {
    return this.send({ action: 'seek', position_ms: Math.max(0, Math.floor(positionMs)) });
  }

  public playTrack(track: import('../models/types').Track, requestId?: string): boolean {
    return this.send({ action: 'play_track', track, request_id: requestId });
  }

  public subscribe(): boolean {
    return this.send({ action: 'subscribe' });
  }

  private scheduleReconnect() {
    this.clearReconnectTimeout();
    this._reconnectAttempts++;
    // Exponential backoff capped at 30 seconds
    const delay = Math.min(1000 * Math.pow(1.8, this._reconnectAttempts), 30000);
    console.log(`[Loopin WS] Scheduling reconnect attempt #${this._reconnectAttempts} in ${Math.round(delay)}ms`);

    this._reconnectTimeout = setTimeout(() => {
      this.connect();
    }, delay);
  }

  private clearReconnectTimeout() {
    if (this._reconnectTimeout) {
      clearTimeout(this._reconnectTimeout);
      this._reconnectTimeout = undefined;
    }
  }

  public disconnect() {
    this._isExplicitlyClosed = true;
    this.clearReconnectTimeout();
    if (this._ws) {
      this._ws.close();
      this._ws = undefined;
    }
    this.stateManager.setConnectionStatus('disconnected');
  }

  public dispose() {
    this.disconnect();
  }
}
