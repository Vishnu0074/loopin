import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/song.dart';
import '../services/playlist_service.dart';
import '../services/home_widget_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Events
// ─────────────────────────────────────────────────────────────────────────────
sealed class HomeEvent {
  const HomeEvent();
}

/// Load stats on first open.
class HomeStarted extends HomeEvent {
  const HomeStarted();
}

/// Force-refresh (pull-to-refresh).
class HomeRefreshed extends HomeEvent {
  const HomeRefreshed();
}

// ─────────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────────
enum HomeStatus { initial, loading, success, failure }

class HomeState {
  final HomeStatus status;
  final Map<String, dynamic> stats;
  final String? errorMessage;

  /// Parsed from stats for convenience.
  final int totalPlayedHours;
  final int dailyMinutes;
  final int streakDays;
  final List<Map<String, dynamic>> topSongs;
  final Map<String, dynamic> dailyPlays;
  final int totalPlays;
  final int totalLikes;

  const HomeState({
    this.status = HomeStatus.initial,
    this.stats = const {},
    this.errorMessage,
    this.totalPlayedHours = 0,
    this.dailyMinutes = 0,
    this.streakDays = 0,
    this.topSongs = const [],
    this.dailyPlays = const {},
    this.totalPlays = 0,
    this.totalLikes = 0,
  });

  bool get isLoading => status == HomeStatus.loading;
  bool get hasData => stats.isNotEmpty;

  HomeState copyWith({
    HomeStatus? status,
    Map<String, dynamic>? stats,
    String? errorMessage,
    bool clearError = false,
    int? totalPlayedHours,
    int? dailyMinutes,
    int? streakDays,
    List<Map<String, dynamic>>? topSongs,
    Map<String, dynamic>? dailyPlays,
    int? totalPlays,
    int? totalLikes,
  }) {
    return HomeState(
      status: status ?? this.status,
      stats: stats ?? this.stats,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      totalPlayedHours: totalPlayedHours ?? this.totalPlayedHours,
      dailyMinutes: dailyMinutes ?? this.dailyMinutes,
      streakDays: streakDays ?? this.streakDays,
      topSongs: topSongs ?? this.topSongs,
      dailyPlays: dailyPlays ?? this.dailyPlays,
      totalPlays: totalPlays ?? this.totalPlays,
      totalLikes: totalLikes ?? this.totalLikes,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bloc
// ─────────────────────────────────────────────────────────────────────────────
class HomeBloc extends Bloc<HomeEvent, HomeState> {
  final PlaylistService _service;

  /// Cache guard: avoid re-fetching within 5 minutes unless forced.
  DateTime? _lastFetchedAt;

  HomeBloc(this._service) : super(const HomeState()) {
    on<HomeStarted>(_onStarted);
    on<HomeRefreshed>(_onRefreshed);
  }

  Future<void> _onStarted(HomeStarted event, Emitter<HomeState> emit) async {
    // Don't re-fetch if data is fresh (< 5 min old).
    final last = _lastFetchedAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 5) &&
        state.hasData) {
      return;
    }
    // Show spinner only when there is no cached data.
    if (!state.hasData) {
      emit(state.copyWith(status: HomeStatus.loading, clearError: true));
    }
    await _fetch(emit);
  }

  Future<void> _onRefreshed(
    HomeRefreshed event,
    Emitter<HomeState> emit,
  ) async {
    await _fetch(emit);
  }

  Future<void> _fetch(Emitter<HomeState> emit) async {
    try {
      final data = await _service.stats();
      _lastFetchedAt = DateTime.now();

      final hours = (data['total_played_hours'] as num?)?.toInt() ?? 0;
      final mins = (data['daily_minutes'] as num?)?.toInt() ?? 0;
      final streak = (data['listening_streak_days'] as num?)?.toInt() ?? 0;
      final topSongs = (data['top_songs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final dailyPlays = Map<String, dynamic>.from(
        data['daily_plays'] as Map? ?? const {},
      );
      final totalPlays = (data['total_plays'] as num?)?.toInt() ?? 0;
      final totalLikes = (data['total_likes'] as num?)?.toInt() ?? 0;

      if (!isClosed) {
        emit(
          state.copyWith(
            status: HomeStatus.success,
            stats: data,
            clearError: true,
            totalPlayedHours: hours,
            dailyMinutes: mins,
            streakDays: streak,
            topSongs: topSongs,
            dailyPlays: dailyPlays,
            totalPlays: totalPlays,
            totalLikes: totalLikes,
          ),
        );
      }

      // Update the native home-screen widget (best-effort).
      final topTrack = topSongs.isNotEmpty
          ? '${topSongs.first['title'] ?? ''} · ${topSongs.first['artist'] ?? ''}'
          : 'Keep listening on Loopin';
      final topPlays = topSongs.isNotEmpty
          ? (topSongs.first['plays']?.toString() ?? '★')
          : '★';

      await HomeWidgetService.updateStats(
        totalPlayedHours: hours,
        dailyMinutes: mins,
        listeningStreakDays: streak,
        topTrack: topTrack,
        topPlays: topPlays,
      );
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: state.hasData ? HomeStatus.success : HomeStatus.failure,
            errorMessage: e.toString(),
          ),
        );
      }
    }
  }

  /// Build a [Song] object from a raw stats map row.
  static Song songFromMap(Map<String, dynamic> item) {
    final title = item['title']?.toString() ?? 'Unknown track';
    final id = item['song_id']?.toString() ?? item['id']?.toString() ?? '';
    return Song(
      id: id.isNotEmpty ? id : 'top_${title.hashCode}',
      title: title,
      artist: item['artist']?.toString() ?? 'Unknown artist',
      imageUrl:
          item['image_url']?.toString() ?? item['imageUrl']?.toString() ?? '',
      mediaUrl: item['media_url']?.toString() ?? '',
    );
  }
}
