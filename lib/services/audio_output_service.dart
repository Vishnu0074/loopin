import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'app_storage.dart';

/// Lists meaningful Android output choices and requests a preferred device
/// for Loopin's own just_audio/ExoPlayer playback track.
class AudioOutputService {
  static const MethodChannel _channel =
      MethodChannel('com.example.loopin/audio_output');
  static const MethodChannel _playerChannel =
      MethodChannel('com.ryanheise.just_audio.methods');
  static const String _preferredOutputKey = 'loopin_preferred_audio_output';
  final AppStorage _storage = AppStorage();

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

  Future<bool> selectOutput(int? deviceId) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final playerCount = await _playerChannel.invokeMethod<int>(
        'setPreferredAudioDevice',
        <String, dynamic>{'deviceId': deviceId},
      );
      final applied = (playerCount ?? 0) > 0;
      if (applied) {
        await _storage.write(
          key: _preferredOutputKey,
          value: deviceId?.toString(),
        );
      }
      return applied;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reapply the user's preferred route when the player screen is reopened.
  /// Device IDs are ephemeral, so clear the preference if the device vanished.
  Future<int?> restorePreferredOutput() async {
    if (!isAndroid) return null;
    final raw = await _storage.read(key: _preferredOutputKey);
    final id = int.tryParse(raw ?? '');
    if (id == null) return null;
    final outputs = await availableOutputs();
    if (!outputs.any((device) => (device['id'] as num?)?.toInt() == id)) {
      await _storage.delete(key: _preferredOutputKey);
      return null;
    }
    if (await selectOutput(id)) return id;
    await _storage.delete(key: _preferredOutputKey);
    return null;
  }

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
