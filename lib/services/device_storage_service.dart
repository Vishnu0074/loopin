import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'local_music_store.dart';

class DeviceStorageService {
  static const MethodChannel _channel = MethodChannel(
    'com.example.loopin/device_storage',
  );

  Future<Map<String, dynamic>> downloadUsage() async {
    if (kIsWeb) return {'bytes': 0, 'count': 0};
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'getDownloadStorageUsage',
    );
    return result ?? {'bytes': 0, 'count': 0};
  }

  Future<bool> exportBackup() async {
    if (kIsWeb) {
      throw UnsupportedError('Device backup export is available in the Android app.');
    }
    final backup = await LocalMusicStore().exportBackup();
    return await _channel.invokeMethod<bool>('exportBackup', {
      'json': const JsonEncoder.withIndent('  ').convert(backup),
    }) ?? false;
  }

  Future<bool> importBackup() async {
    if (kIsWeb) {
      throw UnsupportedError('Device backup import is available in the Android app.');
    }
    final raw = await _channel.invokeMethod<String>('importBackup');
    if (raw == null || raw.isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid Loopin backup file.');
    }
    await LocalMusicStore().importBackup(decoded);
    return true;
  }

  Future<String?> downloadAuthorizedAudio({
    required String url,
    required String fileName,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Device audio downloads are available in the Android app.');
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('Only secure HTTPS audio file URLs are supported.');
    }
    final host = uri.host.toLowerCase();
    const blockedHosts = [
      'youtube.com',
      'youtube-nocookie.com',
      'youtubei.googleapis.com',
      'googlevideo.com',
      'ytimg.com',
    ];
    if (blockedHosts.any((blocked) => host == blocked || host.endsWith('.$blocked'))) {
      throw const FormatException('YouTube streams cannot be saved as offline files.');
    }
    return await _channel.invokeMethod<String>('downloadAuthorizedAudio', {
      'url': url,
      'fileName': fileName,
    });
  }
}
