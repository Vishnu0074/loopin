import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'app_palette.dart';

class ThemeController extends ChangeNotifier {
  ThemeController({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _storageKey = 'loopin_theme';
  final FlutterSecureStorage _storage;
  AppPalette _palette = AppPalette.classic;
  AppPalette get palette => _palette;

  Future<void> load() async {
    try {
      _palette = AppPalette.fromId(await _storage.read(key: _storageKey));
    } catch (_) {
      _palette = AppPalette.classic;
    }
    notifyListeners();
  }

  Future<void> select(LoopinThemeId id) async {
    final next = AppPalette.all.firstWhere((item) => item.id == id);
    if (_palette.id == next.id) return;
    _palette = next;
    notifyListeners();
    try {
      await _storage.write(key: _storageKey, value: id.name);
    } catch (_) {
      // Keep the in-memory selection for this session if persistence is unavailable.
    }
  }
}

final themeController = ThemeController();
