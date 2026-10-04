import 'package:flutter/services.dart';

class OriginIslandService {
  static const _channel = MethodChannel('com.example.loopin/origin_island');

  static Future<void> update({
    required String title,
    required String artist,
    required Duration position,
    required Duration? duration,
    required bool isPlaying,
  }) async {
    try {
      await _channel.invokeMethod<void>('update', {
        'title': title,
        'artist': artist,
        'positionMs': position.inMilliseconds,
        'durationMs': duration?.inMilliseconds ?? 0,
        'isPlaying': isPlaying,
      });
    } on MissingPluginException {
      // iOS and non-Android targets simply do not have Origin Island.
    } on PlatformException {
      // OriginOS support is best-effort and must never interrupt playback.
    }
  }

  static Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Not available outside Android.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }
}
