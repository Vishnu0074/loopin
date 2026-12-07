import * as vscode from 'vscode';
import { PlayerStateManager } from './playerStateManager';
import { log } from '../utils/logger';

export interface ThemeColors {
  primary: string;
  secondary: string;
  dark: string;
  glow: string;
}

const FULL_IDE_COLOR_KEYS = [
  // Editor (open code file & empty/welcome state)
  'editor.background',
  'editorGutter.background',
  'breadcrumb.background',
  'editorGroup.emptyBackground',
  'welcomePage.background',
  'welcomePage.buttonBackground',
  'editor.lineHighlightBackground',
  'editorCursor.foreground',
  'editorLineNumber.activeForeground',
  'focusBorder',

  // Primary (Left) Sidebar
  'sideBar.background',
  'sideBar.border',
  'sideBarSectionHeader.background',
  'sideBarTitle.foreground',

  // Secondary (Right) Sidebar / Auxiliary Bar
  'auxiliaryBar.background',
  'auxiliaryBar.border',
  'auxiliaryBarSectionHeader.background',
  'auxiliaryBarTitle.foreground',

  // Tabs & Group Headers
  'editorGroupHeader.tabsBackground',
  'tab.activeBackground',
  'tab.inactiveBackground',
  'tab.activeBorderTop',
  'tab.activeForeground',

  // Activity Bar, Title Bar & Status Bar
  'activityBar.background',
  'activityBar.activeBorder',
  'activityBarBadge.background',
  'titleBar.activeBackground',
  'titleBar.activeForeground',
  'titleBar.inactiveBackground',
  'statusBar.background',
  'statusBar.foreground',
  'statusBarItem.prominentBackground',

  // Bottom Panels & Integrated Terminal
  'panel.background',
  'panel.border',
  'terminal.background'
] as const;

export class ThemeIlluminator implements vscode.Disposable {
  private _applied = false;
  private _originalCustomizations: Record<string, string | undefined> = {};
  private _currentColors: ThemeColors | null = null;
  private _disposables: vscode.Disposable[] = [];
  private _onDidChangeColors = new vscode.EventEmitter<ThemeColors>();
  public readonly onDidChangeColors = this._onDidChangeColors.event;

  private _onDidChangeSettings = new vscode.EventEmitter<{ enabled: boolean; intensity: number }>();
  public readonly onDidChangeSettings = this._onDidChangeSettings.event;

  constructor(private readonly stateManager: PlayerStateManager) {
    // Listen for state changes (track change, playback pause/resume, stop)
    this._disposables.push(
      this.stateManager.onDidChangeState((state) => {
        if (!state.track) {
          this.restoreOriginals();
        } else if (this._currentColors) {
          this.applyTheme(this._currentColors);
        }
      })
    );

    // Listen for configuration changes
    this._disposables.push(
      vscode.workspace.onDidChangeConfiguration((e) => {
        if (
          e.affectsConfiguration('loopin.illuminateIdeTheme') ||
          e.affectsConfiguration('loopin.illuminateMode') ||
          e.affectsConfiguration('loopin.illuminateIntensity')
        ) {
          const settings = this.getThemeSettings();
          this._onDidChangeSettings.fire(settings);
          if (!settings.enabled) {
            this.restoreOriginals();
          } else if (this._currentColors) {
            this.applyTheme(this._currentColors);
          }
        }
      })
    );
  }

  public getThemeSettings(): { enabled: boolean; intensity: number } {
    const config = vscode.workspace.getConfiguration('loopin');
    const enabled = config.get<boolean>('illuminateIdeTheme', false);
    const rawIntensity = config.get<number>('illuminateIntensity', 0.4);
    const intensity = Math.min(2, Math.max(0, Number.isFinite(rawIntensity) ? rawIntensity : 0.4));
    return { enabled, intensity };
  }

  public async setThemeEnabled(enabled: boolean): Promise<void> {
    const config = vscode.workspace.getConfiguration('loopin');
    await config.update('illuminateIdeTheme', enabled, vscode.ConfigurationTarget.Global);
    if (!enabled) {
      await this.restoreOriginals();
    } else if (this._currentColors) {
      await this.applyTheme(this._currentColors);
    }
  }

