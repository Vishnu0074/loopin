import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'app_palette.dart';

class ThemeController extends ChangeNotifier {
  ThemeController({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _storageKey = 'loopin_theme';
  static const _customAccentKey = 'loopin_custom_accent';
  final FlutterSecureStorage _storage;
  AppPalette _palette = AppPalette.classic;
  Color _customAccent = AppPalette.defaultCustomAccent;

  AppPalette get palette => _palette;
  Color get customAccent => _customAccent;

  Future<void> load() async {
    try {
      final results = await Future.wait([
        _storage.read(key: _storageKey),
        _storage.read(key: _customAccentKey),
      ]);
      final themeId = results[0];
      final rawAccent = int.tryParse(results[1] ?? '');
      if (rawAccent != null) {
        _customAccent = Color(rawAccent);
      }
      _palette = themeId == LoopinThemeId.custom.name
          ? AppPalette.customWithAccent(_customAccent)
          : AppPalette.fromId(themeId);
    } catch (_) {
      _palette = AppPalette.classic;
    }
    notifyListeners();
  }

  Future<void> select(LoopinThemeId id) async {
    final next = id == LoopinThemeId.custom
        ? AppPalette.customWithAccent(_customAccent)
        : AppPalette.all.firstWhere((item) => item.id == id);
    if (_palette.id == next.id && _palette.accent == next.accent) return;
    _palette = next;
    notifyListeners();
    try {
      await _storage.write(key: _storageKey, value: id.name);
    } catch (_) {
      // Keep the in-memory selection for this session if persistence is unavailable.
    }
  }

  Future<void> setCustomAccent(Color color) async {
    _customAccent = color;
    _palette = AppPalette.customWithAccent(color);
    notifyListeners();
    try {
      await Future.wait([
        _storage.write(key: _storageKey, value: LoopinThemeId.custom.name),
        _storage.write(
          key: _customAccentKey,
          value: color.toARGB32().toString(),
        ),
      ]);
    } catch (_) {
      // Keep the in-memory selection for this session if persistence is unavailable.
    }
  }
}

final themeController = ThemeController();
