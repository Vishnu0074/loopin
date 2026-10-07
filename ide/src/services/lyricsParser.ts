import { LyricLine } from '../models/types';

export class LyricsParser {
  /**
   * Parses an LRC string into a sorted array of LyricLine objects.
   * If the input contains no LRC timestamps, lines will be returned with timestamp -1 (plain lyrics).
   */
  public static parse(raw: string | null | undefined): LyricLine[] {
    if (!raw || typeof raw !== 'string') {
      return [];
    }

    const lines = raw.split(/\r?\n/);
    const parsed: LyricLine[] = [];
    const timestampRegex = /\[(\d{1,2}):(\d{2})(?:[.:](\d{2,3}))?\]/g;
    let hasAnyTimestamp = false;

    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) {
        continue;
      }

      // Find all timestamps in this line
      const matches = Array.from(trimmed.matchAll(timestampRegex));
      if (matches.length > 0) {
        hasAnyTimestamp = true;
        // Strip out the timestamps to get the lyric text
        const text = trimmed.replace(timestampRegex, '').trim();

        for (const match of matches) {
          const minutes = parseInt(match[1], 10);
          const seconds = parseInt(match[2], 10);
          const fracStr = match[3] || '0';
          let millis = 0;
          if (fracStr.length === 2) {
            millis = parseInt(fracStr, 10) * 10;
          } else if (fracStr.length === 3) {
            millis = parseInt(fracStr, 10);
          } else {
            millis = parseInt(fracStr.padEnd(3, '0').slice(0, 3), 10);
          }

          const timeMs = minutes * 60 * 1000 + seconds * 1000 + millis;
          parsed.push({ timeMs, text });
        }
      } else if (!hasAnyTimestamp) {
        // If we haven't seen timestamps yet, keep track of plain lines
        // Ignore metadata tags like [ti:Title], [ar:Artist], [al:Album]
        if (!trimmed.startsWith('[') || !trimmed.endsWith(']')) {
          parsed.push({ timeMs: -1, text: trimmed });
        }
      }
    }

    if (hasAnyTimestamp) {
      // Filter out non-timestamped items and sort chronologically
      return parsed
        .filter((l) => l.timeMs >= 0)
        .sort((a, b) => a.timeMs - b.timeMs);
    }

    return parsed;
  }

  /**
   * Finds the active line index given current position in ms.
   * Returns -1 if before the first line or no lines available.
   */
  public static getActiveIndex(lines: LyricLine[], positionMs: number): number {
    if (!lines || lines.length === 0) {
      return -1;
    }

    // If plain lyrics without timestamps
    if (lines[0].timeMs < 0) {
      return -1;
    }

    let activeIdx = -1;
    for (let i = 0; i < lines.length; i++) {
      if (positionMs >= lines[i].timeMs) {
        activeIdx = i;
      } else {
        break;
      }
    }

    return activeIdx;
  }

  /**
   * Format milliseconds into mm:ss
   */
  public static formatTime(ms: number): string {
    if (isNaN(ms) || ms < 0) {
      return '0:00';
    }
    const totalSeconds = Math.floor(ms / 1000);
    const minutes = Math.floor(totalSeconds / 60);
    const seconds = totalSeconds % 60;
    return `${minutes}:${seconds.toString().padStart(2, '0')}`;
  }
}
