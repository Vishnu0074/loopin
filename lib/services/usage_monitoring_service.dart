import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'app_storage.dart';

/// Small local usage accumulator. It never sends one request per API call.
class UsageMonitoringService with WidgetsBindingObserver {
  UsageMonitoringService._();
  static final UsageMonitoringService instance = UsageMonitoringService._();

  static const _pendingKey = 'loopin_usage_pending_v1';
  static const _flushInterval = Duration(minutes: 15);
  static const _maxPendingBatches = 4;

  final AppStorage _storage = AppStorage();
  final Map<String, dynamic> _metrics = {
    'api_requests': 0,
    'failed_requests': 0,
    'total_request_bytes': 0,
    'total_response_bytes': 0,
    'duplicate_requests': 0,
    'average_latency_ms': 0,
    'retry_count': 0,
    'cache_hits': 0,
    'cache_misses': 0,
  };
  final Map<String, Map<String, dynamic>> _screens = {};
  final Map<String, DateTime> _lastEndpointCall = {};
  final Set<String> _inFlight = {};
  int _playbackGeneration = 0;
  int? _activePlaybackGeneration;
  bool _playbackPlaying = false;
  DateTime? _playbackStartedAt;
  int _playbackElapsedSeconds = 0;
  bool _activePlaybackDirect = true;
  String _activePlaybackProvider = 'unknown';
  DateTime? _bufferingStartedAt;
  int _bufferingElapsedSeconds = 0;
  final Map<String, int> _providerSessions = {};
  final Map<String, dynamic> _playback = {
    'direct_sessions': 0,
    'proxy_sessions': 0,
    'direct_playback_seconds': 0,
    'proxy_playback_seconds': 0,
    'total_playback_seconds': 0,
    'interrupted_streams': 0,
    'buffering_seconds': 0,
    'playback_errors': 0,
    'provider_distribution': <String, int>{},
  };

  Timer? _timer;
  DateTime? _periodStart;
  String? _sessionId;
  String? _appVersion;
  Future<String?> Function()? _accessTokenProvider;
  String _apiBaseUrl = 'https://loopin-api-xuaf.onrender.com/api';
  bool _initialized = false;
  bool _flushing = false;
  int _latencyTotal = 0;

