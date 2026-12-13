import * as vscode from 'vscode';
import { AuthTokens } from '../models/types';

const SECRET_ACCESS_TOKEN_KEY = 'loopin_jwt_access_token';
const SECRET_REFRESH_TOKEN_KEY = 'loopin_jwt_refresh_token';
const GLOBAL_USERNAME_KEY = 'loopin_saved_username';

export class AuthManager {
  private _onDidChangeAuth = new vscode.EventEmitter<AuthTokens | null>();
  public readonly onDidChangeAuth = this._onDidChangeAuth.event;

  constructor(private readonly context: vscode.ExtensionContext) {}

  private getBaseApiUrl(): string {
    const config = vscode.workspace.getConfiguration('loopin');
    const baseUrl = config.get<string>('serverUrl', 'https://loopin-api-xuaf.onrender.com');
    return baseUrl.replace(/\/+$/, '');
  }

  public async getAccessToken(): Promise<string | null> {
    const token = await this.context.secrets.get(SECRET_ACCESS_TOKEN_KEY);
    return token || null;
  }

  public async getRefreshToken(): Promise<string | null> {
    const token = await this.context.secrets.get(SECRET_REFRESH_TOKEN_KEY);
    return token || null;
  }

  public getSavedUsername(): string | null {
    return this.context.globalState.get<string>(GLOBAL_USERNAME_KEY) || null;
  }

  private refreshInFlight: Promise<string | null> | null = null;

  private isAccessTokenUsable(token: string): boolean {
    try {
      const parts = token.split('.');
      if (parts.length !== 3) return false;
      const payload = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const claims = JSON.parse(Buffer.from(payload, 'base64').toString('utf8'));
      if (typeof claims.exp !== 'number') return false;
      return claims.exp * 1000 > Date.now() + 60_000;
    } catch {
      return false;
    }
  }

  public async getUsableAccessToken(): Promise<string | null> {
    const accessToken = await this.getAccessToken();
    if (accessToken && this.isAccessTokenUsable(accessToken)) return accessToken;
    return this.refreshAccessToken();
  }

  public async isAuthenticated(): Promise<boolean> {
    return !!(await this.getUsableAccessToken());
  }

  public async login(username: string, password: string): Promise<AuthTokens> {
    const baseUrl = this.getBaseApiUrl();
    const loginUrl = `${baseUrl}/api/auth/token/`;

    let response: Response;
    try {
      response = await fetch(loginUrl, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        body: JSON.stringify({ username, password }),
        signal: AbortSignal.timeout(10_000)
      });
    } catch (err: any) {
      throw new Error(`Failed to reach Loopin server: ${err?.message || err}`);
    }

    if (!response.ok) {
      let errorDetail = `HTTP ${response.status} ${response.statusText}`;
      try {
        const errJson: any = await response.json();
        if (errJson.detail) {
          errorDetail = errJson.detail;
        } else if (errJson.error) {
          errorDetail = errJson.error;
        } else if (errJson.non_field_errors) {
          errorDetail = Array.isArray(errJson.non_field_errors)
            ? errJson.non_field_errors.join('; ')
            : String(errJson.non_field_errors);
        } else {
          errorDetail = JSON.stringify(errJson);
        }
      } catch {
        // use status text
      }
      throw new Error(`Login failed: ${errorDetail}`);
    }

    const data: any = await response.json();
    if (!data.access) {
      throw new Error('Server returned invalid response: missing access token.');
    }

    const tokens: AuthTokens = {
      access: data.access,
      refresh: data.refresh
    };

    await this.context.secrets.store(SECRET_ACCESS_TOKEN_KEY, tokens.access);
    if (tokens.refresh) {
      await this.context.secrets.store(SECRET_REFRESH_TOKEN_KEY, tokens.refresh);
    }
    await this.context.globalState.update(GLOBAL_USERNAME_KEY, username);

