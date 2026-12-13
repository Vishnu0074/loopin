import * as vscode from 'vscode';
import { ConnectionStatus, LyricLine, PlayerState, QueueItem } from '../models/types';
import { LyricsParser } from './lyricsParser';
import { log } from '../utils/logger';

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

  private _repeatOne = false;
  private _lastRepeatTriggerAt = 0;
  private _manualSkipAt = 0;
  private _onDidChangeRepeat = new vscode.EventEmitter<boolean>();
  public readonly onDidChangeRepeat = this._onDidChangeRepeat.event;

  private _onDidRequestRepeat = new vscode.EventEmitter<import('../models/types').Track | null>();
  public readonly onDidRequestRepeat = this._onDidRequestRepeat.event;

  private _configDisposable?: vscode.Disposable;

  constructor() {
    this.startTicker();
    this._configDisposable = vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration('loopin.lyricsOffsetMs')) {
        this._activeLyricIndex = this.computeActiveLyricIndex(this._state.position_ms);
        this._onDidChangeTick.fire({
          position_ms: this._state.position_ms,
          activeLyricIndex: this._activeLyricIndex
        });
      }
    });
  }

  private getLyricsOffsetMs(): number {
    const config = vscode.workspace.getConfiguration('loopin');
    const offset = config.get<number>('lyricsOffsetMs', 250);
    return Number.isFinite(offset) ? offset : 250;
  }

  private computeActiveLyricIndex(positionMs: number): number {
    const adjusted = Math.max(0, positionMs + this.getLyricsOffsetMs());
    return LyricsParser.getActiveIndex(this._parsedLyrics, adjusted);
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

  public getRepeatOne(): boolean {
    return this._repeatOne;
  }

  public toggleRepeatOne(): boolean {
    this._repeatOne = !this._repeatOne;
    log.log(`[Repeat] Repeat One ${this._repeatOne ? 'enabled' : 'disabled'}`);
    this._onDidChangeRepeat.fire(this._repeatOne);
    return this._repeatOne;
  }

  public markManualTrackChange() {
    this._manualSkipAt = Date.now();
  }

  public setConnectionStatus(status: ConnectionStatus) {
    if (this._connectionStatus !== status) {
      this._connectionStatus = status;
      this._onDidChangeStatus.fire(status);
    }
  }

  public updatePlayerState(newState: Partial<PlayerState>) {
    const prevTrack = this._state.track;
    const prevTrackId = prevTrack?.id;
    const prevPos = this._state.position_ms;
    const prevDur = this._state.duration_ms;

    // If Repeat One is active and the player auto-advanced to the next track right
    // as the previous track ended (not a manual skip), replay the previous track.
    if (
      this._repeatOne &&
      prevTrack &&
      newState.track &&
      String(newState.track.id) !== String(prevTrackId) &&
      prevDur > 1000 &&
      prevPos >= prevDur - 12000 &&
      Date.now() - this._manualSkipAt > 3000 &&
      Date.now() - this._lastRepeatTriggerAt > 1500
    ) {
      this._lastRepeatTriggerAt = Date.now();
      log.log(`[Repeat] Auto-advance detected near end (${prevPos}/${prevDur}ms); replaying ${prevTrack.title}`);
      this._onDidRequestRepeat.fire(prevTrack);
    }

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

    this._activeLyricIndex = this.computeActiveLyricIndex(this._state.position_ms);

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
      this._activeLyricIndex = this.computeActiveLyricIndex(this._state.position_ms);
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
      // Never overwrite position_ms on play/pause: backend player_command defaults position_ms to 0.
      this._state.playing = command === 'play';
      this._lastPositionUpdateTimestamp = Date.now();
      this._onDidChangeState.fire(this._state);
      this._onDidChangeTick.fire({
        position_ms: this._state.position_ms,
        activeLyricIndex: this._activeLyricIndex
      });
    } else if (command === 'seek' && typeof position_ms === 'number') {
      this._state.position_ms = Math.max(0, position_ms);
      this._lastPositionUpdateTimestamp = Date.now();
      this._activeLyricIndex = this.computeActiveLyricIndex(this._state.position_ms);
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
        const delta = this._lastPositionUpdateTimestamp > 0 ? now - this._lastPositionUpdateTimestamp : 100;
        this._lastPositionUpdateTimestamp = now;

        const nextPosition = Math.min(this._state.position_ms + delta, this._state.duration_ms || Infinity);
        this._state.position_ms = nextPosition;

        const nextIndex = this.computeActiveLyricIndex(nextPosition);
        if (nextIndex !== this._activeLyricIndex || delta >= 200) {
          this._activeLyricIndex = nextIndex;
        }

        this._onDidChangeTick.fire({
          position_ms: nextPosition,
          activeLyricIndex: this._activeLyricIndex
        });

        if (
          this._repeatOne &&
          this._state.duration_ms > 1500 &&
          nextPosition >= this._state.duration_ms - 1500 &&
          now - this._lastRepeatTriggerAt > 2500
        ) {
          this._lastRepeatTriggerAt = now;
          log.log(`[Repeat] Near end (${nextPosition}/${this._state.duration_ms}ms); seeking to 0`);
          this._state.position_ms = 0;
          this._lastPositionUpdateTimestamp = now;
          this._activeLyricIndex = this.computeActiveLyricIndex(0);
          this._onDidRequestRepeat.fire(null);
        }
      } else {
        this._lastPositionUpdateTimestamp = Date.now();
      }
    }, 100);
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
    this._configDisposable?.dispose();
    this._onDidChangeState.dispose();
    this._onDidChangeTick.dispose();
    this._onDidChangeStatus.dispose();
    this._onDidChangeRepeat.dispose();
    this._onDidRequestRepeat.dispose();
  }
}
