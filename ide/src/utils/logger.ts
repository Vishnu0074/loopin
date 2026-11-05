import * as vscode from 'vscode';

class Logger {
  private _channel?: vscode.OutputChannel;

  public init() {
    if (!this._channel) {
      this._channel = vscode.window.createOutputChannel('Loopin');
    }
  }

  public log(message: string, data?: any) {
    const time = new Date().toLocaleTimeString();
    const formatted = data !== undefined 
      ? `[${time}] ${message} ${typeof data === 'object' ? JSON.stringify(data) : data}`
      : `[${time}] ${message}`;
    
    if (this._channel) {
      this._channel.appendLine(formatted);
    }
    console.log(`[Loopin] ${message}`, data !== undefined ? data : '');
  }

  public error(message: string, data?: any) {
    this.log(`ERROR: ${message}`, data);
  }

  public show() {
    if (this._channel) {
      this._channel.show(true);
    }
  }
}

export const log = new Logger();
