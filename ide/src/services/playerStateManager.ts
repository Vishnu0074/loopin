import * as vscode from 'vscode';
import { ConnectionStatus, LyricLine, PlayerState, QueueItem } from '../models/types';
import { LyricsParser } from './lyricsParser';

export class PlayerStateManager implements vscode.Disposable {
  private _state: PlayerState = {
    track: null,
    position_ms: 0,
    duration_ms: 0,
    playing: false,
    queue: [],
    lyrics: null
  };

  private _connectionStatus: ConnectionStatus = 'disconnected';
  private _parsedLyrics: LyricLine[] = [];
  private _activeLyricIndex: number = -1;

  // Local ticker for smooth progress & lyric tracking between websocket state updates
  private _tickerInterval?: NodeJS.Timeout;
  private _lastPositionUpdateTimestamp: number = 0;

  private _onDidChangeState = new vscode.EventEmitter<PlayerState>();
  public readonly onDidChangeState = this._onDidChangeState.event;

  private _onDidChangeTick = new vscode.EventEmitter<{ position_ms: number; activeLyricIndex: number }>();
  public readonly onDidChangeTick = this._onDidChangeTick.event;

  private _onDidChangeStatus = new vscode.EventEmitter<ConnectionStatus>();
  public readonly onDidChangeStatus = this._onDidChangeStatus.event;

  constructor() {
    this.startTicker();
  }

  public getState(): PlayerState {
    return { ...this._state };
  }

  public getParsedLyrics(): LyricLine[] {
    return this._parsedLyrics;
  }

  public getActiveLyricIndex(): number {
    return this._activeLyricIndex;
  }

  public getConnectionStatus(): ConnectionStatus {
    return this._connectionStatus;
  }

  public setConnectionStatus(status: ConnectionStatus) {
    if (this._connectionStatus !== status) {
      this._connectionStatus = status;
      this._onDidChangeStatus.fire(status);
    }
  }

  public updatePlayerState(newState: Partial<PlayerState>) {
    const prevTrackId = this._state.track?.id;

    this._state = {
      ...this._state,
      ...newState,
      // If newState specifies lyrics or queue, respect them, else preserve
      queue: newState.queue !== undefined ? newState.queue : this._state.queue,
      lyrics: newState.lyrics !== undefined ? newState.lyrics : this._state.lyrics
    };

    this._lastPositionUpdateTimestamp = Date.now();

    // If lyrics came with state or if track changed
    if (newState.lyrics !== undefined && newState.lyrics !== null) {
      this._parsedLyrics = LyricsParser.parse(newState.lyrics);
    } else if (newState.track && newState.track.id !== prevTrackId && !newState.lyrics) {
      // New track but lyrics not received yet
      this._parsedLyrics = [];
      this._state.lyrics = null;
    }

    this._activeLyricIndex = LyricsParser.getActiveIndex(this._parsedLyrics, this._state.position_ms);

    this._onDidChangeState.fire(this._state);
    this._onDidChangeTick.fire({
      position_ms: this._state.position_ms,
      activeLyricIndex: this._activeLyricIndex
    });
  }

  public updateLyrics(trackId: string | number, lyrics: string) {
    if (this._state.track && String(this._state.track.id) === String(trackId)) {
      this._state.lyrics = lyrics;
      this._parsedLyrics = LyricsParser.parse(lyrics);
      this._activeLyricIndex = LyricsParser.getActiveIndex(this._parsedLyrics, this._state.position_ms);
      this._onDidChangeState.fire(this._state);
      this._onDidChangeTick.fire({
        position_ms: this._state.position_ms,
        activeLyricIndex: this._activeLyricIndex
      });
    }
  }

  public updateQueue(queue: QueueItem[]) {
    this._state.queue = queue || [];
    this._onDidChangeState.fire(this._state);
  }

  public handleCommand(command: string, position_ms?: number) {
    if (command === 'play' || command === 'pause') {
      this._state.playing = command === 'play';
      if (typeof position_ms === 'number') {
        this._state.position_ms = Math.max(0, position_ms);
        this._activeLyricIndex = LyricsParser.getActiveIndex(this._parsedLyrics, this._state.position_ms);
      }
      this._lastPositionUpdateTimestamp = Date.now();
      this._onDidChangeState.fire(this._state);
      this._onDidChangeTick.fire({
        position_ms: this._state.position_ms,
        activeLyricIndex: this._activeLyricIndex
      });
    } else if (command === 'seek' && typeof position_ms === 'number') {
      this._state.position_ms = Math.max(0, position_ms);
      this._lastPositionUpdateTimestamp = Date.now();
      this._activeLyricIndex = LyricsParser.getActiveIndex(this._parsedLyrics, this._state.position_ms);
      this._onDidChangeState.fire(this._state);
      this._onDidChangeTick.fire({
        position_ms: this._state.position_ms,
        activeLyricIndex: this._activeLyricIndex
      });
    }
  }

  private startTicker() {
    this._tickerInterval = setInterval(() => {
      if (this._state.playing && this._state.track) {
        const now = Date.now();
        const delta = this._lastPositionUpdateTimestamp > 0 ? now - this._lastPositionUpdateTimestamp : 250;
        this._lastPositionUpdateTimestamp = now;

        const nextPosition = Math.min(this._state.position_ms + delta, this._state.duration_ms || Infinity);
        this._state.position_ms = nextPosition;

        const nextIndex = LyricsParser.getActiveIndex(this._parsedLyrics, nextPosition);
        if (nextIndex !== this._activeLyricIndex || delta >= 500) {
          this._activeLyricIndex = nextIndex;
        }

        this._onDidChangeTick.fire({
          position_ms: nextPosition,
          activeLyricIndex: this._activeLyricIndex
        });
      } else {
        this._lastPositionUpdateTimestamp = Date.now();
      }
    }, 250);
  }

  public reset() {
    this._state = {
      track: null,
      position_ms: 0,
      duration_ms: 0,
      playing: false,
      queue: [],
      lyrics: null
    };
    this._parsedLyrics = [];
    this._activeLyricIndex = -1;
    this._onDidChangeState.fire(this._state);
  }

  public dispose() {
    if (this._tickerInterval) {
      clearInterval(this._tickerInterval);
    }
    this._onDidChangeState.dispose();
    this._onDidChangeTick.dispose();
    this._onDidChangeStatus.dispose();
  }
}
