import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reads the output endpoints visible to Android and opens Android's
/// media-output panel. The OS owns the actual route switch for media playback.
class AudioOutputService {
  static const MethodChannel _channel =
      MethodChannel('com.example.loopin/audio_output');

  Future<List<Map<String, dynamic>>> availableOutputs() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const [];
    }
    try {
      final result =
          await _channel.invokeListMethod<Map<dynamic, dynamic>>(
        'getAvailableOutputs',
      );
      return (result ?? const [])
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    } on PlatformException {
      return const [];
    }
  }

  Future<bool> openSystemPicker() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('openSystemPicker') ?? false;
    } on PlatformException {
      return false;
    }
  }

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
