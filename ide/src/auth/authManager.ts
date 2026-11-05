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

  public async isAuthenticated(): Promise<boolean> {
    const token = await this.getAccessToken();
    return !!token;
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
        body: JSON.stringify({ username, password })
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
    const baseUrl = this.getBaseApiUrl();
    const url = `${baseUrl}/api/catalog/music/search/?q=${encodeURIComponent(clean)}&page=1&limit=20`;
    const response = await fetch(url, { headers: { 'Accept': 'application/json' } });
    if (!response.ok) {
      throw new Error(`Search failed: HTTP ${response.status}`);
    }
    const data: any = await response.json();
    return Array.isArray(data.results) ? data.results : [];
  }

  public async refreshAccessToken(): Promise<string | null> {
    const refreshToken = await this.getRefreshToken();
    if (!refreshToken) {
      return null;
    }

    const baseUrl = this.getBaseApiUrl();
    const refreshUrl = `${baseUrl}/api/auth/token/refresh/`;

    try {
      const response = await fetch(refreshUrl, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        body: JSON.stringify({ refresh: refreshToken })
      });

      if (!response.ok) {
        return null;
      }

      const data: any = await response.json();
      if (data.access) {
        await this.context.secrets.store(SECRET_ACCESS_TOKEN_KEY, data.access);
        if (data.refresh) {
          await this.context.secrets.store(SECRET_REFRESH_TOKEN_KEY, data.refresh);
        }
        this._onDidChangeAuth.fire({
          access: data.access,
          refresh: data.refresh || refreshToken
        });
        return data.access;
      }
    } catch (e) {
      console.error('[Loopin Auth] Refresh token error:', e);
    }

    return null;
  }

  public async logout(): Promise<void> {
    await this.context.secrets.delete(SECRET_ACCESS_TOKEN_KEY);
    await this.context.secrets.delete(SECRET_REFRESH_TOKEN_KEY);
    await this.context.globalState.update(GLOBAL_USERNAME_KEY, undefined);
    this._onDidChangeAuth.fire(null);
  }
}