    this._onDidChangeAuth.fire(tokens);
    return tokens;
  }

  public async searchSongs(query: string): Promise<any[]> {
    const clean = query.trim();
    if (!clean) return [];

    const apiKey = 'AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30';
    const date = new Date();
    const version = `1.${date.getFullYear()}${String(date.getMonth() + 1).padStart(2, '0')}${String(date.getDate()).padStart(2, '0')}.01.00`;
    const response = await fetch(
      `https://music.youtube.com/youtubei/v1/search?alt=json&key=${apiKey}`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Origin': 'https://music.youtube.com',
          'Accept': '*/*'
        },
        body: JSON.stringify({
          context: {
            client: {
              clientName: 'WEB_REMIX',
              clientVersion: version,
              hl: 'en',
              gl: 'IN'
            },
            user: {}
          },
          query: clean,
          params: 'EgWKAQIIAWoMEA4QChADEAQQCRAF'
        }),
        signal: AbortSignal.timeout(12_000)
      }
    );
    if (!response.ok) {
      throw new Error(`YouTube Music search failed: HTTP ${response.status}`);
    }

    const data: any = await response.json();
    const rows: any[] = [];
    const seen = new Set<string>();
    const text = (value: any): string => {
      if (!value || typeof value !== 'object') return String(value || '');
      if (Array.isArray(value.runs)) return value.runs.map((run: any) => run?.text || '').join('');
      return String(value.simpleText || '');
    };
    const visit = (value: any): void => {
      if (!value || typeof value !== 'object') return;
      if (Array.isArray(value)) {
        value.forEach(visit);
        return;
      }
      const item = value.musicResponsiveListItemRenderer;
      if (item && typeof item === 'object') {
        const videoId = item.playlistItemData?.videoId ||
          item.flexColumns?.flatMap((column: any) => {
            const renderer = column?.musicResponsiveListItemFlexColumnRenderer;
            return renderer?.text?.runs || [];
          }).map((run: any) => run?.navigationEndpoint?.watchEndpoint?.videoId)
            .find((id: any) => typeof id === 'string' && id.length === 11) || '';
        const columns = item.flexColumns || [];
        const title = text(columns[0]?.musicResponsiveListItemFlexColumnRenderer?.text);
        const subtitle = text(columns[1]?.musicResponsiveListItemFlexColumnRenderer?.text);
        if (videoId && title && !seen.has(videoId)) {
          const parts = subtitle.split('•').map((part: string) => part.trim()).filter(Boolean);
          const thumbnails = item.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails ||
            item.thumbnail?.thumbnails || [];
          rows.push({
            id: `ytm:${videoId}`,
            title,
            artist: parts[0] || 'Unknown Artist',
            album: parts[1] || '',
            image_url: thumbnails.length ? thumbnails[thumbnails.length - 1].url : '',
            media_url: ''
          });
          seen.add(videoId);
        }
      }
      Object.values(value).forEach(visit);
    };
    visit(data);
    return rows.slice(0, 20);
  }

  private async fetchWithAuth(path: string, init: RequestInit = {}): Promise<Response> {
    let token = await this.getUsableAccessToken();
    if (!token) {
      throw new Error('Please sign in to Loopin first.');
    }
    const baseUrl = this.getBaseApiUrl();
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      ...(init.headers as Record<string, string> | undefined),
      'Authorization': `Bearer ${token}`
    };
    let response = await fetch(`${baseUrl}${path}`, {
      ...init,
      headers,
      signal: AbortSignal.timeout(10_000)
    });
    if (response.status === 401) {
      const refreshed = await this.refreshAccessToken();
      if (refreshed) {
        token = refreshed;
        response = await fetch(`${baseUrl}${path}`, {
          ...init,
          headers: { ...headers, 'Authorization': `Bearer ${token}` },
          signal: AbortSignal.timeout(10_000)
        });
      }
    }
    return response;
  }

  public async getLikedSongIds(): Promise<string[]> {
    const response = await this.fetchWithAuth('/api/listening/likes/');
    if (!response.ok) {
      throw new Error(`Failed to fetch liked songs: HTTP ${response.status}`);
    }
    const data: any = await response.json();
    const likes = Array.isArray(data?.likes) ? data.likes : [];
    return likes
      .map((item: any) => String(item?.song_id ?? item?.id ?? '').trim())
      .filter((id: string) => id.length > 0);
  }

  public async toggleLike(track: import('../models/types').Track): Promise<boolean> {
    const songId = String(track.id ?? '').trim();
    const title = String(track.title ?? '').trim();
    if (!songId || !title) {
      throw new Error('Track ID and title are required to like a song.');
    }
    const response = await this.fetchWithAuth('/api/listening/likes/', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        song_id: songId,
        title,
        artist: track.artist || '',
        album: track.album || '',
        image_url: track.image_url || '',
        metadata: {
          image_url: track.image_url || ''
        }
      })
    });
    if (!response.ok) {
      let detail = `HTTP ${response.status}`;
      try {
        const err: any = await response.json();
        detail = err?.detail || err?.error || detail;
      } catch {
        // ignore parse error
      }
      throw new Error(detail);
    }
    const data: any = await response.json();
    return Boolean(data?.liked);
  }

  public async refreshAccessToken(): Promise<string | null> {
    if (this.refreshInFlight) return this.refreshInFlight;
    this.refreshInFlight = this.performTokenRefresh();
    try {
      return await this.refreshInFlight;
    } finally {
      this.refreshInFlight = null;
    }
  }

  private async performTokenRefresh(): Promise<string | null> {
    const refreshToken = await this.getRefreshToken();
    if (!refreshToken) return null;
    const baseUrl = this.getBaseApiUrl();
    const refreshUrl = `${baseUrl}/api/auth/token/refresh/`;
    try {
      const response = await fetch(refreshUrl, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        body: JSON.stringify({ refresh: refreshToken }),
        signal: AbortSignal.timeout(10_000)
      });
      if (!response.ok) {
        if (response.status === 401 || response.status === 403) {
          await this.context.secrets.delete(SECRET_ACCESS_TOKEN_KEY);
          await this.context.secrets.delete(SECRET_REFRESH_TOKEN_KEY);
          await this.context.globalState.update(GLOBAL_USERNAME_KEY, undefined);
          this._onDidChangeAuth.fire(null);
        }
        return null;
      }
      const data: any = await response.json();
      if (!data.access) return null;
      await this.context.secrets.store(SECRET_ACCESS_TOKEN_KEY, data.access);
      if (data.refresh) await this.context.secrets.store(SECRET_REFRESH_TOKEN_KEY, data.refresh);
      this._onDidChangeAuth.fire({ access: data.access, refresh: data.refresh || refreshToken });
      return data.access;
    } catch (e) {
      console.error('[Loopin Auth] Refresh token error:', e);
      return null;
    }
  }
  public async logout(): Promise<void> {
    await this.context.secrets.delete(SECRET_ACCESS_TOKEN_KEY);
    await this.context.secrets.delete(SECRET_REFRESH_TOKEN_KEY);
    await this.context.globalState.update(GLOBAL_USERNAME_KEY, undefined);
    this._onDidChangeAuth.fire(null);
  }
}
