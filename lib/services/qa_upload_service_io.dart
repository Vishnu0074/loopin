import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'auth_service.dart';
import 'debug_log_service.dart';

class QaUploadResult {
  final String reportId;
  final int screenshotCount;
  final bool diagnosticLogUploaded;

  const QaUploadResult({
    required this.reportId,
    required this.screenshotCount,
    required this.diagnosticLogUploaded,
  });
}

class QaUploadService {
  static const MethodChannel _channel =
      MethodChannel('com.example.loopin/qa_media');

  final AuthService _auth = AuthService();
  final LoopinDebugLogService _diagnostics = LoopinDebugLogService.instance;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> canUpload() async {
    if (!isSupported) return false;
    final user = await _auth.restore();
    if (user == null) return false;
    try {
      final access = await _auth.get('/qa/access/');
      return access['can_upload'] == true;
    } catch (_) {
      return user.isStaff;
    }
  }

  Future<QaUploadResult> upload({
    required bool fullDeviceImages,
    required int imageLimit,
    required bool includeLogs,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('QA uploads are available on Android only.');
    }
    if (!await canUpload()) {
      throw Exception('This account is not authorised for Loopin QA uploads.');
    }

    final baseUrl = AuthService.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (baseUrl.isEmpty) {
      throw Exception('The Loopin backend URL is not configured in this build.');
    }
    final token = await _auth.accessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Sign in with an authorised Loopin contributor account first.');
    }

    await _diagnostics.flush();

    final pendingFiles = <Map<String, dynamic>>[];
    if (imageLimit > 0) {
      final rawItems = await _channel.invokeListMethod<dynamic>(
            'getLatestImages',
            {'fullDevice': fullDeviceImages, 'limit': imageLimit},
          ) ??
          const [];
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final path = item['path']?.toString();
        if (path == null || path.isEmpty) continue;
        final file = File(path);
        if (!await file.exists()) continue;
        pendingFiles.add({...item, 'path': path});
      }
    }

    File? logFile;
    if (includeLogs) {
      final logPath = _diagnostics.currentLogFilePath;
      if (logPath == null || logPath.isEmpty) {
        throw Exception('No persistent diagnostic log file is available yet.');
      }
      logFile = File(logPath);
      if (!await logFile.exists() || await logFile.length() == 0) {
        throw Exception('The current diagnostic log file is empty.');
      }
    }

    if (pendingFiles.isEmpty && logFile == null) {
      throw Exception(
        imageLimit > 0
            ? 'No matching images were found on this device.'
            : 'There is nothing to upload.',
      );
    }

    final now = DateTime.now();
    final sessionId =
        _diagnostics.sessionId ?? 'qa_${now.millisecondsSinceEpoch}';
    final imageMetadata = pendingFiles
        .map((item) => {
              'name': item['name'],
              'captured_at': item['captured_at'],
              'size': item['size'],
              'mime_type': item['mime_type'],
            })
        .toList();

    final metadata = <String, dynamic>{
      'source': 'loopin_diagnose',
      'app_version': '1.0.0+1',
      'platform': defaultTargetPlatform.name,
      'uploaded_at': now.toIso8601String(),
      'image_selection': imageLimit == 0
          ? 'none'
          : fullDeviceImages
              ? 'latest_30_device_images'
              : 'latest_25_dcim_screenshots',
      'requested_image_count': imageLimit,
      'uploaded_image_count': pendingFiles.length,
      'images': imageMetadata,
      'diagnostic_log_included': logFile != null,
      'device_os_version': Platform.operatingSystemVersion,
    };

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/qa/upload/'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.fields['session_id'] = sessionId;
    request.fields['metadata'] = jsonEncode(metadata);

    for (final item in pendingFiles) {
      request.files.add(
        await http.MultipartFile.fromPath(
          'screenshots',
          item['path'] as String,
          filename: item['name']?.toString() ?? 'image.jpg',
        ),
      );
    }
    if (logFile != null) {
      request.files.add(
        await http.MultipartFile.fromPath(
          'diagnostic_log',
          logFile.path,
          filename: 'diagnostics.jsonl',
        ),
      );
    }

    http.StreamedResponse streamed;
    try {
      streamed = await request.send().timeout(const Duration(minutes: 10));
    } catch (error) {
      throw Exception('Could not upload the QA report: $error');
    }
    final responseBody = await streamed.stream
        .bytesToString()
        .timeout(const Duration(seconds: 60));
    Map<String, dynamic> responseData = {};
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is Map) {
        responseData = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // The backend may return a non-JSON error page.
    }

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final detail = responseData['detail']?.toString();
      throw Exception(
        detail?.isNotEmpty == true
            ? detail
            : 'QA upload failed (HTTP ${streamed.statusCode}).',
      );
    }

    for (final item in pendingFiles) {
      final path = item['path']?.toString();
      if (path != null) await _deleteTemporaryFile(File(path));
    }

    _diagnostics.success(
      'QA report uploaded: ${responseData['report_id'] ?? 'unknown'} '
      '(${pendingFiles.length} images, logs: ${logFile != null})',
    );

    return QaUploadResult(
      reportId: responseData['report_id']?.toString() ?? '',
      screenshotCount:
          (responseData['screenshot_count'] as num?)?.toInt() ?? pendingFiles.length,
      diagnosticLogUploaded:
          responseData['diagnostic_log_uploaded'] == true,
    );
  }

  Future<void> _deleteTemporaryFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Cache cleanup is best-effort; source gallery images are never modified.
    }
  }
}
