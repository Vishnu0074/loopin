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
  'terminal.background',
  'terminal.foreground', 'terminal.border', 'terminalCursor.foreground', 'terminal.selectionBackground',
  'terminal.ansiBlack', 'terminal.ansiRed', 'terminal.ansiGreen', 'terminal.ansiYellow',
  'terminal.ansiBlue', 'terminal.ansiMagenta', 'terminal.ansiCyan', 'terminal.ansiWhite',
  'terminal.ansiBrightBlack', 'terminal.ansiBrightRed', 'terminal.ansiBrightGreen', 'terminal.ansiBrightYellow',
  'terminal.ansiBrightBlue', 'terminal.ansiBrightMagenta', 'terminal.ansiBrightCyan', 'terminal.ansiBrightWhite',
  'editor.selectionBackground', 'editor.inactiveSelectionBackground', 'editor.findMatchBackground',
  'editor.findMatchHighlightBackground', 'editor.wordHighlightBackground', 'editor.wordHighlightStrongBackground',
  'editorIndentGuide.activeBackground', 'editorRuler.foreground', 'minimap.selectionHighlight',
  'editorBracketHighlight.foreground1', 'editorBracketHighlight.foreground2', 'editorBracketHighlight.foreground3',
  'editorBracketHighlight.foreground4', 'editorBracketHighlight.foreground5', 'editorBracketHighlight.foreground6',
  'editorWidget.background', 'editorSuggestWidget.background', 'input.background', 'dropdown.background',
  'button.background', 'list.activeSelectionBackground', 'list.hoverBackground', 'list.focusBackground',
  'quickInput.background', 'notifications.background', 'notificationCenterHeader.background',
  'panelTitle.activeBorder', 'panelTitle.activeForeground', 'panelTitle.inactiveForeground',
  'tab.border', 'tab.unfocusedActiveBorderTop', 'tab.unfocusedActiveForeground',
  'activityBar.foreground', 'activityBar.inactiveForeground', 'statusBarItem.hoverBackground',
  'sideBar.foreground', 'sideBarSectionHeader.foreground', 'sideBarSectionHeader.border',
  'peekView.border', 'peekViewEditor.background', 'peekViewResult.background', 'scrollbarSlider.background'
] as const;

