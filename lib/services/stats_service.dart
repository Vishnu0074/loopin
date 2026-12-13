import 'dart:async';
import 'dart:convert';

import 'app_storage.dart';

import '../models/song.dart';
import 'local_music_store.dart';

class StatsService {
  static final StatsService _instance = StatsService._internal();
  factory StatsService() => _instance;
  StatsService._internal();

  final _storage = AppStorage();
  static const _statsKey = 'loopin_cached_listening_stats';
  static const _localTrackingKey = 'loopin_local_listening_tracking';

  int _sessionAccumulatedMilliseconds = 0;
  int _activeSessionListenedMilliseconds = 0;
  bool _activeSessionPlayedReported = false;
  DateTime _lastPositionRecorded = DateTime.now();
  Duration? _lastObservedPosition;
  Song? _activeSong;
  String? _activeSessionId;
  Future<void> _localWriteJob = Future<void>.value();

  /// Counts only forward-moving playback time, not wall-clock time while paused.
  Future<void> recordActiveProgress(Duration position, Song? song) async {
    if (song == null) return;
    _activeSong = song;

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
    _activeSessionListenedMilliseconds += elapsed.inMilliseconds;
    while (_sessionAccumulatedMilliseconds >= 180000) {
      _sessionAccumulatedMilliseconds -= 180000;
      final eventType = !_activeSessionPlayedReported &&
              _activeSessionListenedMilliseconds >= 120000
          ? 'played'
          : 'progress';
      if (eventType == 'played') _activeSessionPlayedReported = true;
      await _saveLocalProgress(
        180,
        song,
        eventType: eventType,
        sessionId: _activeSessionId,
      );
    }
  }

  String? get activeSessionId => _activeSessionId;

  Future<void> recordSongPlayed(Song song) async {
    // Finish the previous track's sub-3-minute tail against its own session
    // before switching IDs, otherwise it could be attributed to the next song.
    final previousSong = _activeSong;
    final previousSessionId = _activeSessionId;
    final previousSeconds = _sessionAccumulatedMilliseconds ~/ 1000;
    _sessionAccumulatedMilliseconds %= 1000;
    _lastObservedPosition = null;
    _lastPositionRecorded = DateTime.now();
    if (previousSong != null && previousSeconds > 0) {
      final eventType = !_activeSessionPlayedReported &&
              _activeSessionListenedMilliseconds >= 120000
          ? 'played'
          : 'progress';
      if (eventType == 'played') _activeSessionPlayedReported = true;
      await _saveLocalProgress(
        previousSeconds,
        previousSong,
        eventType: eventType,
        sessionId: previousSessionId,
      );
    }

    _activeSong = song;
    _activeSessionId = '${DateTime.now().microsecondsSinceEpoch}-${song.id.hashCode}';
    _activeSessionListenedMilliseconds = 0;
    _activeSessionPlayedReported = false;
  }

  /// Persist any sub-3-minute tail before pause/background so it is not lost.
  Future<void> flushPendingProgress({Song? song, bool sync = false}) async {
    final activeSong = song ?? _activeSong;
    final seconds = _sessionAccumulatedMilliseconds ~/ 1000;
    _sessionAccumulatedMilliseconds %= 1000;
    _lastObservedPosition = null;
    _lastPositionRecorded = DateTime.now();
    if (activeSong != null && seconds > 0) {
      final eventType = !_activeSessionPlayedReported &&
              _activeSessionListenedMilliseconds >= 120000
          ? 'played'
          : 'progress';
      if (eventType == 'played') _activeSessionPlayedReported = true;
      await _saveLocalProgress(
        seconds,
        activeSong,
        eventType: eventType,
        sessionId: _activeSessionId,
      );
    }
    if (sync) await syncPendingProgress();
  }

  Future<void> _saveLocalProgress(
    int seconds,
    Song song, {
    String eventType = 'progress',
    String? sessionId,
    double? eventPositionSeconds,
    double? eventDurationSeconds,
  }) async {
    final write = _localWriteJob.then((_) => _saveLocalProgressNow(
          seconds,
          song,
          eventType: eventType,
          sessionId: sessionId,
          eventPositionSeconds: eventPositionSeconds,
          eventDurationSeconds: eventDurationSeconds,
        ));
    _localWriteJob = write.catchError((Object _) {});
    await write;
    // Uploads are intentionally deferred to the three-minute batch timer.
  }

