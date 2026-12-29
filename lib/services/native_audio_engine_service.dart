import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

/// Dart bridge for Loopin's Android Media3 native audio engine
/// (`LoopinRenderersFactory`, `LoopinReverbAudioProcessor`, `LoopinCrossfadeController`).
class NativeAudioEngineService {
  static final NativeAudioEngineService _instance =
      NativeAudioEngineService._();
  factory NativeAudioEngineService() => _instance;
  NativeAudioEngineService._();

  static const _channel = MethodChannel('com.example.loopin/native_audio');

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> setReverb({
    required double wetMix,
    double roomSize = 0.62,
    double damping = 0.28,
    double ambience = 0.0,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setReverb', {
        'wetMix': wetMix.clamp(0.0, 1.0),
        'roomSize': roomSize.clamp(0.0, 0.95),
        'damping': damping.clamp(0.02, 0.95),
        'ambience': ambience.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  Future<void> setBalance(double balance) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setBalance', {
        'balance': balance.clamp(-1.0, 1.0),
      });
    } catch (_) {}
  }

  Future<void> setEq({
    required bool equalizerEnabled,
    required double eqIntensity,
    Map<String, double> bands = const {},
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setEq', {
        'equalizerEnabled': equalizerEnabled,
        'eqIntensity': eqIntensity.clamp(0.0, 1.0),
        'bands': bands,
      });
    } catch (_) {}
  }

  Future<void> setSpatialActive(bool active) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setSpatialActive', {
        'active': active,
      });
    } catch (_) {}
  }

  Future<void> setVolume(double volume) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setVolume', {
        'volume': volume.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  Future<void> setQueue({
    required List<String> urls,
    int startIndex = 0,
    int startPositionMs = 0,
    bool autoPlay = true,
  }) async {
    if (!isSupported || urls.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('setQueue', {
        'urls': urls,
        'startIndex': startIndex,
        'startPositionMs': startPositionMs,
        'autoPlay': autoPlay,
      });
    } catch (_) {}
  }

  Future<void> play() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('play');
    } catch (_) {}
  }

  Future<void> pause() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('pause');
    } catch (_) {}
  }

  Future<void> seek(int positionMs, {int? index}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('seek', {
        'positionMs': positionMs,
        if (index != null) 'index': index,
      });
    } catch (_) {}
  }

  Future<void> setSpeed(double speed) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setSpeed', {
        'speed': speed.clamp(0.25, 2.5),
      });
    } catch (_) {}
  }

  Future<void> crossfadeTo(
    String url, {
    int durationMs = 1800,
    int startPositionMs = 0,
  }) async {
    if (!isSupported || url.trim().isEmpty) return;
    try {
      await _channel.invokeMethod<void>('crossfadeTo', {
        'url': url,
        'durationMs': durationMs,
        'startPositionMs': startPositionMs,
      });
    } catch (_) {}
  }

  Future<void> cancelCrossfade({bool keepIncoming = false}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('cancelCrossfade', {
        'keepIncoming': keepIncoming,
      });
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getState() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getState');
      return raw;
    } catch (_) {
      return null;
    }
  }

  Future<void> release() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('release');
    } catch (_) {}
  }
}
