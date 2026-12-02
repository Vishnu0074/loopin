import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'diagnostic_file_store_stub.dart'
    if (dart.library.io) 'diagnostic_file_store_io.dart';

class LoopinDebugLog {
  final DateTime time;
  final String level;
  final String message;

  const LoopinDebugLog({
    required this.time,
    required this.level,
    required this.message,
  });
}

/// In-memory console log plus a persistent JSONL diagnostic session.
class LoopinDebugLogService extends ChangeNotifier {
  LoopinDebugLogService._();

  static final instance = LoopinDebugLogService._();
  static const _maxEntries = 5000;
  static const _maxResponseCharacters = 100000;
  static const _redacted = '[REDACTED]';

  final List<LoopinDebugLog> _logs = [];
  final DiagnosticFileStore _store = DiagnosticFileStore();
  bool _initialized = false;
  Future<void> _initialization = Future<void>.value();
  String? _sessionId;

  UnmodifiableListView<LoopinDebugLog> get logs =>
      UnmodifiableListView(_logs);
  String? get currentLogFilePath => _store.filePath;
  String? get sessionId => _sessionId;

  Future<void> initialize() {
    if (_initialized) return _initialization;
    _initialized = true;
    final now = DateTime.now();
    final stamp = '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}_'
        '${now.millisecond.toString().padLeft(3, '0')}';
    _sessionId = stamp;
    _initialization = _store.initialize('loopin_$stamp.jsonl').then((_) {
      record('session.start', {
        'session_id': stamp,
        'started_at': now.toIso8601String(),
        'platform': defaultTargetPlatform.name,
        'is_web': kIsWeb,
        'debug_mode': kDebugMode,
        'release_mode': kReleaseMode,
        'app_version': '1.0.0+1',
      });
      info('Persistent diagnostics initialized. Session: $stamp');
    }).catchError((Object error, StackTrace stack) {
      debugPrint('[Loopin][DIAGNOSTICS] File initialization failed: $error');
      debugPrintStack(stackTrace: stack);
    });
    return _initialization;
  }

  void info(String message) => _add('INFO', message);
  void success(String message) => _add('OK', message);
  void warning(String message) => _add('WARN', message);
  void error(String message) => _add('ERROR', message);

  void _add(String level, String message) {
    final now = DateTime.now();
    _logs.add(LoopinDebugLog(time: now, level: level, message: message));
    if (_logs.length > _maxEntries) {
      _logs.removeRange(0, _logs.length - _maxEntries);
    }
    debugPrint('[Loopin][$level] $message');
    record('log', {'level': level, 'message': message}, timestamp: now);
    notifyListeners();
  }

  void record(
    String event,
    Map<String, dynamic> details, {
    DateTime? timestamp,
  }) {
    final time = timestamp ?? DateTime.now();
    final row = <String, dynamic>{
      'timestamp': time.toIso8601String(),
      'epoch_ms': time.millisecondsSinceEpoch,
      'session_id': _sessionId,
      'event': event,
      'details': _sanitizeValue(details),
    };
    unawaited(_persist(row));
  }

  Future<void> _persist(Map<String, dynamic> row) async {
    try {
      await initialize();
      await _initialization;
      await _store.append(jsonEncode(row));
    } catch (error) {
      debugPrint('[Loopin][DIAGNOSTICS] Could not persist log: $error');
    }
  }

  void apiRequest({
    required String method,
    required Uri uri,
    Map<String, String>? headers,
    Object? body,
    required String source,
    int? attempt,
  }) {
    record('api.request', {
      'method': method.toUpperCase(),
      'url': _sanitizeUri(uri).toString(),
      'headers': headers ?? const <String, String>{},
      'request_body': body is String ? _sanitizeResponseBody(body) : body,
      'source': source,
      'attempt': attempt,
    });
  }

  void apiResponse({
    required String method,
    required Uri uri,
    required int statusCode,
    Map<String, String>? headers,
    String? body,
    required int durationMs,
    required String source,
    int? attempt,
  }) {
    record('api.response', {
      'method': method.toUpperCase(),
      'url': _sanitizeUri(uri).toString(),
      'status_code': statusCode,
      'response_headers': headers ?? const <String, String>{},
      'response_body': _sanitizeResponseBody(body),
      'response_body_truncated':
          (body?.length ?? 0) > _maxResponseCharacters,
      'duration_ms': durationMs,
      'source': source,
      'attempt': attempt,
      'http_success': statusCode >= 200 && statusCode < 300,
    });
  }