  public async setThemeIntensity(intensity: number): Promise<void> {
    const clamped = Math.min(2, Math.max(0, Number(intensity.toFixed(2))));
    const config = vscode.workspace.getConfiguration('loopin');
    await config.update('illuminateIntensity', clamped, vscode.ConfigurationTarget.Global);
  }

  public setColors(colors: ThemeColors) {
    this._currentColors = colors;
    this._onDidChangeColors.fire(colors);
    const state = this.stateManager.getState();
    if (state.track) {
      this.applyTheme(colors);
    }
  }

  public async applyTheme(colors: ThemeColors): Promise<void> {
    const config = vscode.workspace.getConfiguration('loopin');
    const enabled = config.get<boolean>('illuminateIdeTheme', false);
    if (!enabled) {
      return;
    }

    const mode = config.get<string>('illuminateMode', 'full');
    const workbenchConfig = vscode.workspace.getConfiguration('workbench');
    const currentCustomizations = workbenchConfig.get<Record<string, string>>('colorCustomizations') || {};

    // Save originals on first application before modifying anything
    if (!this._applied) {
      for (const key of FULL_IDE_COLOR_KEYS) {
        if (key in currentCustomizations) {
          this._originalCustomizations[key] = currentCustomizations[key];
        }
      }
    }

    const [r, g, b] = this.parseHex(colors.primary);
    const clamp = (v: number) => Math.min(255, Math.max(0, Math.round(v)));
    const toHex = (n: number) => clamp(n).toString(16).padStart(2, '0');
    const rgbToHex = (cr: number, cg: number, cb: number) => '#' + toHex(cr) + toHex(cg) + toHex(cb);

    const isPlaying = this.stateManager.getState().playing;
    const { intensity: userIntensity } = this.getThemeSettings();
    // When playing, provide rich full color immersion; when paused, provide slightly deeper tone
    const intensity = (isPlaying ? 1.0 : 0.65) * userIntensity;

    // Deep ambient editor, terminal, panels & welcome screen background
    const editorBg = rgbToHex(10 + r * 0.24 * intensity, 10 + g * 0.24 * intensity, 14 + b * 0.24 * intensity);

    // Chrome background for left sidebar, right auxiliary bar, and title bar
    const chromeBg = rgbToHex(8 + r * 0.18 * intensity, 8 + g * 0.18 * intensity, 12 + b * 0.18 * intensity);

    // Tabs header & inactive tabs
    const tabsBg = rgbToHex(6 + r * 0.14 * intensity, 6 + g * 0.14 * intensity, 10 + b * 0.14 * intensity);

    // Active tab & elevated surfaces
    const activeTabBg = rgbToHex(14 + r * 0.30 * intensity, 14 + g * 0.30 * intensity, 18 + b * 0.30 * intensity);

    // Borders
    const borderHex = rgbToHex(10 + r * 0.40 * intensity, 10 + g * 0.40 * intensity, 14 + b * 0.40 * intensity);

    const updated: Record<string, string> = { ...currentCustomizations };
    const p = colors.primary;

    if (mode === 'full') {
      // Editor (active code file + empty editor / welcome page)
      updated['editor.background'] = editorBg;
      updated['editorGutter.background'] = editorBg;
      updated['breadcrumb.background'] = editorBg;
      updated['editorGroup.emptyBackground'] = editorBg;
      updated['welcomePage.background'] = editorBg;
      updated['welcomePage.buttonBackground'] = activeTabBg;
      updated['editor.lineHighlightBackground'] = p + '28';
      updated['editorCursor.foreground'] = p;
      updated['editorLineNumber.activeForeground'] = p;
      updated['focusBorder'] = p;

      // Primary (Left) Sidebar
      updated['sideBar.background'] = chromeBg;
      updated['sideBar.border'] = borderHex;
      updated['sideBarSectionHeader.background'] = chromeBg;
      updated['sideBarTitle.foreground'] = '#ffffff';

      // Secondary (Right) Sidebar / Auxiliary Bar
      updated['auxiliaryBar.background'] = chromeBg;
      updated['auxiliaryBar.border'] = borderHex;
      updated['auxiliaryBarSectionHeader.background'] = chromeBg;
      updated['auxiliaryBarTitle.foreground'] = '#ffffff';

      // Tabs
      updated['editorGroupHeader.tabsBackground'] = tabsBg;
      updated['tab.activeBackground'] = activeTabBg;
      updated['tab.inactiveBackground'] = tabsBg;
      updated['tab.activeBorderTop'] = p;
      updated['tab.activeForeground'] = '#ffffff';

      // Title Bar, Activity Bar & Status Bar
      updated['activityBar.background'] = chromeBg;
      updated['activityBar.activeBorder'] = p;
      updated['activityBarBadge.background'] = p;
      updated['titleBar.activeBackground'] = chromeBg;
      updated['titleBar.activeForeground'] = '#ffffff';
      updated['titleBar.inactiveBackground'] = tabsBg;
      updated['statusBar.background'] = chromeBg;
      updated['statusBar.foreground'] = '#ffffff';
      updated['statusBarItem.prominentBackground'] = p;

      // Terminal & Panels
      updated['panel.background'] = editorBg;
      updated['panel.border'] = borderHex;
      updated['terminal.background'] = editorBg;
    } else {
      // Subtle mode: Status bar, activity bar & title bar only
      updated['statusBar.background'] = chromeBg;
      updated['statusBar.foreground'] = '#ffffff';
      updated['statusBarItem.prominentBackground'] = p;
      updated['activityBar.activeBorder'] = p;
      updated['activityBarBadge.background'] = p;
      updated['titleBar.activeBackground'] = chromeBg;
      updated['titleBar.activeForeground'] = '#ffffff';

      // Restore other workbench keys
      for (const key of FULL_IDE_COLOR_KEYS) {
        if (
          key !== 'statusBar.background' &&
          key !== 'statusBar.foreground' &&
          key !== 'statusBarItem.prominentBackground' &&
          key !== 'activityBar.activeBorder' &&
          key !== 'activityBarBadge.background' &&
          key !== 'titleBar.activeBackground' &&
          key !== 'titleBar.activeForeground'
        ) {
          if (this._originalCustomizations[key] !== undefined) {
            updated[key] = this._originalCustomizations[key]!;
          } else {
            delete updated[key];
          }
        }
      }
    }

    try {
      this._applied = true;
      await workbenchConfig.update('colorCustomizations', updated, vscode.ConfigurationTarget.Global);
      log.log(`[ThemeIlluminator] Applied full song theme: ${colors.primary} (editor: ${editorBg}, chrome: ${chromeBg})`);
    } catch (err: any) {
      log.error(`[ThemeIlluminator] Failed to update workbench colors: ${err?.message || err}`);
    }
  }