export class ThemeIlluminator implements vscode.Disposable {
  private _applied = false;
  private _originalCustomizations: Record<string, string | undefined> = {};
  private _currentColors: ThemeColors | null = null;
  private _disposables: vscode.Disposable[] = [];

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
        if (e.affectsConfiguration('loopin.illuminateIdeTheme') || e.affectsConfiguration('loopin.illuminateMode')) {
          const config = vscode.workspace.getConfiguration('loopin');
          const enabled = config.get<boolean>('illuminateIdeTheme', false);
          if (!enabled) {
            this.restoreOriginals();
          } else if (this._currentColors) {
            this.applyTheme(this._currentColors);
          }
        }
      })
    );
  }

  public setColors(colors: ThemeColors) {
    this._currentColors = colors;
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
    const [sr, sg, sb] = this.parseHex(colors.secondary || colors.primary);
    const [dr, dg, db] = this.parseHex(colors.dark || '#09090b');
    const clamp = (v: number) => Math.min(255, Math.max(0, Math.round(v)));
    const toHex = (n: number) => clamp(n).toString(16).padStart(2, '0');
    const rgbToHex = (cr: number, cg: number, cb: number) => '#' + toHex(cr) + toHex(cg) + toHex(cb);

    const isPlaying = this.stateManager.getState().playing;
    // When playing, provide rich full color immersion; when paused, provide slightly deeper tone
    const intensity = isPlaying ? 1.0 : 0.65;

    // Deep ambient editor, terminal, panels & welcome screen background
    const editorBg = rgbToHex(dr * 0.72 + r * 0.10 * intensity, dg * 0.72 + g * 0.10 * intensity, db * 0.72 + b * 0.10 * intensity);

    // Chrome background for left sidebar, right auxiliary bar, and title bar
    const chromeBg = rgbToHex(dr * 0.88 + r * 0.06 * intensity, dg * 0.88 + g * 0.06 * intensity, db * 0.88 + b * 0.06 * intensity);

    // Tabs header & inactive tabs
    const tabsBg = rgbToHex(dr * 0.96 + sr * 0.04 * intensity, dg * 0.96 + sg * 0.04 * intensity, db * 0.96 + sb * 0.04 * intensity);

    // Active tab & elevated surfaces
    const activeTabBg = rgbToHex(dr * 0.62 + r * 0.16 * intensity, dg * 0.62 + g * 0.16 * intensity, db * 0.62 + b * 0.16 * intensity);

    // Borders
    const borderHex = rgbToHex(10 + r * 0.22 * intensity, 10 + g * 0.22 * intensity, 14 + b * 0.22 * intensity);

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
      updated['editorWidget.background'] = chromeBg;
      updated['editorSuggestWidget.background'] = chromeBg;
      updated['input.background'] = tabsBg;
      updated['dropdown.background'] = tabsBg;
      updated['button.background'] = p;
      updated['list.activeSelectionBackground'] = p + '44';
      updated['list.hoverBackground'] = p + '20';
      updated['list.focusBackground'] = p + '30';
      updated['quickInput.background'] = chromeBg;
      updated['notifications.background'] = chromeBg;
      updated['notificationCenterHeader.background'] = tabsBg;
      updated['peekView.border'] = p;
      updated['peekViewEditor.background'] = editorBg;
      updated['peekViewResult.background'] = chromeBg;
      updated['scrollbarSlider.background'] = p + '35';
      updated['editor.lineHighlightBackground'] = p + '18';
      updated['editor.selectionBackground'] = p + '38';
      updated['editor.inactiveSelectionBackground'] = p + '20';
      updated['editor.findMatchBackground'] = p + '55';
      updated['editor.findMatchHighlightBackground'] = p + '28';
      updated['editor.wordHighlightBackground'] = p + '22';
      updated['editor.wordHighlightStrongBackground'] = p + '38';
      updated['editorIndentGuide.activeBackground'] = p + '88';
      updated['editorRuler.foreground'] = p + '30';
      updated['minimap.selectionHighlight'] = p + '66';
      for (let i = 1; i <= 6; i++) updated['editorBracketHighlight.foreground' + i] = i % 2 ? p : colors.secondary;
      updated['editorCursor.foreground'] = p;
      updated['editorLineNumber.activeForeground'] = p;
      updated['focusBorder'] = p;

      // Primary (Left) Sidebar
      updated['sideBar.background'] = chromeBg;
      updated['sideBar.border'] = borderHex;
      updated['sideBarSectionHeader.background'] = chromeBg;
      updated['sideBarTitle.foreground'] = '#ffffff';
      updated['sideBar.foreground'] = '#e8e8ee';
      updated['sideBarSectionHeader.foreground'] = '#ffffff';
      updated['sideBarSectionHeader.border'] = borderHex;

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
      updated['tab.border'] = borderHex;
      updated['tab.unfocusedActiveBorderTop'] = p;
      updated['tab.unfocusedActiveForeground'] = '#d8d5dc';

      // Title Bar, Activity Bar & Status Bar
      updated['activityBar.background'] = chromeBg;
      updated['activityBar.activeBorder'] = p;
      updated['activityBar.foreground'] = '#ffffff';
      updated['activityBar.inactiveForeground'] = '#a9a4b0';
      updated['activityBarBadge.background'] = p;
      updated['titleBar.activeBackground'] = chromeBg;
      updated['titleBar.activeForeground'] = '#ffffff';
      updated['titleBar.inactiveBackground'] = tabsBg;
      updated['statusBar.background'] = chromeBg;
      updated['statusBar.foreground'] = '#ffffff';
      updated['statusBarItem.prominentBackground'] = p;
      updated['statusBarItem.hoverBackground'] = colors.secondary || p;

      // Terminal & Panels
      updated['panel.background'] = editorBg;
      updated['panel.border'] = borderHex;
      updated['panelTitle.activeBorder'] = p;
      updated['panelTitle.activeForeground'] = '#ffffff';
      updated['panelTitle.inactiveForeground'] = '#a9a4b0';
      updated['terminal.background'] = editorBg;
      updated['terminal.foreground'] = '#e8e8ee';
      updated['terminal.border'] = borderHex;
      updated['terminalCursor.foreground'] = p;
      updated['terminal.selectionBackground'] = p + '38';
      updated['terminal.ansiRed'] = p;
      updated['terminal.ansiMagenta'] = colors.secondary || p;
      updated['terminal.ansiBrightRed'] = colors.secondary || p;
      updated['terminal.ansiBrightMagenta'] = p;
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
    for (const d of this._disposables) {
      d.dispose();
    }
    this._disposables = [];
  }
}