  void apiFailure({
    required String method,
    required Uri uri,
    required Object error,
    StackTrace? stackTrace,
    required int durationMs,
    required String source,
    int? attempt,
  }) {
    record('api.failure', {
      'method': method.toUpperCase(),
      'url': _sanitizeUri(uri).toString(),
      'error_type': error.runtimeType.toString(),
      'error': _sanitizePlainText(error.toString()),
      'stack_trace': stackTrace?.toString(),
      'duration_ms': durationMs,
      'source': source,
      'attempt': attempt,
    });
  }

  void exception(
    Object error,
    StackTrace stackTrace, {
    String source = 'uncaught',
    Map<String, dynamic>? context,
  }) {
    record('app.exception', {
      'source': source,
      'error_type': error.runtimeType.toString(),
      'error': _sanitizePlainText(error.toString()),
      'stack_trace': stackTrace.toString(),
      'context': context,
    });
    final topFrames = stackTrace
        .toString()
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .take(6)
        .join('\n');
    this.error(
      topFrames.isEmpty
          ? 'Unhandled exception ($source): $error'
          : 'Unhandled exception ($source): $error\n$topFrames',
    );
    debugPrintStack(
      stackTrace: stackTrace,
      label: '[Loopin][STACK] $source',
      maxFrames: 12,
    );
  }

  Future<void> flush() async {
    await initialize();
    await _initialization;
    await _store.flush();
  }

  void clear() {
    _logs.clear();
    notifyListeners();
    record('log.view_cleared', const {
      'note': 'In-memory view cleared; file retained',
    });
  }

  String exportText() => _logs
      .map((e) =>
          '[${e.time.toIso8601String()}] [${e.level}] ${e.message}')
      .join('\n');

  /// Export the complete persistent JSONL session, not only the in-memory view.
  Future<String> exportFullSessionText() async {
    await flush();
    return _store.readAll();
  }

  Uri _sanitizeUri(Uri uri) {
    const sensitive = {
      'token',
      'access_token',
      'refresh_token',
      'refresh',
      'access',
      'api_key',
      'apikey',
      'key',
      'authorization',
      'password',
      'signature',
      'sig',
    };
    final query = <String, String>{};
    uri.queryParameters.forEach((key, value) {
      query[key] = sensitive.contains(key.toLowerCase()) ? _redacted : value;
    });
    return uri.replace(queryParameters: query.isEmpty ? null : query);
  }

  String? _sanitizeResponseBody(String? value) {
    if (value == null) return null;
    final clipped = value.length > _maxResponseCharacters
        ? value.substring(0, _maxResponseCharacters)
        : value;
    try {
      return jsonEncode(_sanitizeValue(jsonDecode(clipped)));
    } catch (_) {
      return _sanitizePlainText(clipped);
    }
  }

  String _sanitizePlainText(String value) {
    return value
        .replaceAll(
          RegExp('Bearer [^ ]+', caseSensitive: false),
          'Bearer [REDACTED]',
        )
        .replaceAll(
          RegExp('(access_token|refresh_token|api_key|password|secret)=[^& ]+',
              caseSensitive: false),
          '[REDACTED]',
        )
        .replaceAll(
          RegExp('([?&](token|access_token|refresh_token|api_key|key|signature)=)[^& ]+',
              caseSensitive: false),
          '[REDACTED]',
        );
  }

  dynamic _sanitizeValue(dynamic value, [String? parentKey]) {
    const sensitive = {
      'authorization',
      'cookie',
      'set-cookie',
      'token',
      'access_token',
      'refresh_token',
      'dev_token',
      'refresh',
      'access',
      'password_confirm',
      'current_password',
      'new_password',
      'api_key',
      'apikey',
      'password',
      'client_secret',
      'secret',
      'private_key',
    };
    if (parentKey != null && sensitive.contains(parentKey.toLowerCase())) {
      return _redacted;
    }
    if (value is Map) {
      return value.map((key, item) => MapEntry(
            key.toString(),
            _sanitizeValue(item, key.toString()),
          ));
    }
    if (value is List) {
      return value.map((item) => _sanitizeValue(item)).toList();
    }
    if (value is String) return _sanitizePlainText(value);
    return value;
  }
}
