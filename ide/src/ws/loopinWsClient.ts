import * as vscode from 'vscode';
import WebSocket from 'ws';
import { AuthManager } from '../auth/authManager';
import { OutboundWsMessage } from '../models/types';
import { PlayerStateManager } from '../services/playerStateManager';
import { log } from '../utils/logger';

export class LoopinWsClient implements vscode.Disposable {
  private _ws?: WebSocket;
  private _reconnectTimeout?: NodeJS.Timeout;
  private _heartbeatInterval?: NodeJS.Timeout;
  private _pongTimeout?: NodeJS.Timeout;
  private _syncVerifyTimeout?: NodeJS.Timeout;
  private _reconnectAttempts = 0;
  private _isExplicitlyClosed = false;

  constructor(
    private readonly authManager: AuthManager,
    private readonly stateManager: PlayerStateManager
  ) {}

  private getWsBaseUrl(): string {
    const config = vscode.workspace.getConfiguration('loopin');
    const wsUrl = config.get<string>('wsUrl', 'wss://loopin-api.vishnusajan71.workers.dev/ws/player/');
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
    const targetUrl = `${baseUrl}?token=${encodeURIComponent(token)}`;
    log.log(`[WS] Connecting to ${baseUrl}?token=...`);

    try {
      this._ws = new WebSocket(targetUrl);

      this._ws.on('open', () => {
        log.log('[WS] Connected successfully! Sending initial subscribe...');
        this._reconnectAttempts = 0;
        this.stateManager.setConnectionStatus('connected');
        this.send({ action: 'subscribe' });
        this.startHeartbeat();
      });

      this._ws.on('pong', () => {
        this.clearPongTimeout();
      });

      this._ws.on('message', (data: WebSocket.RawData) => {
        this.clearPongTimeout();
        this.clearSyncVerifyTimeout();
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
        this.stopHeartbeat();
        this.clearSyncVerifyTimeout();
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

      case 'playback_event': {
        const eventName = typeof msg.event === 'string'
          ? msg.event
          : (typeof msg.playing === 'boolean' ? (msg.playing ? 'play' : 'pause') : undefined);
        if (eventName) {
          this.stateManager.handleCommand(
            eventName,
            typeof msg.position_ms === 'number' ? msg.position_ms : undefined
          );
        }
        break;
      }

      case 'playback_owner':
      case 'command_result':
        break;

      case 'error': {
        const errMsg = msg.message || msg.error || 'Unknown Loopin error';
        console.warn('[Loopin Server Error]', errMsg);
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
    const ok = this.send({ action: 'play' });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public pause(): boolean {
    const ok = this.send({ action: 'pause' });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public togglePlay(): boolean {
    const ok = this.send({ action: 'toggle' });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public next(): boolean {
    this.stateManager.markManualTrackChange();
    const ok = this.send({ action: 'next' });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public previous(): boolean {
    this.stateManager.markManualTrackChange();
    const ok = this.send({ action: 'previous' });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public seek(positionMs: number): boolean {
    const ok = this.send({ action: 'seek', position_ms: Math.max(0, Math.floor(positionMs)) });
    if (ok) this.scheduleSyncVerify();
    return ok;
  }

  public playTrack(track: import('../models/types').Track): boolean {
    this.stateManager.markManualTrackChange();
    return this.send({ action: 'play_track', track });
  }

  public appendTrack(track: import('../models/types').Track): boolean {
    return this.send({ action: 'append_track', track });
  }

  public reorderQueue(queue: import('../models/types').QueueItem[]): boolean {
    this.stateManager.updateQueue(queue);
    return this.send({ action: 'reorder_queue', queue });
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

  private startHeartbeat() {
    this.stopHeartbeat();
    this._heartbeatInterval = setInterval(() => {
      if (!this._ws || this._ws.readyState !== WebSocket.OPEN) {
        return;
      }
      // Ask the server for authoritative player state so missed events self-heal,
      // and ping the socket to detect half-open/dropped connections quickly.
      this.send({ action: 'subscribe' });
      this.clearPongTimeout();
      try {
        this._ws.ping();
        this._pongTimeout = setTimeout(() => {
          log.log('[WS] Heartbeat timeout — terminating stale socket to reconnect.');
          this._ws?.terminate();
        }, 10_000);
      } catch {
        this._ws?.terminate();
      }
    }, 15_000);
  }

  private stopHeartbeat() {
    if (this._heartbeatInterval) {
      clearInterval(this._heartbeatInterval);
      this._heartbeatInterval = undefined;
    }
    this.clearPongTimeout();
  }

  private clearPongTimeout() {
    if (this._pongTimeout) {
      clearTimeout(this._pongTimeout);
      this._pongTimeout = undefined;
    }
  }

  private scheduleSyncVerify() {
    this.clearSyncVerifyTimeout();
    this._syncVerifyTimeout = setTimeout(() => {
      if (this._ws && this._ws.readyState === WebSocket.OPEN) {
        this.send({ action: 'subscribe' });
      }
    }, 1500);
  }

  private clearSyncVerifyTimeout() {
    if (this._syncVerifyTimeout) {
      clearTimeout(this._syncVerifyTimeout);
      this._syncVerifyTimeout = undefined;
    }
  }

  public disconnect() {
    this._isExplicitlyClosed = true;
    this.stopHeartbeat();
    this.clearSyncVerifyTimeout();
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