  void configure({required Future<String?> Function() accessTokenProvider, required String apiBaseUrl}) {
    _accessTokenProvider = accessTokenProvider;
    _apiBaseUrl = apiBaseUrl;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _sessionId = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random.secure().nextInt(1 << 20).toRadixString(36)}';
    try {
      _appVersion = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      _appVersion = 'unknown';
    }
    _periodStart = DateTime.now().toUtc();
    _timer = Timer.periodic(_flushInterval, (_) => unawaited(flush()));
  }

  String get platform => kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase();

  void recordDeduplicatedRequest(String method, Uri uri) {
    if (!_initialized) return;
    final screen = _screenFor(uri.path);
    final row = _screens.putIfAbsent(screen, () => {
      'screen': screen, 'requests': 0, 'response_bytes': 0,
      'failures': 0, 'duplicates': 0, 'average_loading_ms': 0,
    });
    _metrics['duplicate_requests']++;
    row['duplicates']++;
  }

  String _screenFor(String path) {
    final p = path.toLowerCase();
    if (p.contains('/music/stream')) return 'music_player';
    if (p.contains('/auth/preferences')) return 'settings';
    if (p.contains('/listening/settings')) return 'settings';
    if (p.contains('/auth/')) return 'profile';
    if (p.contains('/music/search')) return 'search';
    if (p.contains('/recommend')) return 'recommendations';
    if (p.contains('/playlists')) return 'playlists';
    if (p.contains('/listening/history') || p.contains('/listening/stats')) return 'listening_statistics';
    if (p.contains('/listening/')) return 'music_player';
    if (p.contains('/catalog/')) return 'home';
    return 'unknown';
  }

  String _normalizedEndpoint(String path) {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    const dynamicSegments = {'stream', 'download', 'users', 'playlists', 'tracks', 'songs'};
    return '/' + parts.take(5).asMap().entries.map((entry) {
      final index = entry.key;
      final part = entry.value;
      final previous = index > 0 ? parts[index - 1] : '';
      if (dynamicSegments.contains(previous) ||
          RegExp(r'^[0-9]+
  }

  bool beginApiCall(String method, Uri uri) =>
      !_inFlight.add('${method.toUpperCase()} ${_normalizedEndpoint(uri.path)}');

  void recordApiCall({
    required String method,
    required Uri uri,
    required int statusCode,
    required int durationMs,
    required int requestBytes,
    required int responseBytes,
    required Map<String, String> responseHeaders,
    bool failed = false,
    int retryCount = 0,
    bool wasInFlightDuplicate = false,
  }) {
    if (!_initialized || uri.path.contains('/monitoring/telemetry/batch/')) return;
    final now = DateTime.now().toUtc();
    final endpoint = '${method.toUpperCase()} ${_normalizedEndpoint(uri.path)}';
    _inFlight.remove(endpoint);
    final screen = _screenFor(uri.path);
    final row = _screens.putIfAbsent(screen, () => {
      'screen': screen, 'requests': 0, 'response_bytes': 0,
      'failures': 0, 'duplicates': 0, 'average_loading_ms': 0,
    });
    _metrics['api_requests']++;
    _metrics['failed_requests'] += failed || statusCode >= 400 ? 1 : 0;
    _metrics['total_request_bytes'] += max(0, requestBytes);
    _metrics['total_response_bytes'] += max(0, responseBytes);
    _metrics['retry_count'] += max(0, retryCount);
    _latencyTotal += max(0, durationMs);
    _metrics['average_latency_ms'] = (_latencyTotal / _metrics['api_requests']).round();
    row['requests']++;
    row['response_bytes'] += max(0, responseBytes);
    row['failures'] += failed || statusCode >= 400 ? 1 : 0;
    row['average_loading_ms'] = ((row['average_loading_ms'] * (row['requests'] - 1) + durationMs) / row['requests']).round();
    final previous = _lastEndpointCall[endpoint];
    if (wasInFlightDuplicate || (previous != null && now.difference(previous) <= const Duration(seconds: 3))) {
      _metrics['duplicate_requests']++;
      row['duplicates']++;
    }
    _lastEndpointCall[endpoint] = now;
    final cache = responseHeaders['x-cache-status']?.toUpperCase();
    if (cache == 'HIT') _metrics['cache_hits']++;
    if (cache == 'MISS') _metrics['cache_misses']++;
    if (_metrics['api_requests'] >= 50) unawaited(flush());
  }

  int beginPlayback({required bool direct, String provider = 'unknown'}) {
    final previous = _activePlaybackGeneration;
    if (previous != null) endPlayback(previous, interrupted: true);
    final generation = ++_playbackGeneration;
    _activePlaybackGeneration = generation;
    _activePlaybackDirect = direct;
    _activePlaybackProvider = const {'monochrome', 'youtube', 'jiosaavn'}.contains(provider) ? provider : 'unknown';
    _playbackElapsedSeconds = 0;
    _bufferingElapsedSeconds = 0;
    _bufferingStartedAt = null;
    _playbackPlaying = false;
    _playbackStartedAt = null;
    return generation;
  }

  void setPlaybackPlaying(int generation, bool playing) {
    if (_activePlaybackGeneration != generation || _playbackPlaying == playing) return;
    if (_playbackPlaying && _playbackStartedAt != null) {
      _playbackElapsedSeconds += DateTime.now().difference(_playbackStartedAt!).inSeconds;
      _playbackStartedAt = null;
    } else if (playing) {
      _playbackStartedAt = DateTime.now();
    }
    _playbackPlaying = playing;
  }

  void setPlaybackBuffering(int generation, bool buffering) {
    if (_activePlaybackGeneration != generation) return;
    if (buffering && _bufferingStartedAt == null) {
      _bufferingStartedAt = DateTime.now();
    } else if (!buffering && _bufferingStartedAt != null) {
      _bufferingElapsedSeconds += DateTime.now().difference(_bufferingStartedAt!).inSeconds;
      _bufferingStartedAt = null;
    }
  }

  void endPlayback(int generation, {bool interrupted = false, bool failed = false}) {
    if (_activePlaybackGeneration != generation) return;
    if (_playbackPlaying && _playbackStartedAt != null) {
      _playbackElapsedSeconds += DateTime.now().difference(_playbackStartedAt!).inSeconds;
    }
    _playback['${_activePlaybackDirect ? 'direct_sessions' : 'proxy_sessions'}']++;
    _playback['total_playback_seconds'] += max(0, _playbackElapsedSeconds);
    _playback[_activePlaybackDirect ? 'direct_playback_seconds' : 'proxy_playback_seconds'] += max(0, _playbackElapsedSeconds);
    if (_bufferingStartedAt != null) _bufferingElapsedSeconds += DateTime.now().difference(_bufferingStartedAt!).inSeconds;
    _playback['buffering_seconds'] += max(0, _bufferingElapsedSeconds);
    _providerSessions[_activePlaybackProvider] = (_providerSessions[_activePlaybackProvider] ?? 0) + 1;
    _playback['provider_distribution'] = Map<String, int>.from(_providerSessions);
    _playback['interrupted_streams'] += interrupted ? 1 : 0;
    _playback['playback_errors'] += failed ? 1 : 0;
    _activePlaybackGeneration = null;
    _playbackPlaying = false;
    _playbackStartedAt = null;
    if (_metrics['api_requests'] >= 50) unawaited(flush());
  }

  /// Call from playback lifecycle hooks; duration is the measured play time,
  /// never an inferred network byte count.
  void recordPlaybackSession({
    required bool direct,
    required int durationSeconds,
    bool interrupted = false,
    int bufferingSeconds = 0,
    bool failed = false,
  }) {
    if (!_initialized) return;
    _playback[direct ? 'direct_sessions' : 'proxy_sessions']++;
    _playback['total_playback_seconds'] += max(0, durationSeconds);
    _playback['interrupted_streams'] += interrupted ? 1 : 0;
    _playback['buffering_seconds'] += max(0, bufferingSeconds);
    _playback['playback_errors'] += failed ? 1 : 0;
  }

  String? get appVersion => _appVersion;

  bool get _hasData => (_metrics['api_requests'] as int) > 0 ||
      _playback.values.any((value) => value is num && value > 0);

  Future<void> flush() async {
    if (!_initialized || _flushing) return;
    if (!_hasData) {
      await _uploadPending();
      return;
    }
    _flushing = true;
    try {
      final now = DateTime.now().toUtc();
      final batch = {
        'app_version': _appVersion ?? 'unknown',
        'platform': platform,
        'session_id': _sessionId,
        'period_start': (_periodStart ?? now).toIso8601String(),
        'period_end': now.toIso8601String(),
        'metrics': Map<String, dynamic>.from(_metrics),
        'screens': _screens.values.map((row) => Map<String, dynamic>.from(row)).toList(),
        'playback': Map<String, dynamic>.from(_playback),
      };
      final pending = await _readPending();
      pending.add(batch);
      while (pending.length > _maxPendingBatches) {
        pending.removeAt(0);
      }
      await _writePending(pending);
      for (final key in _metrics.keys) {
        _metrics[key] = key == 'average_latency_ms' ? 0 : 0;
      }
      _screens.clear();
      for (final key in _playback.keys) {
        _playback[key] = key == 'provider_distribution' ? <String, int>{} : 0;
      }
      _providerSessions.clear();
      _latencyTotal = 0;
      _periodStart = now;
      await _uploadPending();
    } catch (_) {
      // Monitoring must never affect the user's current app operation.
    } finally {
      _flushing = false;
    }
  }

  Future<List<Map<String, dynamic>>> _readPending() async {
    try {
      final raw = await _storage.read(key: _pendingKey);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writePending(List<Map<String, dynamic>> batches) =>
      _storage.write(key: _pendingKey, value: jsonEncode(batches));

  Future<void> _uploadPending() async {
    final token = await _accessTokenProvider?.call();
    if (token == null || token.isEmpty) return;
    var pending = await _readPending();
    while (pending.isNotEmpty) {
      final current = pending.first;
      final attempts = (current['_attempts'] as int?) ?? 0;
      if (attempts >= 3) {
        pending.removeAt(0);
        await _writePending(pending);
        continue;
      }
      final payload = Map<String, dynamic>.from(current)..remove('_attempts');
      try {
        final response = await http.post(
          Uri.parse('$_apiBaseUrl/monitoring/telemetry/batch/'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'X-Loopin-Platform': platform,
            'X-Loopin-App-Version': _appVersion ?? 'unknown',
          },
          body: jsonEncode(payload),
        ).timeout(const Duration(seconds: 8));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          current['_attempts'] = attempts + 1;
          await _writePending(pending);
          break;
        }
        pending.removeAt(0);
        await _writePending(pending);
      } catch (_) {
        current['_attempts'] = attempts + 1;
        await _writePending(pending);
        break;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      unawaited(flush());
    }
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
).hasMatch(part) ||
          part.contains(':') ||
          part.length > 36) return ':id';
      return part;
    }).join('/');
  }

  bool beginApiCall(String method, Uri uri) =>
      !_inFlight.add('${method.toUpperCase()} ${_normalizedEndpoint(uri.path)}');

  void recordApiCall({
    required String method,
    required Uri uri,
    required int statusCode,
    required int durationMs,
    required int requestBytes,
    required int responseBytes,
    required Map<String, String> responseHeaders,
    bool failed = false,
    int retryCount = 0,
    bool wasInFlightDuplicate = false,
  }) {
    if (!_initialized || uri.path.contains('/monitoring/telemetry/batch/')) return;
    final now = DateTime.now().toUtc();
    final endpoint = '${method.toUpperCase()} ${_normalizedEndpoint(uri.path)}';
    _inFlight.remove(endpoint);
    final screen = _screenFor(uri.path);
    final row = _screens.putIfAbsent(screen, () => {
      'screen': screen, 'requests': 0, 'response_bytes': 0,
      'failures': 0, 'duplicates': 0, 'average_loading_ms': 0,
    });
    _metrics['api_requests']++;
    _metrics['failed_requests'] += failed || statusCode >= 400 ? 1 : 0;
    _metrics['total_request_bytes'] += max(0, requestBytes);
    _metrics['total_response_bytes'] += max(0, responseBytes);
    _metrics['retry_count'] += max(0, retryCount);
    _latencyTotal += max(0, durationMs);
    _metrics['average_latency_ms'] = (_latencyTotal / _metrics['api_requests']).round();
    row['requests']++;
    row['response_bytes'] += max(0, responseBytes);
    row['failures'] += failed || statusCode >= 400 ? 1 : 0;
    row['average_loading_ms'] = ((row['average_loading_ms'] * (row['requests'] - 1) + durationMs) / row['requests']).round();
    final previous = _lastEndpointCall[endpoint];
    if (wasInFlightDuplicate || (previous != null && now.difference(previous) <= const Duration(seconds: 3))) {
      _metrics['duplicate_requests']++;
      row['duplicates']++;
    }
    _lastEndpointCall[endpoint] = now;
    final cache = responseHeaders['x-cache-status']?.toUpperCase();
    if (cache == 'HIT') _metrics['cache_hits']++;
    if (cache == 'MISS') _metrics['cache_misses']++;
    if (_metrics['api_requests'] >= 50) unawaited(flush());
  }

  int beginPlayback({required bool direct, String provider = 'unknown'}) {
    final previous = _activePlaybackGeneration;
    if (previous != null) endPlayback(previous, interrupted: true);
    final generation = ++_playbackGeneration;
    _activePlaybackGeneration = generation;
    _activePlaybackDirect = direct;
    _activePlaybackProvider = const {'monochrome', 'youtube', 'jiosaavn'}.contains(provider) ? provider : 'unknown';
    _playbackElapsedSeconds = 0;
    _bufferingElapsedSeconds = 0;
    _bufferingStartedAt = null;
    _playbackPlaying = false;
    _playbackStartedAt = null;
    return generation;
  }

  void setPlaybackPlaying(int generation, bool playing) {
    if (_activePlaybackGeneration != generation || _playbackPlaying == playing) return;
    if (_playbackPlaying && _playbackStartedAt != null) {
      _playbackElapsedSeconds += DateTime.now().difference(_playbackStartedAt!).inSeconds;
      _playbackStartedAt = null;
    } else if (playing) {
      _playbackStartedAt = DateTime.now();
    }
    _playbackPlaying = playing;
  }

  void setPlaybackBuffering(int generation, bool buffering) {
    if (_activePlaybackGeneration != generation) return;
    if (buffering && _bufferingStartedAt == null) {
      _bufferingStartedAt = DateTime.now();
    } else if (!buffering && _bufferingStartedAt != null) {
      _bufferingElapsedSeconds += DateTime.now().difference(_bufferingStartedAt!).inSeconds;
      _bufferingStartedAt = null;
    }
  }

  void endPlayback(int generation, {bool interrupted = false, bool failed = false}) {
    if (_activePlaybackGeneration != generation) return;
    if (_playbackPlaying && _playbackStartedAt != null) {
      _playbackElapsedSeconds += DateTime.now().difference(_playbackStartedAt!).inSeconds;
    }
    _playback['${_activePlaybackDirect ? 'direct_sessions' : 'proxy_sessions'}']++;
    _playback['total_playback_seconds'] += max(0, _playbackElapsedSeconds);
    _playback[_activePlaybackDirect ? 'direct_playback_seconds' : 'proxy_playback_seconds'] += max(0, _playbackElapsedSeconds);
    if (_bufferingStartedAt != null) _bufferingElapsedSeconds += DateTime.now().difference(_bufferingStartedAt!).inSeconds;
    _playback['buffering_seconds'] += max(0, _bufferingElapsedSeconds);
    _providerSessions[_activePlaybackProvider] = (_providerSessions[_activePlaybackProvider] ?? 0) + 1;
    _playback['provider_distribution'] = Map<String, int>.from(_providerSessions);
    _playback['interrupted_streams'] += interrupted ? 1 : 0;
    _playback['playback_errors'] += failed ? 1 : 0;
    _activePlaybackGeneration = null;
    _playbackPlaying = false;
    _playbackStartedAt = null;
    if (_metrics['api_requests'] >= 50) unawaited(flush());
  }

  /// Call from playback lifecycle hooks; duration is the measured play time,
  /// never an inferred network byte count.
  void recordPlaybackSession({
    required bool direct,
    required int durationSeconds,
    bool interrupted = false,
    int bufferingSeconds = 0,
    bool failed = false,
  }) {
    if (!_initialized) return;
    _playback[direct ? 'direct_sessions' : 'proxy_sessions']++;
    _playback['total_playback_seconds'] += max(0, durationSeconds);
    _playback['interrupted_streams'] += interrupted ? 1 : 0;
    _playback['buffering_seconds'] += max(0, bufferingSeconds);
    _playback['playback_errors'] += failed ? 1 : 0;
  }

  String? get appVersion => _appVersion;

  bool get _hasData => (_metrics['api_requests'] as int) > 0 ||
      _playback.values.any((value) => value is num && value > 0);

  Future<void> flush() async {
    if (!_initialized || _flushing) return;
    if (!_hasData) {
      await _uploadPending();
      return;
    }
    _flushing = true;
    try {
      final now = DateTime.now().toUtc();
      final batch = {
        'app_version': _appVersion ?? 'unknown',
        'platform': platform,
        'session_id': _sessionId,
        'period_start': (_periodStart ?? now).toIso8601String(),
        'period_end': now.toIso8601String(),
        'metrics': Map<String, dynamic>.from(_metrics),
        'screens': _screens.values.map((row) => Map<String, dynamic>.from(row)).toList(),
        'playback': Map<String, dynamic>.from(_playback),
      };
      final pending = await _readPending();
      pending.add(batch);
      while (pending.length > _maxPendingBatches) {
        pending.removeAt(0);
      }
      await _writePending(pending);
      for (final key in _metrics.keys) {
        _metrics[key] = key == 'average_latency_ms' ? 0 : 0;
      }
      for (final row in _screens.values) {
        row.updateAll((key, value) => key == 'screen' ? value : 0);
      }
      for (final key in _playback.keys) {
        _playback[key] = key == 'provider_distribution' ? <String, int>{} : 0;
      }
      _providerSessions.clear();
      _latencyTotal = 0;
      _periodStart = now;
      await _uploadPending();
    } catch (_) {
      // Monitoring must never affect the user's current app operation.
    } finally {
      _flushing = false;
    }
  }

  Future<List<Map<String, dynamic>>> _readPending() async {
    try {
      final raw = await _storage.read(key: _pendingKey);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writePending(List<Map<String, dynamic>> batches) =>
      _storage.write(key: _pendingKey, value: jsonEncode(batches));

  Future<void> _uploadPending() async {
    final token = await AuthService().accessToken();
    if (token == null || token.isEmpty) return;
    var pending = await _readPending();
    while (pending.isNotEmpty) {
      try {
        final response = await http.post(
          Uri.parse('${AuthService.baseUrl}/monitoring/telemetry/batch/'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'X-Loopin-Platform': platform,
            'X-Loopin-App-Version': _appVersion ?? 'unknown',
          },
          body: jsonEncode(pending.first),
        ).timeout(const Duration(seconds: 8));
        if (response.statusCode < 200 || response.statusCode >= 300) break;
        pending.removeAt(0);
        await _writePending(pending);
      } catch (_) {
        break;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      unawaited(flush());
    }
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
