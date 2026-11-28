import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class DiagnosticFileStore {
  File? _file;
  Future<void> _pendingWrites = Future<void>.value();

  String? get filePath => _file?.path;

  Future<void> initialize(String fileName) async {
    if (_file != null) return;
    final documents = await getApplicationDocumentsDirectory();
    final logsRoot = Directory('${documents.path}/logs/loopin.logs');
    await logsRoot.create(recursive: true);
    _file = File('${logsRoot.path}/$fileName');
    if (!await _file!.exists()) await _file!.create(recursive: true);
  }

  Future<void> append(String line) async {
    final file = _file;
    if (file == null) return;
    final previous = _pendingWrites;
    final done = Completer<void>();
    _pendingWrites = done.future;
    try {
      await previous;
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
    } finally {
      done.complete();
    }
  }

  Future<void> flush() => _pendingWrites;

  Future<String> readAll() async {
    await flush();
    final file = _file;
    if (file == null || !await file.exists()) return '';
    return file.readAsString();
  }
}
