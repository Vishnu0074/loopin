import 'dart:async';
import 'dart:convert';
import 'dart:math' show sin;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:share_plus/share_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/auth_service.dart';
import '../services/monochrome_api.dart';
import '../services/track_normalizer.dart';
import '../services/youtube_music_service.dart';
import '../theme/app_theme.dart';
import '../widgets/loopin_snackbar.dart';

class ListenTogetherPage extends StatefulWidget {
  const ListenTogetherPage({super.key});

  @override
  State<ListenTogetherPage> createState() => _ListenTogetherPageState();
}

class _ListenTogetherPageState extends State<ListenTogetherPage> {
  final _auth = AuthService();
  final _api = MonochromeApi();
  final _audio = GlobalAudioService();
  final _codeInput = TextEditingController();
  final _searchInput = TextEditingController();
  final _codeFocusNode = FocusNode();

  WebSocketChannel? _socket;
  Completer<void>? _welcomeCompleter;
  StreamSubscription? _messages;
  StreamSubscription? _playerStates;
  StreamSubscription? _indices;
  StreamSubscription? _seeks;
  StreamSubscription? _queues;
  StreamSubscription? _repeats;
  StreamSubscription? _systemAudioFrames;
  static const MethodChannel _systemAudio = MethodChannel(
    "com.example.loopin/system_audio",
  );
  static const EventChannel _systemAudioEvents = EventChannel(
    "com.example.loopin/system_audio_events",
  );
  bool _sharingSystemAudio = false;
  AudioPlayer? _listener;
  Timer? _clockSyncTimer;
  Timer? _controlTimer;
  Timer? _presenceTimer;

  int _serverClockOffsetMs = 0;
  int _roundTripMs = 0;
  int _pendingPcmCalls = 0;
  bool _hasClockOffset = false;
  bool _pausedMainAudio = false;
  int _stateApplyGeneration = 0;
  int _queueIndex = 0;
  final Map<String, String> _resolvedStreams = {};
  bool? _lastSentPlaying;
  String _lastSentQueueKey = '';
  String? _loadingTrackId;
  Future<void>? _loadingTrackFuture;

  String? _code;
  String? _error;
  String? _selfUsername;
  bool _host = false;
  bool _isCoHost = false;
  bool get _canControl => _host || _isCoHost;
  bool _connected = false;
  bool _busy = false;
  bool _searching = false;
  bool _playing = false;

  List<Song> _queue = [];
  List<Song> _results = [];
  List<Map<String, dynamic>> _suggestions = [];
  List<Map<String, dynamic>> _participants = [];
  Song? _current;
  String? _listenerTrackId;
  int _revision = 0;

