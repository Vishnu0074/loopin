export interface Track {
  id: string | number;
  title: string;
  artist: string;
  album?: string;
  image_url?: string;
  duration?: number;
  duration_seconds?: number;
  duration_ms?: number;
  media_url?: string;
  language?: string;
  genre?: string;
  tempo?: string | number;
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
  command: 'play' | 'pause' | 'toggle' | 'next' | 'previous' | 'seek' | 'play_track';
  position_ms?: number;
  track?: Track;
  request_id?: string;
}

export interface InboundCommandResultMessage {
  type: 'command_result';
  request_id?: string;
  success: boolean;
  error?: string;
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
  | InboundCommandResultMessage
  | InboundErrorMessage;

// Outbound WebSocket Messages
export type OutboundWsMessage =
  | { action: 'subscribe' }
  | { action: 'toggle'; request_id?: string }
  | { action: 'play'; request_id?: string }
  | { action: 'pause'; request_id?: string }
  | { action: 'next'; request_id?: string }
  | { action: 'previous'; request_id?: string }
  | { action: 'seek'; position_ms: number; request_id?: string }
  | { action: 'play_track'; track: Track; request_id?: string };
