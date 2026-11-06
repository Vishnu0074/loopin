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
  private _serverErrorHandler?: (message: string) => void;
  private _playbackOwnerHandler?: (isOwner: boolean, ownerId: string | null) => void;
  private _connectPromise?: Promise<void>;
  private _heartbeat?: NodeJS.Timeout;
  private _lastPongAt = 0;
  private _lastRevision = 0;

  public setCommandResultHandler(handler: (result: { request_id?: string; success: boolean; error?: string }) => void): void {
    this._commandResultHandler = handler;
  }

  public setServerErrorHandler(handler: (message: string) => void): void {
    this._serverErrorHandler = handler;
  }

  public setPlaybackOwnerHandler(handler: (isOwner: boolean, ownerId: string | null) => void): void {
    this._playbackOwnerHandler = handler;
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
    if (this._ws && (this._ws.readyState === WebSocket.OPEN || this._ws.readyState === WebSocket.CONNECTING)) return;
    if (this._connectPromise) return this._connectPromise;

    const task = this.connectInternal();
    this._connectPromise = task;
    try {
      await task;
    } finally {
      if (this._connectPromise === task) this._connectPromise = undefined;
    }
  }

  private async connectInternal(): Promise<void> {
    const token = await this.authManager.getUsableAccessToken();
    if (this._isExplicitlyClosed) return;
    if (!token) {
      log.log('[WS] No access token found. Marking unauthorized.');
      this.stateManager.setConnectionStatus('unauthorized');
      return;
    }
    if (this._ws && (this._ws.readyState === WebSocket.OPEN || this._ws.readyState === WebSocket.CONNECTING)) return;

    this.stateManager.setConnectionStatus('connecting');
    const baseUrl = this.getWsBaseUrl();
    const targetUrl = `${baseUrl}?token=${encodeURIComponent(token)}&role=controller`;
    log.log(`[WS] Connecting to ${baseUrl}?token=...`);

    const socket = new WebSocket(targetUrl);
    this._ws = socket;

    socket.on('open', () => {
      if (this._ws !== socket) return;
      log.log('[WS] Connected. Requesting authoritative playback snapshot.');
      this._reconnectAttempts = 0;
      this._lastRevision = 0; // A backend restart may reset its in-memory revision counter.
      this._lastPongAt = Date.now();
      this.stateManager.setConnectionStatus('connected');
      this.send({ action: 'subscribe' });
      this.startHeartbeat(socket);
    });

    socket.on('pong', () => {
      if (this._ws === socket) this._lastPongAt = Date.now();
    });

    socket.on('message', (data: WebSocket.RawData) => {
      if (this._ws !== socket) return;
      try {
        const message = JSON.parse(data.toString());
        log.log('[WS Incoming]', message);
        this.handleMessage(message);
      } catch (error) {
        log.log('[WS Parse Error]', error);
      }
    });

    socket.on('close', async (code: number, reason: Buffer) => {
      if (this._ws !== socket) return;
      this.stopHeartbeat();
      this._ws = undefined;
      const reasonText = reason ? reason.toString() : '';
      log.log(`[WS] Closed code=${code}, reason=${reasonText}`);

      if (this._isExplicitlyClosed) {
        this.stateManager.setConnectionStatus('disconnected');
        return;
      }
      if (code === 4401) {
        this.stateManager.setConnectionStatus('unauthorized');
        const refreshedToken = await this.authManager.refreshAccessToken();
        if (this._isExplicitlyClosed) return;
        if (refreshedToken) {
          log.log('[WS] Token refreshed. Reconnecting.');
          void this.connect();
        } else {
          vscode.window.showErrorMessage('Loopin session expired. Please log in again.');
        }
        return;
      }
      this.stateManager.setConnectionStatus('disconnected');
      this.scheduleReconnect();
    });

    socket.on('error', (error: Error) => {
      if (this._ws !== socket) return;
      log.error('[WS] Socket error:', error);
      this.stateManager.setConnectionStatus('error');
    });
  }

  private startHeartbeat(socket: WebSocket): void {
    this.stopHeartbeat();
    this._heartbeat = setInterval(() => {
      if (this._ws !== socket || socket.readyState !== WebSocket.OPEN) return;
      if (Date.now() - this._lastPongAt > 60000) {
        log.log('[WS] Heartbeat timed out. Terminating stale socket.');
        socket.terminate();
        return;
      }
      socket.ping();
    }, 25000);
  }

  private stopHeartbeat(): void {
    if (this._heartbeat) clearInterval(this._heartbeat);
    this._heartbeat = undefined;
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
        const revision = Number(statePayload.revision || 0);
        if (revision > 0 && revision <= this._lastRevision) {
          log.log(`[WS] Ignoring stale playback revision ${revision} (latest ${this._lastRevision}).`);
          break;
        }
        if (revision > 0) this._lastRevision = revision;
        const track = statePayload.track === undefined ? undefined : (statePayload.track || null);
        const durationMs = typeof statePayload.duration_ms === 'number'
          ? statePayload.duration_ms
          : (typeof statePayload.duration_seconds === 'number' ? statePayload.duration_seconds * 1000 : undefined);
        this.stateManager.updatePlayerState({
          ...(track !== undefined ? { track } : {}),
          ...(typeof statePayload.position_ms === 'number' ? { position_ms: Math.max(0, statePayload.position_ms) } : {}),
          ...(durationMs !== undefined ? { duration_ms: Math.max(0, durationMs) } : {}),
          ...(typeof statePayload.playing === 'boolean' ? { playing: statePayload.playing } : {}),
          ...(Array.isArray(statePayload.queue) ? { queue: statePayload.queue } : {}),
          ...(statePayload.lyrics !== undefined ? { lyrics: statePayload.lyrics } : {})
        });
        break;
      }

      case 'playback_event': {
        const revision = Number(msg.revision || 0);
        if (revision > 0 && revision <= this._lastRevision) break;
        if (revision > 0) this._lastRevision = revision;
        const event = msg.event;
        if (event === 'play' || event === 'pause') {
          this.stateManager.handleCommand(event);
        } else if (event === 'seek' && typeof msg.position_ms === 'number') {
          this.stateManager.handleCommand('seek', Math.max(0, msg.position_ms));
        }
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

      case 'playback_owner':
        this._playbackOwnerHandler?.(msg.is_owner === true, msg.owner_id ?? null);
        break;

      case 'error': {
        const errMsg = msg.message || msg.error || 'Unknown Loopin error';
        log.error('[WS Server Error]', errMsg);
        if (msg.request_id) {
          this._commandResultHandler?.({ request_id: msg.request_id, success: false, error: errMsg });
        } else {
          this._serverErrorHandler?.(errMsg);
        }
        break;
      }

      default:
        console.log('[Loopin WS] Received payload:', msg);
        break;
    }
  }

  public send(msg: OutboundWsMessage): boolean {
    const outgoing = { ...msg } as OutboundWsMessage;
    if (outgoing.action !== 'subscribe' && !('request_id' in outgoing && outgoing.request_id)) {
      (outgoing as { request_id?: string }).request_id = `ide-${Date.now()}-${Math.random().toString(36).slice(2)}`;
    }
    if (this._ws && this._ws.readyState === WebSocket.OPEN) {
      log.log('[WS Outgoing]', outgoing);
      this._ws.send(JSON.stringify(outgoing));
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

  public async restart(): Promise<void> {
    log.log('[WS] Restart requested. Closing the current connection and opening a fresh socket.');
    this._isExplicitlyClosed = true;
    this.clearReconnectTimeout();
    this.stopHeartbeat();

    const previousSocket = this._ws;
    this._ws = undefined;
    if (previousSocket && previousSocket.readyState !== WebSocket.CLOSED) {
      try {
        previousSocket.close(1000, 'User requested refresh');
      } catch (error) {
        log.log('[WS] Graceful close failed; terminating the old socket.', error);
        previousSocket.terminate();
      }
    }

    this.stateManager.setConnectionStatus('connecting');
    await new Promise<void>((resolve) => setTimeout(resolve, 150));
    this._isExplicitlyClosed = false;
    await this.connect();
  }

  public reconnect(): void {
    void this.restart();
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
    this.stopHeartbeat();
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
