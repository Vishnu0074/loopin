/// The recommendation implementation used by Loopin.
///
/// The legacy Loopin recommendation engine remains in the repository for
/// reference, but is intentionally not selectable or used by the app.
enum RecommendationEngine { loopin, v2 }

class RecommendationEngineService {
  RecommendationEngineService._();
  static final RecommendationEngineService _instance =
      RecommendationEngineService._();
  factory RecommendationEngineService() => _instance;

  RecommendationEngine get selected => RecommendationEngine.v2;
  bool get isV2Enabled => true;

  Future<void> initialize() async {}

  /// Compatibility shim for older call sites. V2 is the only supported mode.
  @Deprecated('Loopin V2 is the only supported recommendation engine.')
  Future<void> select(RecommendationEngine engine) async {
    if (engine != RecommendationEngine.v2) {
      throw UnsupportedError('Loopin V2 is the only recommendation engine.');
    }
  }
}