  // UI state
  int _entryMode = 0; // 0 = Join, 1 = Host
  int _roomTab = 0; // 0 = Queue, 1 = Suggestions, 2 = Search

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _systemAudioFrames = _systemAudioEvents.receiveBroadcastStream().listen(
        (frame) {
          if (_sharingSystemAudio &&
              _host &&
              _connected &&
              frame is Uint8List) {
            _socket?.sink.add(frame);
          }
        },
        onError: (Object error) {
          if (mounted) {
            setState(() => _error = "System audio capture failed: $error");
          }
        },
      );
    }
    _playerStates = _audio.playerStateStream.listen((s) {
      if (_host && _connected && mounted) {
        setState(() => _playing = s.playing);
        if (_lastSentPlaying != s.playing) {
          _lastSentPlaying = s.playing;
          unawaited(_publishPlayPause(s.playing));
        }
      }
    });
    _indices = _audio.currentIndexStream.listen((_) {
      if (_host && _connected) {
        unawaited(_publishTrackChanged());
      }
    });
    _seeks = _audio.seekEventStream.listen((position) {
      if (_host && _connected) {
        _publishSeek(position);
      }
    });
    _queues = _audio.queueStream.listen((queue) {
      if (_host && _connected) {
        _publishQueueIfChanged(queue);
      }
    });
    _repeats = _audio.repeatEventStream.listen((_) {
      if (_host && _connected) {
        _publishSeek(Duration.zero);
      }
    });
  }

  @override
  void dispose() {
    _clockSyncTimer?.cancel();
    _controlTimer?.cancel();
    _messages?.cancel();
    _socket?.sink.close();
    _playerStates?.cancel();
    _indices?.cancel();
    _seeks?.cancel();
    _queues?.cancel();
    _repeats?.cancel();
    _systemAudioFrames?.cancel();
    _presenceTimer?.cancel();
    _systemAudio.invokeMethod<void>("stopCapture");
    _systemAudio.invokeMethod<void>("stopPcm");
    _listener?.dispose();
    _codeInput.dispose();
    _searchInput.dispose();
    _codeFocusNode.dispose();
    super.dispose();
  }

  String _friendlyError(dynamic e, [String? code]) {
    final msg = e.toString();
    if (msg.contains('Sign in to') ||
        msg.contains('sign in') ||
        msg.contains('credentials were not provided') ||
        msg.contains('4401') ||
        msg.contains('401')) {
      return 'Please sign in to join or host a listening room.';
    }
    if (msg.contains('4404') ||
        msg.contains('404') ||
        msg.contains('not found') ||
        msg.contains('closed') ||
        msg.contains('rejected')) {
      return code != null
          ? 'Room "$code" was not found or has already ended.'
          : 'Room not found or has already ended.';
    }
    if (msg.contains('TimeoutException') || msg.contains('timed out')) {
      return 'Connection timed out. The server took too long to respond.';
    }
    if (msg.contains('WebSocketException') ||
        msg.contains('WebSocketChannelException') ||
        msg.contains('SocketException') ||
        msg.contains('failed to connect')) {
      return code != null
          ? 'Could not connect to room "$code". The room may no longer exist or the server is unavailable.'
          : 'Could not connect to the room server. Please check your internet connection.';
    }
    return msg.replaceFirst(
      RegExp(r'^(Exception|StateError|AuthException):\s*'),
      '',
    );
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var token = await _auth.accessToken();
      if (token == null || token.isEmpty) {
        throw StateError('Please sign in to host a listening room.');
      }
      await _auth.refreshAccessToken();
      final data = await _auth.post('/listen-together/rooms/', {});
      final code = data['code']?.toString() ?? '';
      if (code.isEmpty) throw StateError('Failed to allocate room code.');
      await _connect(code);
    } catch (e) {
      if (mounted) {
        final friendly = _friendlyError(e);
        setState(() => _error = friendly);
        CustomSnackBar.show(context, message: friendly, isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _join() async {
    if (_busy) return;
    final code = _codeInput.text.trim().toUpperCase();
    if (code.length != 6) {
      const msg = 'Please enter a 6-character room code.';
      setState(() => _error = msg);
      CustomSnackBar.show(context, message: msg, isError: true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var token = await _auth.accessToken();
      if (token == null || token.isEmpty) {
        throw StateError('Please sign in to join a listening room.');
      }
      await _auth.refreshAccessToken();

      // Pre-check room existence via REST API to catch 404 or inactive rooms cleanly
      try {
        await _auth.get('/listen-together/rooms/$code/');
      } on AuthException catch (ae) {
        if (ae.statusCode == 404) {
          throw StateError('Room "$code" was not found or has already ended.');
        } else if (ae.statusCode == 401) {
          throw StateError('Your session has expired. Please sign in again.');
        }
        rethrow;
      }

      await _connect(code);
    } catch (e) {
      if (mounted) {
        final friendly = _friendlyError(e, code);
        setState(() => _error = friendly);
        CustomSnackBar.show(context, message: friendly, isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _connect(String code) async {
    var token = await _auth.accessToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in to use Listen Together.');
    }
    await _auth.refreshAccessToken();
    token = await _auth.accessToken() ?? token;
    _selfUsername = (await _auth.restore())?.username;

    final base = Uri.parse(AuthService.baseUrl);
    final uri = Uri(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '/ws/listen-together/$code/',
      queryParameters: {'token': token},
    );
    final channel = WebSocketChannel.connect(uri);
    await channel.ready.timeout(const Duration(seconds: 12));
    await _messages?.cancel();
    await _socket?.sink.close();
    _socket = channel;
    _code = code;
    _welcomeCompleter = Completer<void>();
    _messages = channel.stream.listen(
      (raw) {
        unawaited(_onMessage(raw));
      },
      onError: (Object error) {
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) {
          _welcomeCompleter!.completeError(error);
        }
        if (mounted) {
          final friendly = _friendlyError(error, code);
          setState(() {
            _connected = false;
            _error = friendly;
          });
          CustomSnackBar.show(context, message: friendly, isError: true);
        }
      },
      onDone: () {
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) {
          _welcomeCompleter!.completeError(
            StateError('Room connection was rejected or closed by host.'),
          );
        }
        if (mounted) {
          setState(() => _connected = false);
        }
      },
    );
    try {
      await _welcomeCompleter!.future.timeout(const Duration(seconds: 8));
    } catch (_) {
      await channel.sink.close();
      await _messages?.cancel();
      _messages = null;
      _socket = null;
      _welcomeCompleter = null;
      _code = null;
      rethrow;
    }
    if (mounted) {
      setState(() {
        _connected = true;
        _error = null;
      });
      CustomSnackBar.show(context, message: 'Connected to room $code');
    }
    if (_host) {
      unawaited(_publishInitialState());
    }
    _sendClockPing();
    _clockSyncTimer?.cancel();
    _clockSyncTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _sendClockPing(),
    );
    // Keep presence alive; the server expires clients after 35 seconds.
    _presenceTimer?.cancel();
    _send({'action': 'presence'});
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _send({'action': 'presence'}),
    );
  }

  int _int(dynamic value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  void _sendClockPing() {
    _send({
      'action': 'ping',
      'client_time_ms': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Song? _song(dynamic value) =>
      value is Map ? Song.fromJson(Map<String, dynamic>.from(value)) : null;

  List<Song> _songs(dynamic value) => value is List
      ? value
            .whereType<Map>()
            .map((e) => Song.fromJson(Map<String, dynamic>.from(e)))
            .toList()
      : <Song>[];

  void _send(Map<String, dynamic> value) {
    if (_socket != null && _connected) {
      _socket!.sink.add(jsonEncode(value));
    }
  }

  Future<void> _onMessage(dynamic raw) async {
    if (raw is Uint8List && !_host) {
      if (_pendingPcmCalls >= 2) return;
      _pendingPcmCalls++;
      unawaited(
        _systemAudio
            .invokeMethod<void>("playPcm", raw)
            .catchError((Object e) => debugPrint("PCM playback failed: $e"))
            .whenComplete(() {
              if (_pendingPcmCalls > 0) _pendingPcmCalls--;
            }),
      );
      return;
    }
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final data = Map<String, dynamic>.from(decoded);
      final type = data['type'];
      if (type == 'pong') {
        final sent = _int(data['client_time_ms']);
        final received = DateTime.now().millisecondsSinceEpoch;
        final server = _int(data['server_time_ms']);
        if (sent > 0 && server > 0 && received >= sent) {
          final rtt = received - sent;
          final estimate = server - ((sent + received) ~/ 2);
          _roundTripMs = _hasClockOffset
              ? ((_roundTripMs * 3) + rtt) ~/ 4
              : rtt;
          _serverClockOffsetMs = _hasClockOffset
              ? ((_serverClockOffsetMs * 3) + estimate) ~/ 4
              : estimate;
          _hasClockOffset = true;
          if (mounted) setState(() {});
        }
        return;
      }
      if (type == 'welcome') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        final isHost = data['is_host'] == true;
        final nextQueue = _songs(state['queue']);
        final nextCurrent = _song(state['track']);
        final nextPlaying = state['playing'] == true;
        final nextRevision = _int(state['revision']);
        final nextQueueIndex = _int(state['current_index']);

        _connected = true;
        _host = isHost;
        _isCoHost =
            data['is_co_host'] == true ||
            data['can_control'] == true ||
            data['role'] == 'co_host';
        _code = data['code']?.toString() ?? _code;
        _queue = nextQueue;
        _current = nextCurrent;
        _playing = nextPlaying;
        _revision = nextRevision;
        _queueIndex = nextQueueIndex;

        if (mounted) {
          setState(() {
            _suggestions = List<Map<String, dynamic>>.from(
              data['suggestions'] ?? [],
            );
            _participants = (data['participants'] as List? ?? [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          });
        }
        _sendClockPing();
        // Quick burst of pings to converge clock offset immediately after join.
        Timer(const Duration(milliseconds: 200), () {
          if (_connected && mounted) _sendClockPing();
        });
        Timer(const Duration(milliseconds: 500), () {
          if (_connected && mounted) _sendClockPing();
        });
        _preloadUpcoming(_queue, _queueIndex);
        if (_current != null && !_host) {
          unawaited(_applyState(state, _int(state['server_time_ms'])));
        }
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) {
          _welcomeCompleter!.complete();
        }
      } else if (type == 'playback' || type == 'snapshot') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        if (_int(state['revision']) <= _revision) return;
        _revision = _int(state['revision']);
        final nextCurrent = _song(state['track']);
        final nextPlaying = state['playing'] == true;
        final nextQueue = _songs(state['queue']);
        final nextQueueIndex = _int(state['current_index']);
        final prevCurrentId = _current?.id;
        if (mounted) {
          setState(() {
            _current = nextCurrent;
            _playing = nextPlaying;
            if (nextQueue.isNotEmpty) _queue = nextQueue;
            _queueIndex = nextQueueIndex;
          });
        }
        _preloadUpcoming(_queue, _queueIndex);
        final target = type == 'playback'
            ? _int(data['target_epoch_ms'] ?? state['target_epoch_ms'])
            : _int(state['server_time_ms']);
        if (!_host) {
          unawaited(_applyState(state, target));
        } else if (type == 'playback') {
          unawaited(
            _applyHostRemotePlayback(
              nextCurrent: nextCurrent,
              prevCurrentId: prevCurrentId,
              nextPlaying: nextPlaying,
              nextQueueIndex: nextQueueIndex,
            ),
          );
        }
      } else if (type == 'queue_update') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        _revision = _int(state['revision']);
        if (mounted) {
          setState(() {
            _queue = _songs(state['queue']);
            _queueIndex = _int(state['current_index']);
          });
        }
        _preloadUpcoming(_queue, _queueIndex);
      } else if (type == 'participants_update') {
        final nextParticipants = (data['participants'] as List? ?? [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final selfUsername = _selfUsername;
        final selfCoHost = data['is_co_host'] == true ||
            data['can_control'] == true ||
            (selfUsername != null &&
                nextParticipants.any(
                  (p) =>
                      p['username']?.toString() == selfUsername &&
                      _isParticipantCoHost(p),
                ));
        if (mounted) {
          setState(() {
            _participants = nextParticipants;
            if (!_host) _isCoHost = selfCoHost;
          });
        }
      } else if (type == 'role_update') {
        final nextCoHost =
            data['is_co_host'] == true ||
            data['can_control'] == true ||
            data['role'] == 'co_host';
        final nextParticipants = data['participants'] is List
            ? (data['participants'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : null;
        if (mounted) {
          setState(() {
            if (!_host) _isCoHost = nextCoHost;
            if (nextParticipants != null) _participants = nextParticipants;
          });
          if (!_host) {
            CustomSnackBar.show(
              context,
              message: nextCoHost
                  ? 'Host granted you playback control'
                  : 'Host removed your playback control',
            );
          }
        }
      } else if (type == 'suggestions' || type == 'suggestion_decided') {
        if (mounted) {
          setState(
            () => _suggestions = List<Map<String, dynamic>>.from(
              data['suggestions'] ?? [],
            ),
          );
        }
      } else if (type == 'room_ended') {
        await _leave(localOnly: true);
        if (mounted) {
          setState(() => _error = 'The host ended this room.');
          CustomSnackBar.show(context, message: 'The host ended this room.');
        }
      } else if (type == 'error' && mounted) {
        final msg = data['message']?.toString() ?? 'An error occurred';
        setState(() => _error = msg);
        CustomSnackBar.show(context, message: msg, isError: true);
      }
    } catch (e) {
      debugPrint('Listen Together message error: $e');
    }
  }

  Future<String?> _resolveDirectStream(Song song) async {
    final direct = await _api.resolveStream(song);
    if (direct != null && direct.isNotEmpty) return direct;

    // Match by normalized title + artist so we don't pick an unrelated track.
    final rawTitle = TrackNormalizer.unescapeHtml(song.title);
    final cleanTitle = TrackNormalizer.normalizeTitle(rawTitle);
    final titleQuery = cleanTitle.isNotEmpty ? cleanTitle : rawTitle;
    final rawArtist = TrackNormalizer.unescapeHtml(
      song.artist,
    ).split('•').first.trim();
    final cleanArtist = TrackNormalizer.primaryArtist(rawArtist);
    final artistTokens = TrackNormalizer.extractArtistTokens(rawArtist).toSet();

    if (titleQuery.isNotEmpty) {
      var candidates = await _api.search(
        '$titleQuery $cleanArtist'.trim(),
        pages: 1,
        limit: 5,
      );
      if (candidates.isEmpty && cleanArtist.isNotEmpty) {
        candidates = await _api.search(titleQuery, pages: 1, limit: 5);
      }
      Song? best;
      var bestScore = 0;
      for (final candidate in candidates) {
        final cTitle = TrackNormalizer.normalizeTitle(candidate.title);
        var score = 0;
        if (cleanTitle.isNotEmpty && cTitle == cleanTitle) {
          score += 3;
        } else if (cleanTitle.isNotEmpty &&
            (cTitle.contains(cleanTitle) || cleanTitle.contains(cTitle))) {
          score += 1;
        }
        final cArtists = TrackNormalizer.extractArtistTokens(
          candidate.artist,
        ).toSet();
        if (artistTokens.isNotEmpty &&
            cArtists.intersection(artistTokens).isNotEmpty) {
          score += 2;
        }
        if (score > bestScore) {
          bestScore = score;
          best = candidate;
        }
      }
      if (best != null) {
        final resolved = await _api.resolveStream(best);
        if (resolved != null && resolved.isNotEmpty) return resolved;
      }
    }

    // For YouTube Music tracks without a matching catalog entry, resolve directly.
    if (song.id.startsWith('ytm:')) {
      final videoId = song.id.substring(4).trim();
      if (videoId.isNotEmpty) {
        final ytUrl = await YouTubeMusicService().resolveStream(videoId);
        if (ytUrl != null && ytUrl.isNotEmpty) return ytUrl;
      }
    }
    return null;
  }

  Future<String?> _resolveListenerStreamUrl(Song song) async {
    final direct =
        _resolvedStreams.remove(song.id) ?? await _resolveDirectStream(song);
    if (direct == null || direct.isEmpty) return null;
    if (!kIsWeb) return direct;
    final token = await _auth.accessToken();
    if (token == null || token.isEmpty) return direct;
    return Uri.parse(
      '${AuthService.baseUrl}/catalog/music/stream/${Uri.encodeComponent(song.id)}/',
    ).replace(queryParameters: {'proxy': '1', 'token': token}).toString();
  }

  Future<void> _applyState(
    Map<String, dynamic> state,
    int targetEpochMs,
  ) async {
    if (_host) return;
    final song = _song(state['track']);
    if (song == null) return;
    final generation = ++_stateApplyGeneration;

    final player = _listener ??= AudioPlayer();

    // Pause immediately on pause events so listener doesn't lag behind host.
    if (state['playing'] != true && player.playing) {
      unawaited(player.pause());
    }

    // Pause GlobalAudioService once so just_audio_background's shared
    // AudioHandler doesn't race with _listener without adding latency every event.
    if (state['playing'] == true && !_pausedMainAudio) {
      _pausedMainAudio = true;
      try {
        final mainPlayer = await _audio.player;
        if (mainPlayer.playing) {
          await mainPlayer.pause();
        }
      } catch (_) {}
      if (generation != _stateApplyGeneration) return;
    }

    // Wait for any in-flight load of the same track instead of aborting it.
    if (_loadingTrackFuture != null && _loadingTrackId == song.id) {
      try {
        await _loadingTrackFuture;
      } catch (_) {}
      if (generation != _stateApplyGeneration) return;
    }

    final trackChanged =
        _listenerTrackId != song.id || player.audioSource == null;
    if (trackChanged) {
      final loadCompleter = Completer<void>();
      _loadingTrackId = song.id;
      _loadingTrackFuture = loadCompleter.future;
      try {
        final url = await _resolveListenerStreamUrl(song);
        if (url == null || url.isEmpty) {
          throw StateError('Could not resolve ${song.title}');
        }
        if (generation != _stateApplyGeneration) {
          return;
        }
        final initialPosMs = _computeTargetPositionMs(state, targetEpochMs);
        await player.setAudioSource(
          AudioSource.uri(
            Uri.parse(url),
            tag: MediaItem(
              id: song.id,
              album: song.album ?? 'Loopin',
              title: song.title,
              artist: song.artist,
              artUri: song.imageUrl.isNotEmpty
                  ? Uri.tryParse(song.imageUrl)
                  : null,
            ),
          ),
          initialPosition: initialPosMs > 120
              ? Duration(milliseconds: initialPosMs)
              : Duration.zero,
          preload: true,
        );
        if (generation != _stateApplyGeneration) return;
        _listenerTrackId = song.id;
      } catch (error) {
        if (mounted) {
          CustomSnackBar.show(
            context,
            message: 'Could not play "${song.title}": $error',
            isError: true,
          );
        }
        return;
      } finally {
        if (!loadCompleter.isCompleted) loadCompleter.complete();
        if (identical(_loadingTrackFuture, loadCompleter.future)) {
          _loadingTrackFuture = null;
          _loadingTrackId = null;
        }
      }
    }

    if (generation != _stateApplyGeneration) return;

    final position = _computeTargetPositionMs(state, targetEpochMs);
    final drift = (player.position.inMilliseconds - position).abs();
    if (drift > 250 && (!trackChanged || position > 150)) {
      await player.seek(Duration(milliseconds: position));
    }
    if (generation != _stateApplyGeneration) return;
    _controlTimer?.cancel();
    if (state['playing'] == true) {
      if (!player.playing ||
          player.processingState == ProcessingState.completed) {
        unawaited(player.play());
      }
    } else if (player.playing) {
      unawaited(player.pause());
    }
  }

  int _computeTargetPositionMs(Map<String, dynamic> state, int targetEpochMs) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final targetServer = targetEpochMs > 0
        ? targetEpochMs
        : _int(state['server_time_ms']);
    final elapsed = (_hasClockOffset && targetServer > 0)
        ? (now + _serverClockOffsetMs - targetServer).clamp(0, 600000).toInt()
        : (_roundTripMs > 0 ? (_roundTripMs ~/ 2) : 0);
    return _int(state['position_ms']) + (state['playing'] == true ? elapsed : 0);
  }

  Future<void> _applyHostRemotePlayback({
    required Song? nextCurrent,
    required String? prevCurrentId,
    required bool nextPlaying,
    required int nextQueueIndex,
  }) async {
    if (!_host) return;
    try {
      final player = await _audio.player;
      if (nextCurrent != null && nextCurrent.id != prevCurrentId) {
        if (nextQueueIndex >= 0 && nextQueueIndex < _audio.queue.length) {
          await _audio.playAtIndex(nextQueueIndex);
        } else {
          await _audio.playSong(nextCurrent);
        }
      }
      if (nextPlaying != player.playing) {
        _lastSentPlaying = nextPlaying;
        if (nextPlaying) {
          unawaited(player.play());
        } else {
          unawaited(player.pause());
        }
      }
    } catch (_) {}
  }

  Future<void> _publishInitialState() async {
    if (!_host || !_connected) return;
    try {
      final player = await _audio.player;
      final index = _audio.currentIndex ?? 0;
      final queue = _audio.queue;
      final song = index >= 0 && index < queue.length ? queue[index] : null;
      _lastSentPlaying = player.playing;
      _lastSentQueueKey = queue.map((s) => s.id).join(',');
      if (queue.isNotEmpty) {
        _send({
          'action': 'queue_update',
          'queue': queue.map((s) => s.toJson()).toList(),
          'current_index': index,
        });
      }
      if (song != null) {
        _current = song;
        _send({
          'action': 'playback',
          'event': 'track',
          'track': song.toJson(),
          'position_ms': player.position.inMilliseconds,
          'playing': player.playing,
          'current_index': index,
          'target_epoch_ms':
              DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
        });
      }
      if (mounted) {
        setState(() {
          _queue = List<Song>.from(queue);
          _current = song;
          _playing = player.playing;
        });
      }
    } catch (_) {}
  }

  Future<void> _publishPlayPause(bool playing) async {
    if (!_host || !_connected) return;
    try {
      final player = await _audio.player;
      _send({
        'action': 'playback',
        'event': playing ? 'play' : 'pause',
        'position_ms': player.position.inMilliseconds,
        'target_epoch_ms':
            DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
      });
    } catch (_) {}
  }

  Future<void> _publishTrackChanged() async {
    if (!_host || !_connected) return;
    try {
      final player = await _audio.player;
      final index = _audio.currentIndex ?? 0;
      final queue = _audio.queue;
      final song = index >= 0 && index < queue.length ? queue[index] : null;
      if (song == null || song.id == _current?.id) return;
      _publishQueueIfChanged(queue);
      _current = song;
      _lastSentPlaying = player.playing;
      _send({
        'action': 'playback',
        'event': 'track',
        'track': song.toJson(),
        'position_ms': 0,
        'playing': player.playing,
        'current_index': index,
        'target_epoch_ms':
            DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
      });
      if (mounted) {
        setState(() {
          _queue = List<Song>.from(queue);
          _current = song;
          _playing = player.playing;
        });
      }
    } catch (_) {}
  }

  void _publishSeek(Duration position) {
    if (!_host || !_connected) return;
    _send({
      'action': 'playback',
      'event': 'seek',
      'position_ms': position.inMilliseconds,
      'target_epoch_ms':
          DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
    });
  }

  void _publishQueueIfChanged(List<Song> queue) {
    if (!_host || !_connected) return;
    final key = queue.map((s) => s.id).join(',');
    if (key == _lastSentQueueKey) return;
    _lastSentQueueKey = key;
    _send({
      'action': 'queue_update',
      'queue': queue.map((s) => s.toJson()).toList(),
      'current_index': _audio.currentIndex ?? 0,
    });
    if (mounted) {
      setState(() => _queue = List<Song>.from(queue));
    }
  }

  void _preloadUpcoming(List<Song> queue, int currentIndex) {
    if (_host || !_connected || queue.isEmpty) return;
    for (final song in queue.skip(currentIndex + 1).take(3)) {
      if (_resolvedStreams.containsKey(song.id)) continue;
      unawaited(
        _resolveDirectStream(song)
            .then((url) {
              if (url != null && url.isNotEmpty && mounted) {
                _resolvedStreams[song.id] = url;
              }
            })
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> _search() async {
    final query = _searchInput.text.trim();
    if (query.length < 2) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final found = await _api.search(query, pages: 1, limit: 15);
      if (mounted) setState(() => _results = found);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Search failed: ${e.toString()}');
        CustomSnackBar.show(context, message: 'Search failed', isError: true);
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _suggest(Song song) {
    _send({'action': 'suggest', 'track': song.toJson()});
    CustomSnackBar.show(context, message: 'Suggested "${song.title}" to host');
  }

  Future<void> _addSongDirectly(Song song) async {
    if (!_canControl) return;
    try {
      final url = await _resolveDirectStream(song);
      if (url == null) throw StateError('No playable stream found.');
      final playable = Song(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        imageUrl: song.imageUrl,
        mediaUrl: url,
        isrc: song.isrc,
        language: song.language,
        durationSeconds: song.durationSeconds,
        tempo: song.tempo,
        genre: song.genre,
        lyricsId: song.lyricsId,
      );
      List<Song> updatedQueue;
      int currentIndex;
      if (_host) {
        await _audio.appendSongToQueue(playable);
        updatedQueue = List<Song>.from(_audio.queue);
        if (!updatedQueue.any((entry) => entry.id == playable.id)) {
          updatedQueue.add(playable);
        }
        currentIndex = _audio.currentIndex ?? 0;
      } else {
        updatedQueue = List<Song>.from(_queue)..add(playable);
        currentIndex = _queueIndex;
      }
      if (mounted) setState(() => _queue = updatedQueue);
      _lastSentQueueKey = updatedQueue.map((s) => s.id).join(',');
      _send({
        'action': 'queue_update',
        'queue': updatedQueue.map((s) => s.toJson()).toList(),
        'current_index': currentIndex,
      });
      if (mounted) {
        CustomSnackBar.show(context, message: 'Added "${song.title}" to queue');
      }
    } catch (e) {
      if (mounted) {
        CustomSnackBar.show(context, message: e.toString(), isError: true);
      }
    }
  }

  Future<void> _decide(
    Map<String, dynamic> item, {
    required bool accept,
    bool playNext = false,
  }) async {
    final song = _song(item['track']);
    if (song == null) return;
    if (!accept) {
      _send({
        'action': 'suggestion_decision',
        'suggestion_id': item['id'],
        'decision': 'dismissed',
      });
      return;
    }
    try {
      final url = await _resolveDirectStream(song);
      if (url == null) throw StateError('No playable stream found.');
      final playable = Song(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        imageUrl: song.imageUrl,
        mediaUrl: url,
        isrc: song.isrc,
        language: song.language,
        durationSeconds: song.durationSeconds,
        tempo: song.tempo,
        genre: song.genre,
        lyricsId: song.lyricsId,
      );
      List<Song> updatedQueue;
      int currentIndex;
      if (_host) {
        if (playNext) {
          await _audio.playNext(playable);
        } else {
          await _audio.appendSongToQueue(playable);
        }
        updatedQueue = List<Song>.from(_audio.queue);
        if (!updatedQueue.any((entry) => entry.id == playable.id)) {
          updatedQueue.add(playable);
        }
        currentIndex = _audio.currentIndex ?? 0;
      } else {
        updatedQueue = List<Song>.from(_queue);
        if (playNext && updatedQueue.isNotEmpty) {
          final insertAt = (_queueIndex + 1).clamp(0, updatedQueue.length);
          updatedQueue.insert(insertAt, playable);
        } else {
          updatedQueue.add(playable);
        }
        currentIndex = _queueIndex;
      }
      if (mounted) setState(() => _queue = updatedQueue);
      _send({
        'action': 'suggestion_decision',
        'suggestion_id': item['id'],
        'decision': 'added',
        'queue': updatedQueue.map((s) => s.toJson()).toList(),
        'current_index': currentIndex,
      });
      if (mounted) {
        CustomSnackBar.show(
          context,
          message: playNext
              ? 'Added "${song.title}" to play next'
              : 'Added "${song.title}" to queue',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
        CustomSnackBar.show(context, message: e.toString(), isError: true);
      }
    }
  }

  Future<void> _toggle() async {
    if (_host) {
      final player = await _audio.player;
      final wasPlaying = player.playing;
      final position = player.position.inMilliseconds;
      _controlTimer?.cancel();
      if (wasPlaying) {
        unawaited(player.pause());
      } else {
        unawaited(player.play());
      }
      _lastSentPlaying = !wasPlaying;
      if (mounted) setState(() => _playing = !wasPlaying);
      _send({
        'action': 'playback',
        'event': wasPlaying ? 'pause' : 'play',
        'position_ms': position,
        'target_epoch_ms':
            DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
      });
      return;
    }

    if (!_isCoHost) return;
    final wasPlaying = _playing;
    final position = _listener?.position.inMilliseconds ?? 0;
    if (wasPlaying) {
      unawaited(_listener?.pause());
    } else {
      unawaited(_listener?.play());
    }
    if (mounted) setState(() => _playing = !wasPlaying);
    _send({
      'action': 'playback',
      'event': wasPlaying ? 'pause' : 'play',
      'position_ms': position,
      'target_epoch_ms':
          DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
    });
  }

  Future<void> _next() async {
    if (_host) {
      final index = _audio.currentIndex ?? 0;
      if (index + 1 < _audio.queue.length) {
        await _audio.playAtIndex(index + 1);
        await _publishTrackChanged();
      }
      return;
    }

    if (!_isCoHost) return;
    final nextIndex = _queueIndex + 1;
    if (nextIndex < _queue.length) {
      final nextSong = _queue[nextIndex];
      if (mounted) {
        setState(() {
          _queueIndex = nextIndex;
          _current = nextSong;
          _playing = true;
        });
      }
      final targetEpochMs =
          DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs + 150;
      _send({
        'action': 'playback',
        'event': 'track',
        'track': nextSong.toJson(),
        'position_ms': 0,
        'playing': true,
        'current_index': nextIndex,
        'target_epoch_ms': targetEpochMs,
      });
      unawaited(_applyState({
        'track': nextSong.toJson(),
        'position_ms': 0,
        'playing': true,
      }, targetEpochMs));
    }
  }

  Future<void> _confirmLeave() async {
    final isHost = _host;
    final title = isHost ? 'End Listening Room?' : 'Leave Room?';
    final content = isHost
        ? 'This will disconnect all listeners and close the session.'
        : 'You will stop receiving synchronized audio from the host.';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1,
          ),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          content,
          style: TextStyle(color: AppColors.muted, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white70),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isHost ? Colors.redAccent : AppColors.accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isHost ? 'End Room' : 'Leave Room'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _leave();
      if (mounted) {
        CustomSnackBar.show(
          context,
          message: isHost ? 'Room ended' : 'Left room',
        );
      }
    }
  }

  Future<void> _leave({bool localOnly = false}) async {
    if (_sharingSystemAudio) {
      _sharingSystemAudio = false;
      await _systemAudio.invokeMethod<void>("stopCapture");
    }
    await _systemAudio.invokeMethod<void>("stopPcm");
    if (!localOnly && _host) {
      _send({'action': 'end_room'});
    }
    _clockSyncTimer?.cancel();
    _controlTimer?.cancel();
    _presenceTimer?.cancel();
    _stateApplyGeneration++;
    _loadingTrackId = null;
    _loadingTrackFuture = null;
    _lastSentPlaying = null;
    _lastSentQueueKey = '';
    _resolvedStreams.clear();
    await _messages?.cancel();
    await _socket?.sink.close();
    _messages = null;
    _socket = null;
    _welcomeCompleter = null;
    await _listener?.stop();
    await _listener?.dispose();
    _listener = null;
    _listenerTrackId = null;
    if (mounted) {
      setState(() {
        _code = null;
        _connected = false;
        _host = false;
        _isCoHost = false;
        _pausedMainAudio = false;
        _suggestions = [];
        _participants = [];
        _queue = [];
        _current = null;
        _playing = false;
        _results = [];
        _searchInput.clear();
        _codeInput.clear();
      });
    }
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '--:--';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _code == null ? _buildEntryView() : _buildRoomView(),
      ),
    );
  }

  // ==========================================
  // ENTRY SCREEN (JOIN OR HOST)
  // ==========================================

  Widget _buildEntryView() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      children: [
        const SizedBox(height: 12),

        // Header
        Text(
          'Listen Together',
          style: AppFonts.display(
            fontSize: 48,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        Text(
          'Share music synchronously with friends across devices with sub-second clock alignment.',
          textAlign: TextAlign.start,
          style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.45),
        ),
        const SizedBox(height: 28),

        // Segmented Mode Switcher (Join Room / Host Session)
        _buildErrorBanner(),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _entryMode = 0);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _entryMode == 0
                          ? AppColors.surfaceElevated
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: _entryMode == 0
                          ? Border.all(
                              color: AppColors.accent.withValues(alpha: 0.4),
                              width: 1.2,
                            )
                          : null,
                      boxShadow: _entryMode == 0
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.login_rounded,
                          size: 16,
                          color: _entryMode == 0
                              ? AppColors.accent
                              : AppColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Join a Room',
                          style: TextStyle(
                            color: _entryMode == 0
                                ? Colors.white
                                : AppColors.muted,
                            fontWeight: _entryMode == 0
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _entryMode = 1);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _entryMode == 1
                          ? AppColors.surfaceElevated
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: _entryMode == 1
                          ? Border.all(
                              color: AppColors.accent.withValues(alpha: 0.4),
                              width: 1.2,
                            )
                          : null,
                      boxShadow: _entryMode == 1
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.wifi_tethering_rounded,
                          size: 16,
                          color: _entryMode == 1
                              ? AppColors.accent
                              : AppColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Host Session',
                          style: TextStyle(
                            color: _entryMode == 1
                                ? Colors.white
                                : AppColors.muted,
                            fontWeight: _entryMode == 1
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Mode Content
        if (_entryMode == 0) _buildJoinCard() else _buildHostCard(),

        const SizedBox(height: 20),

        _buildFeaturesList(),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildJoinCard() {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: palette.divider, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.key_rounded, color: palette.accent, size: 22),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter Room Code',
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ask the host for their 6-character room code',
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Clean, modern room code input
          Container(
            decoration: BoxDecoration(
              color: palette.background.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _codeInput.text.isNotEmpty
                    ? palette.accent.withValues(alpha: 0.5)
                    : palette.divider,
                width: 1.2,
              ),
            ),
            child: TextField(
              controller: _codeInput,
              focusNode: _codeFocusNode,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              textAlign: TextAlign.center,
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(
                color: palette.text,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 6,
              ),
              decoration: InputDecoration(
                filled: false,
                hintText: 'ENTER CODE',
                hintStyle: TextStyle(
                  color: palette.muted.withValues(alpha: 0.55),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 3.5,
                ),
                counterText: '',
                prefixIcon: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Icon(
                      Icons.tag_rounded,
                      color: palette.accent,
                      size: 20,
                    ),
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                ),
                suffixIcon: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: _codeInput.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear',
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: palette.muted,
                            ),
                            onPressed: () {
                              _codeInput.clear();
                              setState(() {});
                            },
                          )
                        : IconButton(
                            tooltip: 'Paste from clipboard',
                            icon: Icon(
                              Icons.content_paste_rounded,
                              size: 18,
                              color: palette.muted,
                            ),
                            onPressed: () async {
                              final data = await Clipboard.getData(
                                Clipboard.kTextPlain,
                              );
                              if (data?.text != null) {
                                final clean = data!.text!
                                    .trim()
                                    .toUpperCase()
                                    .replaceAll(RegExp(r'[^A-Z0-9]'), '');
                                if (clean.isNotEmpty) {
                                  final target = clean.length > 6
                                      ? clean.substring(0, 6)
                                      : clean;
                                  _codeInput.text = target;
                                  setState(() {});
                                  HapticFeedback.lightImpact();
                                  if (target.length == 6) {
                                    _join();
                                  }
                                }
                              }
                            },
                          ),
                  ),
                ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 16,
                ),
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
              ],
              onChanged: (val) {
                setState(() {});
                if (val.length == 6) {
                  _join();
                }
              },
              onSubmitted: (_) => _join(),
            ),
          ),
          const SizedBox(height: 12),

          // Quick actions / helper text
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${_codeInput.text.length}/6 characters',
                style: TextStyle(color: palette.muted, fontSize: 11),
              ),
              const SizedBox(width: 14),
              GestureDetector(
                onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text != null) {
                    final clean = data!.text!.trim().toUpperCase().replaceAll(
                      RegExp(r'[^A-Z0-9]'),
                      '',
                    );
                    if (clean.isNotEmpty) {
                      final target = clean.length > 6
                          ? clean.substring(0, 6)
                          : clean;
                      _codeInput.text = target;
                      setState(() {});
                      HapticFeedback.lightImpact();
                      if (target.length == 6) {
                        _join();
                      }
                    }
                  }
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.content_paste_rounded,
                      size: 13,
                      color: AppColors.accent,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Paste code',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const SizedBox(height: 10),

          // Submit Button
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _busy ? null : _join,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.2,
                      ),
                    )
                  : const Text(
                      'Join Room',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostCard() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.wifi_tethering_rounded,
                  color: AppColors.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Host a Listening Party',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Broadcast playback & manage queue for friends',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Column(
              children: [
                _buildHostFeatureBullet(
                  Icons.playlist_play_rounded,
                  'You control track changes, scrubbing & pausing',
                ),
                const SizedBox(height: 10),
                _buildHostFeatureBullet(
                  Icons.mark_chat_read_rounded,
                  'Listeners can send song suggestions to your queue',
                ),
                const SizedBox(height: 10),
                _buildHostFeatureBullet(
                  Icons.offline_bolt_rounded,
                  'Upcoming songs are preloaded on listener devices',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _busy ? null : _create,
              icon: _busy
                  ? const SizedBox.shrink()
                  : const Icon(Icons.add_rounded, size: 20),
              label: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.2,
                      ),
                    )
                  : const Text(
                      'Create Room',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostFeatureBullet(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.3),
          ),
        ),
      ],
    );
  }

  Widget _buildFeaturesList() {
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          _buildFeatureItem(Icons.sync_rounded, 'Synced playback'),
          _buildFeatureItem(Icons.queue_music_rounded, 'Shared queue'),
          _buildFeatureItem(Icons.tag_rounded, '6-letter code'),
        ],
      ),
    );
  }

  Widget _buildFeatureItem(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: AppColors.accent, size: 15),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: AppColors.muted,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // ==========================================
  // ACTIVE ROOM SCREEN
  // ==========================================

  Future<bool> _showSystemAudioTutorialSheet() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: AppColors.divider),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: AppColors.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.graphic_eq_rounded,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Stream Device Audio',
                            style: TextStyle(
                              color: AppColors.text,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Quick permission guide',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.accent.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: AppColors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Audio only — your screen is never captured or shared. Only device audio is streamed to room listeners.',
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 12.5,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildTutorialStep(
                  step: '1',
                  title: 'Tap "Share a single app" in the system prompt',
                  subtitle:
                      'Android shows a casting/recording prompt with a dropdown at the top.',
                ),
                const SizedBox(height: 10),
                _buildTutorialStep(
                  step: '2',
                  title: 'Change it to "Entire screen"',
                  subtitle:
                      'Selecting "Entire screen" lets Loopin capture audio from any music or media app.',
                ),
                const SizedBox(height: 10),
                _buildTutorialStep(
                  step: '3',
                  title: 'Tap "Start" to begin streaming',
                  subtitle:
                      'Your screen stays private — only the audio stream is broadcast to listeners.',
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: AppColors.divider),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            color: AppColors.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Continue & Enable',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return result == true;
  }

  Widget _buildTutorialStep({
    required String step,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
          ),
          alignment: Alignment.center,
          child: Text(
            step,
            style: TextStyle(
              color: AppColors.accent,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _toggleSystemAudio(bool enabled) async {
    if (!_host || !_connected) return;
    if (!enabled) {
      setState(() => _sharingSystemAudio = false);
      await _systemAudio.invokeMethod<void>("stopCapture");
      return;
    }
    final proceed = await _showSystemAudioTutorialSheet();
    if (!proceed || !mounted) return;
    try {
      await _systemAudio.invokeMethod<bool>("startCapture");
      if (!mounted) return;
      setState(() => _sharingSystemAudio = true);
      CustomSnackBar.show(context, message: "Device audio sharing started");
    } on PlatformException catch (e) {
      if (mounted) {
        CustomSnackBar.show(
          context,
          message: e.message ?? "Could not start system audio sharing",
          isError: true,
        );
      }
    }
  }

  Widget _buildRoomView() {
    return Column(
      children: [
        // Top Room Bar
        _buildRoomHeaderBar(),

        // Scrollable content
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 120),
            children: [
              _buildErrorBanner(),
              // Room Code Card
              _buildRoomCodeCard(),
              const SizedBox(height: 12),
              _buildParticipantsCard(),
              const SizedBox(height: 16),

              if (_host &&
                  Theme.of(context).platform == TargetPlatform.android) ...[
                _buildSystemAudioCard(),
                const SizedBox(height: 14),
              ],
              // Now Playing Section
              _buildNowPlayingCard(),
              const SizedBox(height: 20),

              // Room Tabs Switcher
              _buildRoomTabs(),
              const SizedBox(height: 16),

              // Tab View Content
              if (_roomTab == 0)
                _buildQueueTab()
              else if (_roomTab == 1)
                _buildSuggestionsTab()
              else
                _buildSearchTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildParticipantsCard() {
    final hosts = _participants
        .where((item) => item['is_host'] == true)
        .toList();
    final listeners = _participants
        .where((item) => item['is_host'] != true)
        .toList();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.groups_rounded, color: AppColors.accent, size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'People in this room',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${_participants.length} connected',
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_participants.isEmpty)
            Text(
              'Waiting for participants…',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            )
          else ...[
            ...hosts.map(
              (person) => _buildParticipantRow(person, isHost: true),
            ),
            ...listeners.map(
              (person) => _buildParticipantRow(person, isHost: false),
            ),
          ],
        ],
      ),
    );
  }

  bool _isParticipantCoHost(Map<String, dynamic> person) =>
      person['is_co_host'] == true ||
      person['can_control'] == true ||
      person['role'] == 'co_host';

  void _toggleParticipantCoHost(Map<String, dynamic> person) {
    if (!_host) return;
    final currentlyCoHost = _isParticipantCoHost(person);
    final nextRole = currentlyCoHost ? 'listener' : 'co_host';
    final name = (person['display_name'] ?? person['username'] ?? 'Listener')
        .toString();
    _send({
      'action': 'set_role',
      'user_id': person['user_id'] ?? person['id'],
      'username': person['username'],
      'role': nextRole,
    });
    setState(() {
      person['is_co_host'] = !currentlyCoHost;
      person['can_control'] = !currentlyCoHost;
      person['role'] = nextRole;
    });
    CustomSnackBar.show(
      context,
      message: currentlyCoHost
          ? 'Removed host privileges from $name'
          : 'Granted host privileges to $name',
    );
  }

  Widget _buildParticipantRow(
    Map<String, dynamic> person, {
    required bool isHost,
  }) {
    final name = (person['display_name'] ?? person['username'] ?? 'Listener')
        .toString();
    final isCoHost = !isHost && _isParticipantCoHost(person);
    final privileged = isHost || isCoHost;
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: privileged
                ? AppColors.accent.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.08),
            child: Icon(
              isHost
                  ? Icons.star_rounded
                  : isCoHost
                      ? Icons.admin_panel_settings_rounded
                      : Icons.headphones_rounded,
              size: 14,
              color: privileged ? AppColors.accent : Colors.white70,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          if (_host && !isHost) ...[
            GestureDetector(
              onTap: () => _toggleParticipantCoHost(person),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isCoHost
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isCoHost
                        ? AppColors.accent.withValues(alpha: 0.4)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Text(
                  isCoHost ? 'Revoke' : 'Make Co-Host',
                  style: TextStyle(
                    color: isCoHost ? AppColors.accent : Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Text(
            isHost
                ? 'HOST'
                : isCoHost
                    ? 'CO-HOST'
                    : 'LISTENING',
            style: TextStyle(
              color: privileged ? AppColors.accent : AppColors.muted,
              fontSize: 9,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.7,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemAudioCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _sharingSystemAudio
              ? AppColors.accent.withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.surround_sound_rounded, color: AppColors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Share device audio",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _sharingSystemAudio
                      ? "Broadcasting audio-only over the room connection"
                      : "Android will ask you to allow audio capture",
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _sharingSystemAudio,
            onChanged: _connected ? _toggleSystemAudio : null,
            activeThumbColor: AppColors.accent,
          ),
        ],
      ),
    );
  }

  Widget _buildRoomHeaderBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // Leave room action button
          IconButton.filledTonal(
            onPressed: _confirmLeave,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            tooltip: _host ? 'End Room' : 'Leave Room',
          ),
          const SizedBox(width: 10),

          // Room Status Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _connected
                  ? Colors.greenAccent.withValues(alpha: 0.12)
                  : Colors.orangeAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _connected
                    ? Colors.greenAccent.withValues(alpha: 0.3)
                    : Colors.orangeAccent.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  color: _connected ? Colors.greenAccent : Colors.orangeAccent,
                  size: 8,
                ),
                const SizedBox(width: 6),
                Text(
                  _connected ? 'CONNECTED' : 'RECONNECTING',
                  style: TextStyle(
                    color: _connected
                        ? Colors.greenAccent
                        : Colors.orangeAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                if (_hasClockOffset) ...[
                  const SizedBox(width: 6),
                  Text(
                    '• ${_roundTripMs}ms',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Spacer(),

          // Role Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _host
                  ? AppColors.accent.withValues(alpha: 0.15)
                  : Colors.blueAccent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _host
                    ? AppColors.accent.withValues(alpha: 0.3)
                    : Colors.blueAccent.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _host ? Icons.star_rounded : Icons.headphones_rounded,
                  size: 14,
                  color: _host ? AppColors.accent : Colors.blueAccent,
                ),
                const SizedBox(width: 5),
                Text(
                  _host ? 'HOST' : 'LISTENER',
                  style: TextStyle(
                    color: _host ? AppColors.accent : Colors.blueAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomCodeCard() {
    final code = _code ?? '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.surfaceElevated,
            AppColors.surfaceElevated.withValues(alpha: 0.85),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.accent.withValues(alpha: 0.3),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.08),
            blurRadius: 18,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'ROOM CODE',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  code,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              HapticFeedback.lightImpact();
              CustomSnackBar.show(
                context,
                message: 'Room code copied to clipboard!',
              );
            },
            tooltip: 'Copy Code',
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.copy_rounded, size: 18),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: () {
              HapticFeedback.lightImpact();
              Share.share(
                'Join my synchronized listening room on Loopin! 🎧\nRoom code: $code',
              );
            },
            tooltip: 'Share Invite',
            style: IconButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.share_rounded, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildNowPlayingCard() {
    final song = _current;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Artwork with live equalizer overlay
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: song?.imageUrl.isNotEmpty == true
                        ? Image.network(
                            song!.imageUrl,
                            width: 68,
                            height: 68,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _art(68),
                          )
                        : _art(68),
                  ),
                  if (_playing)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _EqualizerBars(
                          isPlaying: _playing,
                          color: AppColors.accent,
                          size: 14,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'NOW STREAMING',
                        style: TextStyle(
                          color: AppColors.accent,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      song?.title ?? 'Waiting for host to play music',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      song?.artist ?? 'Playback begins as soon as track starts',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(color: AppColors.divider, height: 1),
          const SizedBox(height: 10),
          if (_canControl)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, color: AppColors.muted, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      _host ? 'Host controls' : 'Co-host controls',
                      style: TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                  ],
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: _next,
                      icon: const Icon(
                        Icons.skip_next_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.35),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: IconButton.filled(
                        onPressed: _toggle,
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(10),
                        ),
                        icon: Icon(
                          _playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 26,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            )
          else
            Row(
              children: [
                Icon(
                  _playing
                      ? Icons.volume_up_rounded
                      : Icons.pause_circle_outline_rounded,
                  color: _playing ? AppColors.accent : AppColors.muted,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Text(
                  _playing
                      ? 'In sync with host playback'
                      : 'Host paused playback',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const Spacer(),
                const Text(
                  'Controlled by host',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRoomTabs() {
    final tabs = [
      {
        'title': 'Queue',
        'badge': _queue.length,
        'icon': Icons.queue_music_rounded,
      },
      {
        'title': 'Requests',
        'badge': _suggestions.length,
        'icon': Icons.recommend_rounded,
      },
      {
        'title': _host ? 'Add Songs' : 'Suggest',
        'badge': 0,
        'icon': Icons.search_rounded,
      },
    ];

    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final isSelected = _roomTab == index;
          final tab = tabs[index];
          final badge = tab['badge'] as int;

          return Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _roomTab = index);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.surfaceElevated
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(
                          color: AppColors.accent.withValues(alpha: 0.35),
                        )
                      : null,
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      tab['icon'] as IconData,
                      size: 15,
                      color: isSelected ? AppColors.accent : AppColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tab['title'] as String,
                      style: TextStyle(
                        color: isSelected ? Colors.white : AppColors.muted,
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                    if (badge > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.accent : Colors.white12,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          badge.toString(),
                          style: TextStyle(
                            color: isSelected ? Colors.white : AppColors.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // --- TAB 0: QUEUE ---
  Widget _buildQueueTab() {
    if (_queue.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        alignment: Alignment.center,
        child: Column(
          children: [
            const Icon(
              Icons.music_off_rounded,
              color: Colors.white24,
              size: 44,
            ),
            const SizedBox(height: 12),
            const Text(
              'Queue is empty',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _host
                  ? 'Search and add tracks to start jamming with friends!'
                  : 'The host has not added any songs yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            if (_host) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => setState(() => _roomTab = 2),
                icon: const Icon(Icons.search_rounded, size: 16),
                label: const Text('Find Songs'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'UP NEXT (${_queue.length})',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              if (_canControl)
                TextButton.icon(
                  onPressed: () => setState(() => _roomTab = 2),
                  icon: Icon(
                    Icons.add_rounded,
                    size: 14,
                    color: AppColors.accent,
                  ),
                  label: Text(
                    'Add Song',
                    style: TextStyle(color: AppColors.accent, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: _queue.length,
          onReorderItem: (oldIndex, newIndex) {
            if (!_canControl) return;
            final currentIdx = _host ? (_audio.currentIndex ?? _queueIndex) : _queueIndex;
            if (oldIndex <= currentIdx || oldIndex >= _queue.length) return;
            final targetIndex =
                newIndex.clamp(currentIdx + 1, _queue.length - 1).toInt();
            if (targetIndex == oldIndex) return;
            setState(() {
              final moved = _queue.removeAt(oldIndex);
              _queue.insert(targetIndex, moved);
            });
            if (_host) {
              unawaited(_audio.reorderQueue(oldIndex, newIndex));
            } else {
              _send({
                'action': 'queue_update',
                'queue': _queue.map((s) => s.toJson()).toList(),
                'current_index': _queueIndex,
              });
            }
          },
          itemBuilder: (context, index) {
            final song = _queue[index];
            final isPlayingNow = _current?.id == song.id;
            final currentIdx = _host ? (_audio.currentIndex ?? _queueIndex) : _queueIndex;
            final canMutate =
                _canControl && !isPlayingNow && index > currentIdx && _queue.length > 1;

            return _QueueSwipeTile(
              key: ValueKey('lt-queue-${song.id}'),
              canDismiss: canMutate,
              onDismissed: () {
                setState(() {
                  _queue.removeAt(index);
                });
                if (_host) {
                  unawaited(
                    _audio.removeFromQueue(index, expectedSongId: song.id),
                  );
                } else {
                  _send({
                    'action': 'queue_update',
                    'queue': _queue.map((s) => s.toJson()).toList(),
                    'current_index': _queueIndex,
                  });
                }
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isPlayingNow
                      ? AppColors.accent.withValues(alpha: 0.1)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isPlayingNow
                        ? AppColors.accent.withValues(alpha: 0.35)
                        : Colors.white.withValues(alpha: 0.04),
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  leading: Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: song.imageUrl.isNotEmpty
                            ? Image.network(
                                song.imageUrl,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _art(44),
                              )
                            : _art(44),
                      ),
                      if (isPlayingNow && _playing)
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: const _EqualizerBars(isPlaying: true, size: 14),
                        ),
                    ],
                  ),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isPlayingNow ? AppColors.accent : Colors.white,
                      fontSize: 13,
                      fontWeight:
                          isPlayingNow ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _formatDuration(song.durationSeconds),
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (canMutate)
                        ReorderableDragStartListener(
                          index: index,
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.drag_handle_rounded,
                              color: Colors.white38,
                              size: 20,
                            ),
                          ),
                        )
                      else
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // --- TAB 1: SUGGESTIONS ---
  Widget _buildSuggestionsTab() {
    if (_suggestions.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        alignment: Alignment.center,
        child: Column(
          children: [
            const Icon(
              Icons.recommend_outlined,
              color: Colors.white24,
              size: 44,
            ),
            const SizedBox(height: 12),
            const Text(
              'No suggestions yet',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _host
                  ? 'Listener suggestions will pop up here for your approval.'
                  : 'Suggest songs to the host using the search tab!',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => setState(() => _roomTab = 2),
              icon: const Icon(Icons.search_rounded, size: 16),
              label: const Text('Search & Suggest'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Text(
            'PENDING REQUESTS (${_suggestions.length})',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
        ),
        ..._suggestions.map((item) {
          final song = _song(item['track']);
          if (song == null) return const SizedBox.shrink();
          final user = item['user']?.toString() ?? 'A listener';

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.person_outline_rounded,
                      size: 14,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Suggested by $user',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: song.imageUrl.isNotEmpty
                          ? Image.network(
                              song.imageUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _art(44),
                            )
                          : _art(44),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_canControl) ...[
                      IconButton.filledTonal(
                        onPressed: () => _decide(item, accept: true, playNext: true),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.accent.withValues(
                            alpha: 0.16,
                          ),
                          foregroundColor: AppColors.accent,
                          minimumSize: const Size(34, 34),
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.playlist_play_rounded, size: 19),
                        tooltip: 'Play Next',
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        onPressed: () => _decide(item, accept: true, playNext: false),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.greenAccent.withValues(
                            alpha: 0.15,
                          ),
                          foregroundColor: Colors.greenAccent,
                          minimumSize: const Size(34, 34),
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.queue_music_rounded, size: 18),
                        tooltip: 'Add to Queue',
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        onPressed: () => _decide(item, accept: false),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.redAccent.withValues(
                            alpha: 0.15,
                          ),
                          foregroundColor: Colors.redAccent,
                          minimumSize: const Size(34, 34),
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        tooltip: 'Dismiss',
                      ),
                    ] else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Pending',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // --- TAB 2: SEARCH & ADD/SUGGEST ---
  Widget _buildSearchTab() {
    return Column(
      children: [
        // Search Bar
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Icon(
                  Icons.search_rounded,
                  color: AppColors.muted,
                  size: 20,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _searchInput,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  onSubmitted: (_) => _search(),
                  decoration: const InputDecoration(
                    hintText: 'Search songs, artists, albums...',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (_searchInput.text.isNotEmpty)
                IconButton(
                  onPressed: () {
                    _searchInput.clear();
                    setState(() => _results = []);
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ),
              IconButton(
                onPressed: _searching ? null : _search,
                icon: Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.accent,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
        if (_searching)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              color: AppColors.accent,
              backgroundColor: Colors.transparent,
              minHeight: 2,
            ),
          ),
        const SizedBox(height: 14),

        if (_results.isEmpty && !_searching)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            alignment: Alignment.center,
            child: Column(
              children: [
                const Icon(
                  Icons.queue_music_rounded,
                  color: Colors.white24,
                  size: 40,
                ),
                const SizedBox(height: 10),
                Text(
                  _host
                      ? 'Find songs to add to the queue'
                      : 'Search tracks to suggest to the host',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),

        // Search Results List
        ..._results.map((song) {
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 2,
              ),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: song.imageUrl.isNotEmpty
                    ? Image.network(
                        song.imageUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _art(44),
                      )
                    : _art(44),
              ),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                '${song.artist} • ${_formatDuration(song.durationSeconds)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              trailing: _canControl
                  ? FilledButton.tonalIcon(
                      onPressed: () => _addSongDirectly(song),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent.withValues(
                          alpha: 0.15,
                        ),
                        foregroundColor: AppColors.accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: () => _suggest(song),
                      icon: const Icon(Icons.send_rounded, size: 14),
                      label: const Text('Suggest'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent.withValues(
                          alpha: 0.15,
                        ),
                        foregroundColor: AppColors.accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildErrorBanner() {
    if (_error == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.redAccent,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(
              Icons.close_rounded,
              color: Colors.redAccent,
              size: 16,
            ),
            onPressed: () => setState(() => _error = null),
          ),
        ],
      ),
    );
  }

  Widget _art([double size = 64]) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Icon(Icons.music_note_rounded, color: AppColors.muted),
  );
}

// ==========================================
// ANIMATED EQUALIZER COMPONENT
// ==========================================

class _QueueSwipeTile extends StatefulWidget {
  const _QueueSwipeTile({
    super.key,
    required this.canDismiss,
    required this.onDismissed,
    required this.child,
  });

  final bool canDismiss;
  final VoidCallback onDismissed;
  final Widget child;

  @override
  State<_QueueSwipeTile> createState() => _QueueSwipeTileState();
}

class _QueueSwipeTileState extends State<_QueueSwipeTile> {
  double _progress = 0.0;

  @override
  Widget build(BuildContext context) {
    final p = _progress.clamp(0.0, 1.0);
    final bg = Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFF5C72).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 22),
      child: Transform.scale(
        scale: 0.9 + 0.15 * p,
        child: const Icon(
          Icons.delete_outline_rounded,
          color: Color(0xFFFF7A8A),
          size: 22,
        ),
      ),
    );

    return Dismissible(
      key: widget.key ?? UniqueKey(),
      direction: widget.canDismiss
          ? DismissDirection.endToStart
          : DismissDirection.none,
      dismissThresholds: const {DismissDirection.endToStart: 0.35},
      background: bg,
      secondaryBackground: bg,
      onUpdate: (details) {
        if ((details.progress - _progress).abs() > 0.01 ||
            (details.progress == 0.0 && _progress != 0.0)) {
          setState(() => _progress = details.progress);
        }
      },
      confirmDismiss: (_) async => widget.canDismiss,
      onDismissed: (_) => widget.onDismissed(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            if (p > 0)
              Positioned.fill(
                bottom: 8,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: p,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(
                          alpha: (0.20 + 0.65 * p).clamp(0.0, 1.0),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _EqualizerBars extends StatefulWidget {
  final bool isPlaying;
  final Color? color;
  final double size;

  const _EqualizerBars({required this.isPlaying, this.color, this.size = 18});

  @override
  State<_EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<_EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
        _controller.value = 0.2;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return SizedBox(
          width: widget.size * 1.1,
          height: widget.size,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(
                (0.3 + 0.7 * (0.5 + 0.5 * sin(t * 3.14159 * 2))).clamp(
                  0.2,
                  1.0,
                ),
              ),
              _bar(
                (0.3 + 0.7 * (0.5 + 0.5 * sin((t + 0.33) * 3.14159 * 2))).clamp(
                  0.2,
                  1.0,
                ),
              ),
              _bar(
                (0.3 + 0.7 * (0.5 + 0.5 * sin((t + 0.66) * 3.14159 * 2))).clamp(
                  0.2,
                  1.0,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(double fraction) {
    return Container(
      width: (widget.size * 1.1) / 4,
      height: widget.size * fraction,
      decoration: BoxDecoration(
        color: widget.color ?? context.palette.accent,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
