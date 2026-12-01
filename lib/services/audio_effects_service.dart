import 'package:flutter/services.dart';
import '../models/audio_settings.dart';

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
    } catch (_) {
      // Native effects are optional on platforms without the audio-effects
      // implementation; playback itself must continue uninterrupted.
    }
  }
}