  public async restoreOriginals(): Promise<void> {
    if (!this._applied) {
      return;
    }

    const workbenchConfig = vscode.workspace.getConfiguration('workbench');
    const currentCustomizations = workbenchConfig.get<Record<string, string>>('colorCustomizations') || {};
    const updated = { ...currentCustomizations };

    for (const key of FULL_IDE_COLOR_KEYS) {
      if (this._originalCustomizations[key] !== undefined) {
        updated[key] = this._originalCustomizations[key]!;
      } else {
        delete updated[key];
      }
    }

    try {
      this._applied = false;
      this._originalCustomizations = {};
      const hasAnyKeys = Object.keys(updated).length > 0;
      await workbenchConfig.update(
        'colorCustomizations',
        hasAnyKeys ? updated : undefined,
        vscode.ConfigurationTarget.Global
      );
      log.log('[ThemeIlluminator] Restored original workbench theme.');
    } catch (err: any) {
      log.error(`[ThemeIlluminator] Failed to restore colors: ${err?.message || err}`);
    }
  }

  private parseHex(hex: string): [number, number, number] {
    let clean = (hex || '').replace('#', '').trim();
    if (clean.length === 3) {
      clean = clean.split('').map((c) => c + c).join('');
    }
    const num = parseInt(clean, 16);
    if (isNaN(num)) {
      return [255, 42, 109];
    }
    return [(num >> 16) & 255, (num >> 8) & 255, num & 255];
  }

  public dispose() {
    this.restoreOriginals();
    this._onDidChangeColors.dispose();
    this._onDidChangeSettings.dispose();
    for (const d of this._disposables) {
      d.dispose();
    }
    this._disposables = [];
  }
}
