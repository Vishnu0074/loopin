import 'package:flutter/services.dart';
import '../models/audio_settings.dart';
import 'native_audio_engine_service.dart';

class AudioEffectsService {
  static const _channel = MethodChannel('com.example.loopin/audio_effects');

  Future<void> apply({
    required int sessionId,
    required AudioSettings settings,
    double eqIntensity = 0.0,
    double reverb = 0.0,
    double ambience = 0.0,
  }) async {
    try {
      await _channel.invokeMethod('apply', {
        'sessionId': sessionId,
        'balance': settings.balance,
        'mono': settings.mono,
        'equalizerEnabled': settings.equalizerEnabled,
        'bands': settings.equalizerBands,
        'eqIntensity': eqIntensity.clamp(0.0, 1.0),
        'reverb': reverb.clamp(0.0, 1.0),
        'ambience': ambience.clamp(0.0, 1.0),
      });
      await NativeAudioEngineService().setReverb(
        wetMix: reverb.clamp(0.0, 1.0),
        roomSize: (0.45 + ambience.clamp(0.0, 1.0) * 0.45).clamp(0.0, 0.95),
        damping: (0.42 - ambience.clamp(0.0, 1.0) * 0.25).clamp(0.02, 0.95),
        ambience: ambience.clamp(0.0, 1.0),
      );
    } catch (_) {
      // Native effects are optional on platforms without the audio-effects
      // implementation; playback itself must continue uninterrupted.
    }
  }

  Future<void> setBalance({
    required int sessionId,
    required double balance,
    bool usingNativeEngine = false,
  }) async {
    final clamped = balance.clamp(-1.0, 1.0);
    if (usingNativeEngine) {
      await NativeAudioEngineService().setBalance(clamped);
      return;
    }
    try {
      await _channel.invokeMethod('setBalance', {
        'sessionId': sessionId,
        'balance': clamped,
      });
    } catch (_) {
      // Ignore on platforms without native audio balance support.
    }
  }
}
