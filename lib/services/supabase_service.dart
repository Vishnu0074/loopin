import 'package:supabase_flutter/supabase_flutter.dart';

/// Optional Supabase connection used only for signed-in cloud features.
///
/// Loopin must remain fully usable when Supabase is not configured or offline.
class SupabaseService {
  SupabaseService._();

  static bool _initialized = false;
  static bool _initializationAttempted = false;

  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _publishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured =>
      _url.trim().isNotEmpty && _publishableKey.trim().isNotEmpty;

  static bool get isInitialized => _initialized;

  static SupabaseClient get client {
    if (!_initialized) {
      throw StateError(
        'Supabase is not initialized. Configure SUPABASE_URL and '
        'SUPABASE_PUBLISHABLE_KEY when building Loopin.',
      );
    }
    return Supabase.instance.client;
  }

  /// Missing credentials are expected in standalone/development builds.
  static Future<bool> initialize() async {
    if (_initialized) return true;
    if (_initializationAttempted) return false;
    _initializationAttempted = true;

    if (!isConfigured) return false;

    try {
      await Supabase.initialize(
        url: _url.trim(),
        publishableKey: _publishableKey.trim(),
      );
      _initialized = true;
      return true;
    } catch (_) {
      // Cloud initialization must never prevent local playback or app startup.
      return false;
    }
  }
}