  Future<void> _saveLocalProgressNow(
    int seconds,
    Song song, {
    String eventType = 'progress',
    String? sessionId,
    double? eventPositionSeconds,
    double? eventDurationSeconds,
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
      if (eventType == 'played') {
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

      final dailyPlays = Map<String, dynamic>.from(
        map['daily_plays'] as Map? ?? const {},
      );
      if (eventType == 'played') {
        final currentCount = (dailyPlays[todayStr] as num?)?.toInt() ?? 0;
        dailyPlays[todayStr] = currentCount + 1;
      }



      final updated = {
        'total_seconds': totalSeconds + seconds,
        'total_plays': ((map['total_plays'] as num?)?.toInt() ?? 0) +
            (eventType == 'played' ? 1 : 0),
        'daily_seconds': dailySeconds + seconds,
        'last_active_date': todayStr,
        'streak_days': dayStreak,
        'last_active_hour_epoch': currentHourEpoch,
        'streak_hours': hourStreak,
        'song_plays': songPlays,
        'daily_plays': dailyPlays,
      };
      await _storage.write(
        key: _localTrackingKey,
        value: jsonEncode(updated),
      );
      if (seconds > 0 || eventType == 'played' ||
          eventType == 'complete' || eventType == 'skip') {
        await LocalMusicStore().recordHistory(
          song,
          listenedSeconds: seconds,
          eventType: eventType,
        );
      }
    } catch (_) {}
  }

  /// Queue a completion/skip marker locally without making a network request.
  Future<void> recordPlaybackMarker(
    Song song,
    String eventType, {
    double positionSeconds = 0,
    String? sessionId,
  }) async {
    if (eventType != 'complete' && eventType != 'skip') return;
    // Persist the current track's final listening segment before its terminal
    // marker so local history and aggregates stay consistent.
    await flushPendingProgress(song: song);
    await _saveLocalProgress(
      0,
      song,
      eventType: eventType,
      sessionId: sessionId,
      eventPositionSeconds: positionSeconds,
      eventDurationSeconds: song.durationSeconds?.toDouble() ?? 0,
    );
  }

  /// Upload persisted listening events with stable IDs. The server
  /// deduplicates retries, making offline recovery safe.
  /// Listening history and statistics are device-owned in local-first mode.
  /// No periodic API upload or heartbeat is required to keep them accurate.
  Future<void> syncPendingProgress() async {}

  Future<void> sendHeartbeat() async {}

  /// Import the previous server aggregate once during the local-library
  /// migration. All future increments and reads remain device-owned.
  Future<void> importRemoteStatsSnapshot(Map<String, dynamic> remote) async {
    await _localWriteJob;
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      if (raw != null && raw.isNotEmpty) {
        final existing = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        if (((existing['total_seconds'] as num?)?.toInt() ?? 0) > 0 ||
            (existing['song_plays'] as Map?)?.isNotEmpty == true) {
          return;
        }
      }
      final hours = (remote['total_played_hours'] as num?)?.toDouble() ?? 0;
      final minutes = (remote['total_played_minutes'] as num?)?.toInt() ??
          (hours * 60).round();
      final dailyMinutes = (remote['daily_minutes'] as num?)?.toInt() ?? 0;
      final topSongs = (remote['top_songs'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final songPlays = <String, dynamic>{};
      for (final row in topSongs) {
        final id = row['song_id']?.toString() ?? row['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        songPlays[id] = {
          'song_id': id,
          'title': row['title']?.toString() ?? '',
          'artist': row['artist']?.toString() ?? '',
          'image_url': row['image_url']?.toString() ??
              row['imageUrl']?.toString() ?? '',
          'plays': (row['plays'] as num?)?.toInt() ?? 0,
        };
      }
      final dailyPlays = Map<String, dynamic>.from(
        remote['daily_plays'] as Map? ?? const {},
      );
      final now = DateTime.now();
      final today = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      await _storage.write(
        key: _localTrackingKey,
        value: jsonEncode({
          'total_seconds': minutes * 60,
          'total_plays': (remote['total_plays'] as num?)?.toInt() ??
              songPlays.values.fold<int>(
                0,
                (sum, row) =>
                    sum + ((row['plays'] as num?)?.toInt() ?? 0),
              ),
          'daily_seconds': dailyMinutes * 60,
          'last_active_date': dailyMinutes > 0 ? today : '',
          'streak_days':
              (remote['listening_streak_days'] as num?)?.toInt() ?? 0,
          'last_active_hour_epoch': DateTime(
            now.year, now.month, now.day, now.hour,
          ).millisecondsSinceEpoch,
          'streak_hours':
              (remote['listening_streak_hours'] as num?)?.toInt() ?? 0,
          'song_plays': songPlays,
          'daily_plays': dailyPlays,
        }),
      );
    } catch (_) {}
  }

  /// Builds the listening dashboard entirely from on-device aggregates.
  /// This is intentionally independent of Django so the home screen works offline.
  Future<Map<String, dynamic>> getCombinedStats() async {
    await _localWriteJob;
    Map<String, dynamic> local = {};
    try {
      final raw = await _storage.read(key: _localTrackingKey);
      if (raw != null && raw.isNotEmpty) {
        local = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      }
    } catch (_) {}

    final totalSeconds = (local['total_seconds'] as num?)?.toInt() ?? 0;
    final dailySeconds = (local['daily_seconds'] as num?)?.toInt() ?? 0;
    final songPlays = Map<String, dynamic>.from(
      local['song_plays'] as Map? ?? const {},
    );
    final topSongs = songPlays.values
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList()
      ..sort((a, b) =>
          ((b['plays'] as num?)?.toInt() ?? 0).compareTo(
            (a['plays'] as num?)?.toInt() ?? 0,
          ));
    if (topSongs.length > 10) topSongs.removeRange(10, topSongs.length);

    final likedSongs = await LocalMusicStore().likedSongs();
    final dailyPlays = Map<String, int>.from(
      (local['daily_plays'] as Map? ?? const {}).map(
        (key, value) => MapEntry(key.toString(), (value as num).toInt()),
      ),
    );
    final totalPlays = (local['total_plays'] as num?)?.toInt() ??
        songPlays.values.whereType<Map>().fold<int>(
          0,
          (sum, row) => sum + ((row['plays'] as num?)?.toInt() ?? 0),
        );
    final result = <String, dynamic>{
      'total_played_hours': totalSeconds / 3600,
      'total_played_minutes': totalSeconds ~/ 60,
      'daily_minutes': dailySeconds ~/ 60,
      'listening_streak_days': (local['streak_days'] as num?)?.toInt() ?? 0,
      'listening_streak_hours': (local['streak_hours'] as num?)?.toInt() ?? 0,
      'total_plays': totalPlays,
      'total_likes': likedSongs.length,
      'top_genre': 'Discovering',
      'genres': const [],
      'top_songs': topSongs,
      'daily_plays': dailyPlays,
    };
    await _storage.write(key: _statsKey, value: jsonEncode(result));
    return result;
  }
}
