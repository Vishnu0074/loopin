import * as vscode from 'vscode';
import WebSocket from 'ws';
import { get as httpsGet } from 'https';
import { get as httpGet } from 'http';
import type { IncomingMessage } from 'http';
import { AuthManager } from '../auth/authManager';
import { OutboundWsMessage } from '../models/types';
import { PlayerStateManager } from '../services/playerStateManager';
import { log } from '../utils/logger';

export class LoopinWsClient implements vscode.Disposable {
  private _ws?: WebSocket;
  private _reconnectTimeout?: NodeJS.Timeout;
  private _reconnectAttempts = 0;
  private _isExplicitlyClosed = false;
  private _lyricsRequestTrackId?: string;
  private _lyricsRequest?: { destroy: () => void };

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
    const targetUrl = `${baseUrl}?token=${encodeURIComponent(token)}`;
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
        const incomingTrack = statePayload.track || null;
        const previousTrackId = this.stateManager.getState().track?.id;
        this.stateManager.updatePlayerState({
          track: incomingTrack,
          position_ms: typeof statePayload.position_ms === 'number' ? statePayload.position_ms : 0,
          duration_ms: typeof statePayload.duration_ms === 'number' ? statePayload.duration_ms : 0,
          playing: Boolean(statePayload.playing),
          queue: Array.isArray(statePayload.queue) ? statePayload.queue : undefined,
          lyrics: statePayload.lyrics !== undefined ? statePayload.lyrics : undefined
        });
        if (incomingTrack && (String(incomingTrack.id) !== String(previousTrackId) || !statePayload.lyrics)) {
          void this.fetchLyrics(incomingTrack);
        }
        break;
      }

      case 'lyrics': {
        const trackId = msg.track_id || (msg.track && msg.track.id);
        const lyrics = msg.lyrics;
        if (trackId !== undefined && lyrics !== undefined) {
          this._lyricsRequest?.destroy();
          this._lyricsRequest = undefined;
          this._lyricsRequestTrackId = String(trackId);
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


  /**
   * Fetch lyrics through the shared Django endpoint when the player state
   * arrives without lyrics. This endpoint includes LRCLIB and Better Lyrics
   * fallbacks, so the IDE extension uses the same backend provider chain.
   */
  private async fetchLyrics(track: import('../models/types').Track): Promise<void> {
    const trackId = String(track.id);
    if (this._lyricsRequestTrackId === trackId || this.stateManager.getState().lyrics) {
      return;
    }

    this._lyricsRequest?.destroy();
    this._lyricsRequest = undefined;
    this._lyricsRequestTrackId = trackId;

    const config = vscode.workspace.getConfiguration('loopin');
    const baseUrl = config.get<string>('serverUrl', 'https://loopin-api-xuaf.onrender.com').replace(/\\/+$/, '');
    const endpoint = new URL(`${baseUrl}/listening/lyrics/`);
    endpoint.searchParams.set('title', track.title || '');
    endpoint.searchParams.set('artist', track.artist || '');
    if (track.album) endpoint.searchParams.set('album', track.album);

    await new Promise<void>((resolve) => {
      const getter = endpoint.protocol === 'http:' ? httpGet : httpsGet;
      const req = getter(endpoint, { headers: { Accept: 'application/json' }, timeout: 12000 }, (response: IncomingMessage) => {
        let body = '';
        response.setEncoding('utf8');
        response.on('data', (chunk: string) => { body += chunk; });
        response.on('end', () => {
          this._lyricsRequest = undefined;
          if (response.statusCode && response.statusCode >= 200 && response.statusCode < 300) {
            try {
              const payload = JSON.parse(body);
              const lyrics = typeof payload.syncedLyrics === 'string' && payload.syncedLyrics.trim()
                ? payload.syncedLyrics
                : payload.plainLyrics;
              const currentTrack = this.stateManager.getState().track;
              if (typeof lyrics === 'string' && lyrics.trim() && currentTrack && String(currentTrack.id) === trackId) {
                this.stateManager.updateLyrics(track.id, lyrics);
                log.log(`[Lyrics] Loaded lyrics for "${track.title}" from ${payload.source || 'backend'}.`);
              }
            } catch (error) {
              log.log('[Lyrics] Could not parse backend response:', error);
            }
          } else {
            log.log(`[Lyrics] Backend returned HTTP ${response.statusCode || 'unknown'} for "${track.title}".`);
          }
          resolve();
        });
      });
      this._lyricsRequest = req;
      req.on('timeout', () => req.destroy(new Error('Lyrics request timed out')));
      req.on('error', (error: Error) => {
        this._lyricsRequest = undefined;
        log.log('[Lyrics] Backend request failed:', error.message);
        resolve();
      });
    });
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
    const isPlaying = this.stateManager.getState().playing;
    return isPlaying ? this.pause() : this.play();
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

  public playTrack(track: import('../models/types').Track): boolean {
    return this.send({ action: 'play_track', track });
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
    this._lyricsRequest?.destroy();
    this._lyricsRequest = undefined;
    this._lyricsRequestTrackId = undefined;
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
