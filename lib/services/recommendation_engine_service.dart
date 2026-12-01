import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum RecommendationEngine { loopin, v2 }

class RecommendationEngineService {
  RecommendationEngineService._();
  static final RecommendationEngineService _instance =
      RecommendationEngineService._();
  factory RecommendationEngineService() => _instance;

  static const _storageKey = 'loopin_recommendation_engine';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  RecommendationEngine _selected = RecommendationEngine.loopin;
  bool _initialized = false;

  RecommendationEngine get selected => _selected;
  bool get isV2Enabled => _selected == RecommendationEngine.v2;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final value = await _storage.read(key: _storageKey);
      _selected = value == RecommendationEngine.v2.name
          ? RecommendationEngine.v2
          : RecommendationEngine.loopin;
    } catch (_) {
      _selected = RecommendationEngine.loopin;
    }
    _initialized = true;
  }

  Future<void> select(RecommendationEngine engine) async {
    await initialize();
    if (_selected == engine) return;
    _selected = engine;
    try {
      await _storage.write(key: _storageKey, value: engine.name);
    } catch (_) {
      // Keep the selected engine for this session if secure storage is unavailable.
    }
  }
}
