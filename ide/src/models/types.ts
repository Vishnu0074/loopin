export interface Track {
  id: string | number;
  title: string;
  artist: string;
  album?: string;
  image_url?: string;
}

export interface QueueItem {
  id: string | number;
  title: string;
  artist: string;
  album?: string;
  image_url?: string;
}

export interface PlayerState {
  track: Track | null;
  position_ms: number;
  duration_ms: number;
  playing: boolean;
  queue: QueueItem[];
  lyrics: string | null;
}

export interface LyricLine {
  timeMs: number;
  text: string;
}

export type ConnectionStatus = 'disconnected' | 'connecting' | 'connected' | 'unauthorized' | 'error';

export interface AuthTokens {
  access: string;
  refresh?: string;
}

// Inbound WebSocket Messages
export interface InboundPlayerStateMessage {
  type: 'player_state';
  track: Track | null;
  position_ms: number;
  duration_ms: number;
  playing: boolean;
  queue?: QueueItem[];
  lyrics?: string | null;
}

export interface InboundLyricsMessage {
  type: 'lyrics';
  track_id: string | number;
  lyrics: string;
}

export interface InboundQueueMessage {
  type: 'queue';
  queue: QueueItem[];
}

export interface InboundCommandMessage {
  type: 'player_command';
  command: 'play' | 'pause' | 'next' | 'previous' | 'seek';
  position_ms?: number;
}

export interface InboundPlaybackEventMessage {
  type: 'playback_event';
  event: 'play' | 'pause' | 'seek';
  playing?: boolean;
  position_ms?: number;
  track_id?: string | number;
  revision?: number;
}

export interface InboundErrorMessage {
  type: 'error';
  message?: string;
  error?: string;
  code?: number | string;
}

export type InboundWsMessage =
  | InboundPlayerStateMessage
  | InboundLyricsMessage
  | InboundQueueMessage
  | InboundCommandMessage
  | InboundPlaybackEventMessage
  | InboundErrorMessage;

// Outbound WebSocket Messages
export type OutboundWsMessage =
  | { action: 'subscribe' }
  | { action: 'play' }
  | { action: 'pause' }
  | { action: 'toggle' }
  | { action: 'next' }
  | { action: 'previous' }
  | { action: 'seek'; position_ms: number }
  | { action: 'play_track'; track: Track }
  | { action: 'append_track'; track: Track }
  | { action: 'reorder_queue'; queue: QueueItem[] };
