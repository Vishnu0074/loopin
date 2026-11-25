import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Platform-neutral key/value storage used by authentication and preferences.
/// Native platforms retain encrypted storage when the Android Keystore is
/// available, with an in-memory fallback for the current process if it is not.
class AppStorage {
  AppStorage();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final Map<String, String> _memory = <String, String>{};

  Future<String?> read({required String key}) async {
    try {
      final value = await _storage.read(key: key);
      if (value != null) {
        _memory[key] = value;
        return value;
      }
    } catch (_) {
      // Keystore/plugin failures must not block public API requests or guest
      // playback. The process-local value remains available where possible.
    }
    return _memory[key];
  }

  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      await delete(key: key);
      return;
    }
    _memory[key] = value;
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // Keep the session usable until process exit. It will not survive a
      // restart unless the platform's encrypted storage becomes available.
    }
  }

  Future<void> delete({required String key}) async {
    _memory.remove(key);
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // A stale encrypted entry cannot be read if the plugin remains broken;
      // the in-memory session is still cleared immediately.
    }
  }
}
