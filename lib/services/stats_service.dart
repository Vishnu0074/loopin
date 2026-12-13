import 'dart:async';
import 'dart:convert';

import 'app_storage.dart';

import '../models/song.dart';
import 'auth_service.dart';
import 'realtime_player_service.dart';

class StatsService {
  static final StatsService _instance = StatsService._internal();
  factory StatsService() => _instance;
  StatsService._internal();

  final _storage = AppStorage();
  final _api = AuthService();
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
  Future<void>? _pendingSyncJob;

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

      final pendingEvents = List<Map<String, dynamic>>.from(
        (map['pending_events'] as List? ?? const []).whereType<Map>().map(
          (item) => Map<String, dynamic>.from(item),
        ),
      );
      if (seconds > 0 || eventType == 'complete' || eventType == 'skip') {
        final eventId = '${now.microsecondsSinceEpoch}-${song.id.hashCode}';
        pendingEvents.add({
          'event_id': eventId,
          'song_id': song.id,
          'title': song.title,
          'artist': song.artist,
          'album': song.album ?? '',
          'event_type': eventType,
          'position_seconds': eventPositionSeconds ?? seconds.toDouble(),
          'duration_seconds': eventDurationSeconds ?? seconds.toDouble(),
          'metadata': {
            'client_event_id': eventId,
            if (sessionId != null) 'session_id': sessionId,
            'image_url': song.imageUrl,
            'genre': song.genre ?? '',
            'language': song.language ?? '',
          },
        });
      }

      final updated = {
        'total_seconds': totalSeconds + seconds,
        'daily_seconds': dailySeconds + seconds,
        'last_active_date': todayStr,
        'streak_days': dayStreak,
        'last_active_hour_epoch': currentHourEpoch,
        'streak_hours': hourStreak,
        'song_plays': songPlays,
        'daily_plays': dailyPlays,
        'pending_events': pendingEvents,
      };
      await _storage.write(
        key: _localTrackingKey,
        value: jsonEncode(updated),
      );
    } catch (_) {}
  }

  /// Queue a completion/skip marker locally. It shares the same three-minute
  /// batch upload as progress/played events instead of issuing its own request.
  Future<void> recordPlaybackMarker(
    Song song,
    String eventType, {
    double positionSeconds = 0,
    String? sessionId,
  }) async {
    if (eventType != 'complete' && eventType != 'skip') return;
    // Persist the current track's final listening segment before its terminal
    // marker so the server creates history before applying completion/skip counts.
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
  Future<void> syncPendingProgress() {
    final existing = _pendingSyncJob;
    if (existing != null) return existing;
    final job = _syncPendingProgress();
    _pendingSyncJob = job;
    return job.whenComplete(() {
      _pendingSyncJob = null;
    });
  }

  Future<void> _syncPendingProgress() async {
    await _localWriteJob;
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) return;
    // Guest listening remains local; never submit an offline queue under a
    // different account or force an unauthenticated session refresh.
    final token = await _api.accessToken();
    if (token == null || token.isEmpty) return;
    try {
      // One request per three-minute timer tick. A larger offline backlog
      // is drained gradually by subsequent ticks instead of burst-uploading.
      final raw = await _storage.read(key: _localTrackingKey);
      if (raw == null) return;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final pending = (map['pending_events'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (pending.isEmpty) return;

        // Upload in bounded batches rather than one HTTP request per 15s
        // segment. This makes recovery after days offline practical.
      final batch = pending.take(50).toList();
      final response = await _api.post('/listening/events/', {
          'events': batch.map((event) => {
            'song_id': event['song_id'],
            'title': event['title'] ?? '',
            'artist': event['artist'] ?? '',
            'album': event['album'] ?? '',
            'event_type': event['event_type']?.toString() ?? 'progress',
            'position_seconds': event['position_seconds'] ?? 0,
            'duration_seconds': event['duration_seconds'] ?? 0,
            'metadata': Map<String, dynamic>.from(
              event['metadata'] as Map? ?? const {},
            ),
          }).toList(),
        });
      final processedIds = (response['processed_ids'] as List? ?? const [])
          .map((id) => id.toString())
          .toSet();
      if (processedIds.isEmpty) return;

      final latestRaw = await _storage.read(key: _localTrackingKey);
      if (latestRaw == null) return;
      final latest = Map<String, dynamic>.from(jsonDecode(latestRaw) as Map);
      final latestPending = (latest['pending_events'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where((item) => !processedIds.contains(item['event_id']?.toString()))
          .toList();
      latest['pending_events'] = latestPending;
      await _storage.write(
        key: _localTrackingKey,
        value: jsonEncode(latest),
      );
    } catch (_) {
      // Preserve every unacknowledged event for the next resume/homepage sync.
    }
  }

  /// Poll the authenticated listening stats endpoint separately from the
  /// three-minute batched listening-event uploads.
  /// Guests are intentionally excluded because their listening data is local.
  Future<void> sendHeartbeat() async {
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) return;
    final token = await _api.accessToken();
    if (token == null || token.isEmpty) return;
    await _api.get('/listening/stats/');
  }

  Future<Map<String, dynamic>> getCombinedStats() async {
    await _localWriteJob;
    await RealtimePlayerService().initializeMode();
    var remote = <String, dynamic>{};
    try {
      if (!RealtimePlayerService().standaloneMode) {
        remote = await _api.get('/listening/stats/');
      } else {
        final cached = await _storage.read(key: _statsKey);
        if (cached != null) {
          remote = Map<String, dynamic>.from(jsonDecode(cached) as Map);
        }
      }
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
    final remoteTotalMinutes =
        (remote['total_played_minutes'] as num?)?.toInt() ??
        (remoteHours * 60).round();
    final localTotalMinutes = localTotalSeconds ~/ 60;
    final combinedTotalMinutes = remoteTotalMinutes > localTotalMinutes
        ? remoteTotalMinutes
        : localTotalMinutes;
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

    final localDailyPlays = Map<String, int>.from(
      (local['daily_plays'] as Map? ?? const {}).map(
        (k, v) => MapEntry(k.toString(), (v as num).toInt()),
      ),
    );
    if (remote['daily_plays'] is Map) {
      final remoteDaily = Map<String, int>.from(
        (remote['daily_plays'] as Map).map(
          (k, v) => MapEntry(k.toString(), (v as num).toInt()),
        ),
      );
      remoteDaily.forEach((k, v) {
        localDailyPlays[k] = (localDailyPlays[k] ?? 0) > v ? localDailyPlays[k]! : v;
      });
    }

    final finalStreak = (remote['listening_streak_days'] as num?)?.toInt() ?? localDayStreak;
    return {
      'total_played_hours': remoteHours > localHours ? remoteHours : localHours,
      'total_played_minutes': combinedTotalMinutes,
      'daily_minutes': remoteDailyMins > localDailyMins
          ? remoteDailyMins
          : localDailyMins,
      'listening_streak_days': finalStreak,
      'listening_streak_hours':
          (remote['listening_streak_hours'] as num?)?.toInt() ?? localHourStreak,
      'total_plays': remote['total_plays'] ?? topSongs.length,
      'total_likes': remote['total_likes'] ?? 0,
      'top_genre': remote['top_genre'] ?? 'Discovering',
      'genres': remote['genres'] ?? const [],
      'top_songs': topSongs,
      'daily_plays': localDailyPlays,
    };
  }
}
