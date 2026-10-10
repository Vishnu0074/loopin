import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/song.dart';
import 'auth_service.dart';

class StatsService {
  static final StatsService _instance = StatsService._internal();
  factory StatsService() => _instance;
  StatsService._internal();

  final _storage = const FlutterSecureStorage();
  final _api = AuthService();
  static const _statsKey = 'loopin_cached_listening_stats';
  static const _localTrackingKey = 'loopin_local_listening_tracking';

  int _sessionAccumulatedMilliseconds = 0;
  DateTime _lastPositionRecorded = DateTime.now();
  Duration? _lastObservedPosition;

  /// Counts only forward-moving playback time, not wall-clock time while paused.
  Future<void> recordActiveProgress(Duration position, Song? song) async {
    if (song == null) return;

    final now = DateTime.now();
    final elapsed = now.difference(_lastPositionRecorded);
    final previousPosition = _lastObservedPosition;
    _lastPositionRecorded = now;
    _lastObservedPosition = position;

    if (previousPosition == null) return;
    final positionDelta = position - previousPosition;
    if (elapsed.inMilliseconds <= 0 ||
        elapsed > const Duration(seconds: 5) ||
        positionDelta <= Duration.zero ||
        positionDelta > const Duration(seconds: 10)) {
      return;
    }

    _sessionAccumulatedMilliseconds += elapsed.inMilliseconds;
    while (_sessionAccumulatedMilliseconds >= 15000) {
      _sessionAccumulatedMilliseconds -= 15000;
      await _saveLocalProgress(15, song);
    }
  }

  Future<void> recordSongPlayed(Song song) async {
    await _saveLocalProgress(0, song, isNewPlay: true);
  }

  Future<void> _saveLocalProgress(
    int seconds,
    Song song, {
    bool isNewPlay = false,
  }) async {
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      final map = raw == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayStr = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final lastActiveDate = map['last_active_date']?.toString() ?? '';
      var dailySeconds = (map['daily_seconds'] as num?)?.toInt() ?? 0;
      var dayStreak = (map['streak_days'] as num?)?.toInt() ?? 0;

      if (lastActiveDate != todayStr) {
        final lastDate = DateTime.tryParse(lastActiveDate);
        if (lastDate != null) {
          final previousDay = DateTime(lastDate.year, lastDate.month, lastDate.day);
          final difference = today.difference(previousDay).inDays;
          dayStreak = difference == 1 ? dayStreak + 1 : 1;
        } else {
          dayStreak = 1;
        }
        dailySeconds = 0;
      }

      final currentHour = DateTime(now.year, now.month, now.day, now.hour);
      final currentHourEpoch = currentHour.millisecondsSinceEpoch;
      final lastHourEpoch =
          (map['last_active_hour_epoch'] as num?)?.toInt();
      var hourStreak = (map['streak_hours'] as num?)?.toInt() ?? 0;
      if (lastHourEpoch != currentHourEpoch) {
        final hourDifference = lastHourEpoch == null
            ? 0
            : ((currentHourEpoch - lastHourEpoch) / Duration.millisecondsPerHour)
                .round();
        hourStreak = lastHourEpoch == null || hourDifference != 1
            ? 1
            : hourStreak + 1;
      }

      final totalSeconds = (map['total_seconds'] as num?)?.toInt() ?? 0;
      final songPlays = Map<String, dynamic>.from(
        map['song_plays'] as Map? ?? const {},
      );
      if (isNewPlay) {
        final current = Map<String, dynamic>.from(
          songPlays[song.id] as Map? ?? const {},
        );
        final count = (current['plays'] as num?)?.toInt() ?? 0;
        songPlays[song.id] = {
          'song_id': song.id,
          'title': song.title,
          'artist': song.artist,
          'image_url': song.imageUrl,
          'plays': count + 1,
        };
      }

      final updated = {
        'total_seconds': totalSeconds + seconds,
        'daily_seconds': dailySeconds + seconds,
        'last_active_date': todayStr,
        'streak_days': dayStreak,
        'last_active_hour_epoch': currentHourEpoch,
        'streak_hours': hourStreak,
        'song_plays': songPlays,
      };
      await _storage.write(
        key: _localTrackingKey,
        value: jsonEncode(updated),
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> getCombinedStats() async {
    var remote = <String, dynamic>{};
    try {
      remote = await _api.get('/listening/stats/');
      if (remote.isNotEmpty) {
        await _storage.write(key: _statsKey, value: jsonEncode(remote));
      }
    } catch (_) {
      // Use the last successful server snapshot if the backend is temporarily
      // unreachable; never fabricate a one-day streak for a new listener.
      try {
        final cached = await _storage.read(key: _statsKey);
        if (cached != null) {
          remote = Map<String, dynamic>.from(jsonDecode(cached) as Map);
        }
      } catch (_) {}
    }

    var local = <String, dynamic>{};
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      if (raw != null) local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}

    final localTotalSeconds = (local['total_seconds'] as num?)?.toInt() ?? 0;
    final localDailySeconds = (local['daily_seconds'] as num?)?.toInt() ?? 0;
    final localDayStreak = (local['streak_days'] as num?)?.toInt() ?? 0;
    final localHourStreak = (local['streak_hours'] as num?)?.toInt() ?? 0;

    final remoteHours =
        (remote['total_played_hours'] as num?)?.toDouble() ?? 0.0;
    final remoteDailyMins = (remote['daily_minutes'] as num?)?.toInt() ?? 0;
    final localHours = localTotalSeconds / 3600.0;
    final localDailyMins = (localDailySeconds / 60.0).round();

    final topSongs = (remote['top_songs'] as List? ?? const []).toList();
    if (topSongs.isEmpty && local['song_plays'] is Map) {
      final songMap = Map<String, dynamic>.from(local['song_plays'] as Map);
      topSongs.addAll(songMap.values.whereType<Map>().toList()
        ..sort((a, b) => ((b['plays'] as num?)?.toInt() ?? 0)
            .compareTo((a['plays'] as num?)?.toInt() ?? 0)));
      if (topSongs.length > 10) topSongs.removeRange(10, topSongs.length);
    }

    return {
      'total_played_hours': remoteHours > localHours ? remoteHours : localHours,
      'daily_minutes': remoteDailyMins > localDailyMins
          ? remoteDailyMins
          : localDailyMins,
      'listening_streak_days':
          (remote['listening_streak_days'] as num?)?.toInt() ?? localDayStreak,
      'listening_streak_hours':
          (remote['listening_streak_hours'] as num?)?.toInt() ?? localHourStreak,
      'total_plays': remote['total_plays'] ?? topSongs.length,
      'total_likes': remote['total_likes'] ?? 0,
      'top_songs': topSongs,
    };
  }
}
