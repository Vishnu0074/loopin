import * as vscode from 'vscode';
import { PlayerStateManager } from './playerStateManager';
import { ThemeColors } from './themeIlluminator';

const STAR_SIZES = [22, 18, 14] as const;
const STAR_ALPHAS = [0.95, 0.7, 0.45] as const;

export class EditorTwinkleManager implements vscode.Disposable {
  private _decorationTypes: vscode.TextEditorDecorationType[] = [];
  private _timer?: NodeJS.Timeout;
  private _colors: ThemeColors | null = null;
  private _disposables: vscode.Disposable[] = [];

  constructor(private readonly stateManager: PlayerStateManager) {
    this._disposables.push(
      this.stateManager.onDidChangeState(() => this.syncState()),
      vscode.workspace.onDidChangeConfiguration((e) => {
        if (e.affectsConfiguration('loopin.illuminateIdeTheme') || e.affectsConfiguration('loopin.illuminateMode')) {
          this.syncState();
        }
      }),
      vscode.window.onDidChangeVisibleTextEditors(() => {
        if (this.shouldTwinkle()) {
          this.renderTick();
        } else {
          this.clearAllDecorations();
        }
      })
    );
  }

  public setColors(colors: ThemeColors) {
    if (this._colors?.primary === colors.primary) {
      return;
    }
    this._colors = colors;
    this.rebuildDecorationTypes();
    this.syncState();
  }

  private shouldTwinkle(): boolean {
    const config = vscode.workspace.getConfiguration('loopin');
    const enabled = config.get<boolean>('illuminateIdeTheme', false);
    const mode = config.get<string>('illuminateMode', 'full');
    const state = this.stateManager.getState();
    return Boolean(enabled && mode === 'full' && state.track && state.playing && this._colors);
  }

  private syncState() {
    if (this.shouldTwinkle()) {
      if (this._decorationTypes.length === 0) {
        this.rebuildDecorationTypes();
      }
      if (!this._timer) {
        this.renderTick();
        this._timer = setInterval(() => this.renderTick(), 900);
      }
    } else {
      this.stopTimer();
      this.clearAllDecorations();
    }
  }

  private buildStarSvgUri(hexColor: string, size: number, alpha: number): vscode.Uri {
    const clean = hexColor.replace('#', '');
    const r = parseInt(clean.slice(0, 2), 16) || 255;
    const g = parseInt(clean.slice(2, 4), 16) || 42;
    const b = parseInt(clean.slice(4, 6), 16) || 109;
    const mid = size / 2;
    const coreRadius = Math.max(1.4, size * 0.12);
    const svg =
      `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">` +
      `<defs><radialGradient id="g" cx="50%" cy="50%" r="50%">` +
      `<stop offset="0%" stop-color="rgb(${r},${g},${b})" stop-opacity="${alpha}"/>` +
      `<stop offset="38%" stop-color="rgb(${r},${g},${b})" stop-opacity="${(alpha * 0.45).toFixed(2)}"/>` +
      `<stop offset="100%" stop-color="rgb(${r},${g},${b})" stop-opacity="0"/>` +
      `</radialGradient></defs>` +
      `<circle cx="${mid}" cy="${mid}" r="${mid}" fill="url(#g)"/>` +
      `<circle cx="${mid}" cy="${mid}" r="${coreRadius.toFixed(1)}" fill="rgba(255,255,255,${Math.min(1, alpha * 1.15).toFixed(2)})"/>` +
      `</svg>`;
    return vscode.Uri.parse(`data:image/svg+xml;utf8,${encodeURIComponent(svg)}`);
  }

  private rebuildDecorationTypes() {
    this.disposeDecorationTypes();
    if (!this._colors) {
      return;
    }
    const baseHex = this._colors.primary;
    this._decorationTypes = STAR_SIZES.map((size, idx) =>
      vscode.window.createTextEditorDecorationType({
        after: {
          contentIconPath: this.buildStarSvgUri(baseHex, size, STAR_ALPHAS[idx]),
          width: `${size}px`,
          height: `${size}px`,
          margin: '0 0 0 12px'
        },
        rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed
      })
    );
  }

  private renderTick() {
    if (!this.shouldTwinkle() || this._decorationTypes.length === 0) {
      return;
    }

    for (const editor of vscode.window.visibleTextEditors) {
      const buckets: vscode.Range[][] = this._decorationTypes.map(() => []);
      const visibleRanges = editor.visibleRanges;

      if (visibleRanges.length > 0 && editor.document.lineCount > 0) {
        const startLine = visibleRanges[0].start.line;
        const endLine = visibleRanges[visibleRanges.length - 1].end.line;
        const span = Math.max(1, endLine - startLine + 1);
        const count = Math.min(8, Math.max(3, Math.floor(span / 6)));
        const usedLines = new Set<number>();

        for (let i = 0; i < count; i++) {
          const lineNum = startLine + Math.floor(Math.random() * span);
          if (usedLines.has(lineNum) || lineNum >= editor.document.lineCount) {
            continue;
          }
          usedLines.add(lineNum);
          const line = editor.document.lineAt(lineNum);
          const endPos = line.range.end;
          const bucketIdx = Math.floor(Math.random() * buckets.length);
          buckets[bucketIdx].push(new vscode.Range(endPos, endPos));
        }
      }

      this._decorationTypes.forEach((decType, idx) => {
        editor.setDecorations(decType, buckets[idx]);
      });
    }
  }

  private clearAllDecorations() {
    for (const editor of vscode.window.visibleTextEditors) {
      for (const decType of this._decorationTypes) {
        editor.setDecorations(decType, []);
      }
    }
  }

  private stopTimer() {
    if (this._timer) {
      clearInterval(this._timer);
      this._timer = undefined;
    }
  }

  private disposeDecorationTypes() {
    this.clearAllDecorations();
    for (const decType of this._decorationTypes) {
      decType.dispose();
    }
    this._decorationTypes = [];
  }

  public dispose() {
    this.stopTimer();
    this.disposeDecorationTypes();
    for (const d of this._disposables) {
      d.dispose();
    }
    this._disposables = [];
  }
}
