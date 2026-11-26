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
    // QA uploads are available to every signed-in Loopin account.
    return await _auth.restore() != null;
  }

  Future<QaUploadResult> upload({
    required bool fullDeviceImages,
    required int imageLimit,
    required bool includeLogs,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('QA uploads are available on Android only.');
    }
    final baseUrl = AuthService.baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (baseUrl.isEmpty) {
      throw Exception('The Loopin backend URL is not configured in this build.');
    }
    final token = await _auth.accessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Sign in to your Loopin account to upload QA files.');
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
    final totalImages = pendingFiles.length;
    Map<String, dynamic> lastResponse = {};
    var uploadedImages = 0;
    var logsUploaded = false;

    // Send exactly one image per HTTP request. Await each response before
    // starting the next request so the device and Render worker never process
    // a parallel batch of image bodies.
    final requestCount = totalImages == 0 ? 1 : totalImages;
    for (var index = 0; index < requestCount; index++) {
      final item = totalImages == 0 ? null : pendingFiles[index];
      final isLastRequest = index == requestCount - 1;
      final attachLog = logFile != null && isLastRequest;
      final imageMetadata = item == null
          ? <Map<String, dynamic>>[]
          : [
              {
                'name': item['name'],
                'captured_at': item['captured_at'],
                'size': item['size'],
                'mime_type': item['mime_type'],
              }
            ];
      final metadata = <String, dynamic>{
        'source': 'loopin_diagnose',
        'app_version': '1.0.0+1',
        'platform': defaultTargetPlatform.name,
        'uploaded_at': DateTime.now().toIso8601String(),
        'image_selection': imageLimit == 0
            ? 'none'
            : fullDeviceImages
                ? 'latest_30_device_images'
                : 'latest_25_dcim_screenshots',
        'requested_image_count': imageLimit,
        'batch_image_count': totalImages,
        'upload_sequence': index + 1,
        'upload_sequence_total': requestCount,
        'uploaded_image_count': item == null ? 0 : 1,
        'images': imageMetadata,
        'diagnostic_log_included': attachLog,
        'device_os_version': Platform.operatingSystemVersion,
      };

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/qa/upload/'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['session_id'] = sessionId;
      request.fields['metadata'] = jsonEncode(metadata);

      if (item != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'screenshots',
            item['path'] as String,
            filename: item['name']?.toString() ?? 'image.jpg',
          ),
        );
      }
      if (attachLog) {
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
        streamed = await request.send().timeout(const Duration(minutes: 3));
      } catch (error) {
        throw Exception(
          'Upload stopped at image ${uploadedImages + 1} of $totalImages: $error. '
          'Already uploaded images are retained on the server; retry to upload the remaining images.',
        );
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
              ? 'Upload stopped after $uploadedImages of $totalImages images: $detail'
              : 'Upload stopped after $uploadedImages of $totalImages images (HTTP ${streamed.statusCode}).',
        );
      }

      lastResponse = responseData;
      if (item != null) {
        uploadedImages++;
        onProgress?.call(uploadedImages, totalImages);
        final path = item['path']?.toString();
        if (path != null) await _deleteTemporaryFile(File(path));
      }
      if (attachLog) logsUploaded = responseData['diagnostic_log_uploaded'] == true;
    }

    _diagnostics.success(
      'QA session uploaded: $sessionId '
      '($uploadedImages images, logs: $logsUploaded)',
    );

    return QaUploadResult(
      reportId: lastResponse['report_id']?.toString() ?? '',
      screenshotCount: uploadedImages,
      diagnosticLogUploaded: logsUploaded,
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
