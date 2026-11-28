import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/debug_log_service.dart';
import '../services/qa_upload_service.dart';
import '../theme/app_theme.dart';

class DebugConsolePage extends StatefulWidget {
  const DebugConsolePage({super.key});
  @override
  State<DebugConsolePage> createState() => _DebugConsolePageState();
}

class _DebugConsolePageState extends State<DebugConsolePage> {
  final _qa = QaUploadService();
  final _logs = LoopinDebugLogService.instance;
  String? _busyAction;
  String? _uploadProgress;

  void _show(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? Colors.red.shade800 : null,
      ));
  }

  void _startUpload({
    required String action,
    required int imageLimit,
    required bool fullDeviceImages,
    required bool includeLogs,
  }) {
    if (_busyAction != null) return;
    setState(() {
      _busyAction = action;
      _uploadProgress = 'Preparing upload…';
    });
    _show('Upload started. You can keep using Loopin.');
    unawaited(_runUpload(
      action: action,
      imageLimit: imageLimit,
      fullDeviceImages: fullDeviceImages,
      includeLogs: includeLogs,
    ));
  }

  Future<void> _runUpload({
    required String action,
    required int imageLimit,
    required bool fullDeviceImages,
    required bool includeLogs,
  }) async {
    try {
      final result = await _qa.upload(
        fullDeviceImages: fullDeviceImages,
        imageLimit: imageLimit,
        includeLogs: includeLogs,
        onProgress: (completed, total) {
          if (!mounted) return;
          setState(() => _uploadProgress = 'Uploaded $completed of $total images');
        },
      );
      if (!mounted) return;
      _show('QA report uploaded · ${result.screenshotCount} images'
          '${result.diagnosticLogUploaded ? ' · logs included' : ''}');
    } catch (error) {
      if (!mounted) return;
      _show(error.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busyAction = null;
          _uploadProgress = null;
        });
      }
    }
  }

  Widget _uploadButton(String action, String label, IconData icon,
      VoidCallback onPressed, {bool primary = false}) {
    final busy = _busyAction == action;
    final child = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy)
        const SizedBox(width: 17, height: 17,
            child: CircularProgressIndicator(strokeWidth: 2))
      else
        Icon(icon),
      const SizedBox(width: 9),
      Flexible(child: Text(busy ? 'Uploading…' : label)),
    ]);
    return SizedBox(
      width: double.infinity,
      child: primary
          ? FilledButton(onPressed: _busyAction == null ? onPressed : null, child: child)
          : OutlinedButton(onPressed: _busyAction == null ? onPressed : null, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Loopin diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Copy logs',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _logs.exportText()));
              if (mounted) _show('Logs copied to clipboard');
            },
            icon: const Icon(Icons.copy_rounded),
          ),
          IconButton(
            tooltip: 'Copy full diagnostic session',
            onPressed: () async {
              final fullSession = await _logs.exportFullSessionText();
              if (!mounted) return;
              if (fullSession.isEmpty) {
                _show('No persistent session log is available yet.', error: true);
                return;
              }
              await Clipboard.setData(ClipboardData(text: fullSession));
              if (mounted) _show('Full diagnostic session copied');
            },
            icon: const Icon(Icons.article_outlined),
          ),
          IconButton(
            tooltip: 'Clear visible logs',
            onPressed: _logs.clear,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _logs,
        builder: (context, _) {
          final entries = _logs.logs;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: AppColors.surface,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(children: [
                        Icon(Icons.cloud_upload_outlined, color: AppColors.accent),
                        SizedBox(width: 9),
                        Expanded(child: Text('Internal QA uploads',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                        Text('PRIVATE', style: TextStyle(color: AppColors.muted,
                            fontSize: 10, fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 8),
                      const Text(
                        'Images are uploaded one at a time. Original gallery files are never changed or deleted.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      _uploadButton('screenshots', 'Upload latest 25 screenshots',
                          Icons.screenshot_monitor_outlined, () => _startUpload(
                            action: 'screenshots', imageLimit: 25,
                            fullDeviceImages: false, includeLogs: false), primary: true),
                      const SizedBox(height: 8),
                      _uploadButton('full', 'Full upload · latest 30 device images',
                          Icons.cloud_upload_rounded, () => _startUpload(
                            action: 'full', imageLimit: 30,
                            fullDeviceImages: true, includeLogs: true)),
                      const SizedBox(height: 8),
                      _uploadButton('logs', 'Upload diagnostic logs only',
                          Icons.description_outlined, () => _startUpload(
                            action: 'logs', imageLimit: 0,
                            fullDeviceImages: false, includeLogs: true)),
                      if (_busyAction != null) ...[
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 6),
                        Text(_uploadProgress ?? 'Upload in progress. Keep Loopin open until it finishes.',
                            style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Expanded(child: Text('Recent diagnostics',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                Text('${entries.length} entries',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ]),
              const SizedBox(height: 8),
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No diagnostics recorded yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted)),
                )
              else
                ...entries.reversed.map((entry) {
                  final color = entry.level == 'OK'
                      ? Colors.greenAccent
                      : entry.level == 'WARN'
                          ? Colors.orangeAccent
                          : entry.level == 'ERROR'
                              ? Colors.redAccent
                              : AppColors.muted;
                  final time = '${entry.time.hour.toString().padLeft(2, '0')}:'
                      '${entry.time.minute.toString().padLeft(2, '0')}:'
                      '${entry.time.second.toString().padLeft(2, '0')}';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SelectableText.rich(TextSpan(children: [
                      TextSpan(text: '$time ', style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                      TextSpan(text: '[${entry.level}] ', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 11)),
                      TextSpan(text: entry.message, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
                    ])),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}
