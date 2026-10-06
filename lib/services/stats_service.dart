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

  int _sessionAccumulatedSeconds = 0;
  DateTime _lastPositionRecorded = DateTime.now();

  /// Records active playback progress in seconds for real-time stats accumulation
  Future<void> recordActiveProgress(Duration position, Song? song) async {
    if (song == null) return;
    final now = DateTime.now();
    final elapsed = now.difference(_lastPositionRecorded).inSeconds;
    _lastPositionRecorded = now;

    // Filter out seeking or pause jumps
    if (elapsed > 0 && elapsed < 10) {
      _sessionAccumulatedSeconds += elapsed;
      if (_sessionAccumulatedSeconds % 15 == 0) {
        await _saveLocalProgress(elapsed, song);
      }
    }
  }

  Future<void> recordSongPlayed(Song song) async {
    await _saveLocalProgress(20, song, isNewPlay: true);
  }

  Future<void> _saveLocalProgress(int seconds, Song song, {bool isNewPlay = false}) async {
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      final map = raw != null ? jsonDecode(raw) as Map<String, dynamic> : <String, dynamic>{};

      final totalSeconds = (map['total_seconds'] as num?)?.toInt() ?? 0;
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);
      final lastActiveDate = map['last_active_date']?.toString() ?? '';
      var dailySeconds = (map['daily_seconds'] as num?)?.toInt() ?? 0;
      var streak = (map['streak_days'] as num?)?.toInt() ?? 1;

      if (lastActiveDate != todayStr) {
        if (lastActiveDate.isNotEmpty) {
          final lastDate = DateTime.tryParse(lastActiveDate);
          if (lastDate != null) {
            final diff = DateTime.now().difference(lastDate).inDays;
            if (diff == 1) {
              streak += 1;
            } else if (diff > 1) {
              streak = 1;
            }
          }
        }
        dailySeconds = 0;
      }

      final songPlays = Map<String, dynamic>.from(map['song_plays'] as Map? ?? {});
      if (isNewPlay) {
        final current = (songPlays[song.id] as Map?) ?? {};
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
        'streak_days': streak,
        'song_plays': songPlays,
      };

      await _storage.write(key: _localTrackingKey, value: jsonEncode(updated));
    } catch (_) {}
  }

  Future<Map<String, dynamic>> getCombinedStats() async {
    Map<String, dynamic> remote = {};
    try {
      remote = await _api.get('/listening/stats/');
      if (remote.isNotEmpty) {
        await _storage.write(key: _statsKey, value: jsonEncode(remote));
      }
    } catch (_) {}

    // Read local cache and tracking
    Map<String, dynamic> local = {};
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      if (raw != null) local = jsonDecode(raw);
    } catch (_) {}

    final localTotalSeconds = (local['total_seconds'] as num?)?.toInt() ?? 0;
    final localDailySeconds = (local['daily_seconds'] as num?)?.toInt() ?? 0;
    final localStreak = (local['streak_days'] as num?)?.toInt() ?? 1;

    final remoteHours = (remote['total_played_hours'] as num?)?.toDouble() ?? 0.0;
    final remoteDailyMins = (remote['daily_minutes'] as num?)?.toInt() ?? 0;
    final remoteStreak = (remote['listening_streak_days'] as num?)?.toInt() ?? 0;

    final localHours = (localTotalSeconds / 3600.0);
    final localDailyMins = (localDailySeconds / 60.0).round();

    final finalHours = (remoteHours > localHours ? remoteHours : localHours);
    final finalDailyMins = (remoteDailyMins > localDailyMins ? remoteDailyMins : localDailyMins);
    final finalStreak = (remoteStreak > localStreak ? remoteStreak : localStreak);

    List topSongs = remote['top_songs'] as List? ?? [];
    if (topSongs.isEmpty && local['song_plays'] is Map) {
      final songMap = Map<String, dynamic>.from(local['song_plays'] as Map);
      final list = songMap.values.whereType<Map>().toList()
        ..sort((a, b) => ((b['plays'] as num?)?.toInt() ?? 0).compareTo((a['plays'] as num?)?.toInt() ?? 0));
      topSongs = list.take(10).toList();
    }

    return {
      'total_played_hours': finalHours >= 1.0 ? finalHours.round() : (finalHours > 0 ? 1 : 0),
      'daily_minutes': finalDailyMins,
      'listening_streak_days': finalStreak > 0 ? finalStreak : 1,
      'total_plays': remote['total_plays'] ?? topSongs.length,
      'total_likes': remote['total_likes'] ?? 0,
      'top_songs': topSongs,
    };
  }
}
