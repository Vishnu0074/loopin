import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import '../models/playback_queue_snapshot.dart';
import '../models/song.dart';
import 'app_storage.dart';
import 'home_widget_service.dart';
import 'lyrics_service.dart';
import 'monochrome_api.dart';
import 'origin_island_service.dart';
import 'debug_log_service.dart';
import 'recommendation_service.dart';
import 'recommendation_engine_service.dart';
import 'local_data_service.dart';
import 'youtube_music_service.dart';
import '../models/audio_settings.dart';
import 'audio_settings_service.dart';
import 'audio_effects_service.dart';
import 'native_audio_engine_service.dart';
import 'service_config_service.dart';
import 'track_normalizer.dart';
import 'stats_service.dart';
import 'auth_service.dart';
import 'playback_cache_plan.dart';
import 'playback_cache_service.dart';
import 'realtime_player_service.dart';
import 'media_session_service_stub.dart'
    if (dart.library.js_interop) 'media_session_service_web.dart';

final _audioLog = LoopinDebugLogService.instance;

class GlobalAudioService with WidgetsBindingObserver {
  static final GlobalAudioService _instance = GlobalAudioService._internal();
  static const _playbackSnapshotKey = 'loopin_playback_queue_snapshot';
  late final Future<void> ready;
  AudioPlayer? _player;
  ConcatenatingAudioSource? _playlist;
  final _queueController = StreamController<List<Song>>.broadcast();
  final _currentIndexController = StreamController<int?>.broadcast();
  final _seekEventController = StreamController<Duration>.broadcast();
  final _repeatEventController = StreamController<void>.broadcast();
  final _positionStreamController = StreamController<Duration>.broadcast();
  final _playerStateStreamController = StreamController<PlayerState>.broadcast();
  bool _usingNativeEngine = false;
  Timer? _nativeStateTimer;
  bool _nativePlaying = false;
  Duration _nativePosition = Duration.zero;
  Duration _nativeDuration = Duration.zero;
  int _nativeSessionId = 0;
  bool _nativeTransitioningMode = false;
  final _recommendations = RecommendationService();
  final _lyricsService = LyricsService();
  LyricsData? _currentLyricsData;
  String? _currentLyricsSongId;
  int? _lastWidgetLyricIndex;
  Future<void>? _recommendationJob;
  int? _recommendationJobGeneration;
  int _queueGeneration = 0;
  bool _poolPlaybackActive = false;
  Future<void>? _completionAdvanceJob;
  int _recommendationFailures = 0;
  List<Song> _pendingRecommendationCandidates = [];
  // Tracks explicitly dismissed from the active radio queue so a later refill
  // cannot immediately put the same recommendation back.
  final Set<String> _dismissedRecommendationIds = <String>{};
  final Set<String> _dismissedRecommendationKeys = <String>{};
  DateTime? _nextRecommendationRetryAt;
  StreamSubscription<int?>? _indexSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<PlaybackEvent>? _playbackEventSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<PositionDiscontinuity>? _positionDiscontinuitySubscription;
  DateTime? _lastOriginIslandUpdate;
  bool _originPermissionRequested = false;
  AudioSettings _audioSettings = const AudioSettings();
  final ValueNotifier<bool> spatial3dNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> spatial3dSpeedNotifier = ValueNotifier<double>(
    1.0,
  );
  // Maximum left/right pan depth for the spatial sweep.
  final ValueNotifier<double> spatial3dOffsetNotifier = ValueNotifier<double>(
    0.50,
  );
  // Additional low-latency DSP controls exposed by the Effects sheet.
  final ValueNotifier<double> spatial3dPlaybackSpeedNotifier =
      ValueNotifier<double>(1.0);
  final ValueNotifier<double> spatial3dEqIntensityNotifier =
      ValueNotifier<double>(0.0);
  final ValueNotifier<double> spatial3dReverbNotifier = ValueNotifier<double>(
    0.0,
  );
  final ValueNotifier<double> spatial3dAmbienceNotifier = ValueNotifier<double>(
    0.0,
  );
  final ValueNotifier<(Duration?, Duration?)> abLoopNotifier =
      ValueNotifier<(Duration?, Duration?)>((null, null));
  String? _abLoopSongId;
  bool _abLoopFadeInProgress = false;
  Timer? _spatial3dTimer;
  double _spatial3dPhase = 0.0;
  bool get is3dAudioEnabled => spatial3dNotifier.value;
  double get spatial3dSpeed => spatial3dSpeedNotifier.value;
  StreamSubscription<int?>? _audioSessionSubscription;
  List<Song> _queue = const [];
  int? _currentIndex;
  final _realtime = RealtimePlayerService();
  bool _applyingRemoteState = false;
  bool _applyingRemoteCommand = false;
  DateTime? _lastRemoteSync;
  int _lastRealtimeRevision = 0;
  Map<String, dynamic>? _pendingRealtimeState;
  final List<Map<String, dynamic>> _pendingRealtimePlaybackEvents = [];
  Future<void>? _realtimeSyncJob;
  bool _realtimeSyncPending = false;
  bool _realtimeSyncForcePending = false;
  bool? _lastObservedPlaying;
  Timer? _backgroundSyncTimer;
  Timer? _listeningHeartbeatTimer;
  Timer? _listeningEventsTimer;

  // Maintain a substantial rolling queue without resolving every stream URL
  // up front. Django returns a ranked candidate batch; Flutter keeps the
  // unprocessed candidates locally and resolves only the next small group.
  static const int _recommendationRefillThreshold = 12;
  static const int _recommendationTargetAhead = 50;
  static const int _recommendationResolvePerRequest = 12;

  // just_audio exposes volume control, so we can make both manual and automatic
  // track transitions feel intentional without replacing the existing player.
  bool _manualTransitionInProgress = false;
  bool _replacingQueue = false;
  int _playSelectionGeneration = 0;
  int _transitionGeneration = 0;
  Future<void> _queueMutationJob = Future<void>.value();
  final _playbackCache = PlaybackCacheService();
  Timer? _cacheDebounce;
  Timer? _cacheRetryTimer;
  String? _cacheWindowKey;
  Timer? _playbackSnapshotTimer;
  DateTime? _lastPlaybackSnapshotAt;
  Future<void> _playbackSnapshotWriteJob = Future<void>.value();
  bool _restoringPlaybackSnapshot = false;
  Future<void> _remoteCommandJob = Future<void>.value();
  Future<void>? _seekJob;
  Duration? _pendingSeekPosition;

  factory GlobalAudioService() => _instance;
  GlobalAudioService._internal() {
    WidgetsBinding.instance.addObserver(this);
    _backgroundSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      // The timer keeps the realtime state reconciled while Android leaves the
      // audio foreground service alive. If the Flutter isolate is suspended,
      // resume() below performs the authoritative catch-up when it returns.
      if (_player?.playing == true) unawaited(_syncRealtime(force: true));
    });
    ready = _initialize();
    unawaited(
      _realtime.connect(
        onCommand: _handleRealtimeCommand,
        onState: _handleRealtimeState,
        onLyrics: _handleRealtimeLyrics,
        onQueue: _handleRealtimeQueue,
        onPlaybackEvent: _handleRealtimePlaybackEvent,
        onCommandResult: _handleRealtimeCommandResult,
        onOwnershipChanged: (isOwner) {
          if (isOwner) unawaited(_syncRealtime(force: true));
        },
        onConnected: () {
          // The backend keeps revisions in process memory; a server restart can
          // legitimately reset the counter, so begin a fresh revision window.
          _lastRealtimeRevision = 0;
          _pendingRealtimeState = null;
          _pendingRealtimePlaybackEvents.clear();
        },
      ),
    );
  }

  void _startListeningHeartbeat() {
    if (_listeningHeartbeatTimer != null) return;
    // Poll listening stats every ten minutes during active playback.
    // Avoid an additional request immediately when playback starts.
    _listeningHeartbeatTimer = Timer.periodic(
      const Duration(minutes: 10),
      (_) => unawaited(_sendListeningHeartbeat()),
    );
  }

  void _stopListeningHeartbeat() {
    _listeningHeartbeatTimer?.cancel();
    _listeningHeartbeatTimer = null;
  }

  void _startListeningEventsTimer() {
    if (_listeningEventsTimer != null) return;
    // Upload accumulated track events once per three-minute listening window.
    _listeningEventsTimer = Timer.periodic(
      const Duration(minutes: 3),
      (_) => unawaited(
        StatsService().flushPendingProgress(sync: !_realtime.standaloneMode),
      ),
    );
  }

  void _stopListeningEventsTimer() {
    _listeningEventsTimer?.cancel();
    _listeningEventsTimer = null;
  }

  Future<void> _sendListeningHeartbeat() async {
    if (_realtime.standaloneMode ||
        _player?.playing != true ||
        !_realtime.isPlaybackOwner) {
      return;
    }
    try {
      await StatsService().sendHeartbeat();
      _audioLog.info('STATS background listening heartbeat sent');
    } catch (error) {
      // Listening events remain in the persisted outbox for the next
      // three-minute batch; heartbeat failures must never interrupt audio.
      _audioLog.warning('STATS background heartbeat failed: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      // Android playback is hosted by the media foreground service. Keep the
      // three-minute event timer alive while that playback remains active;
      // lifecycle visibility must not cancel listening uploads.
      unawaited(StatsService().flushPendingProgress());
      unawaited(_persistPlaybackSnapshot());
    }
    if (state == AppLifecycleState.resumed) {
      if (defaultTargetPlatform == TargetPlatform.android &&
          _player?.playing == true &&
          _realtime.isPlaybackOwner) {
        _startListeningHeartbeat();
        _startListeningEventsTimer();
        // Catch up immediately after suspension/reconnection instead of
        // waiting for the next periodic tick. Failed uploads remain in outbox.
        unawaited(StatsService().flushPendingProgress(sync: true));
      }
      // Reconnect and reconcile remote playback state when the UI returns.
      unawaited(_realtime.resume());
      unawaited(_syncRealtime(force: true));
    }
  }

  Future<void> _initialize() async {
    // Background notifications are provided by the mobile plugin. Windows
    // uses the desktop just_audio implementation without initializing it.
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.windows) {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.example.loopin.audio',
        androidNotificationChannelName: 'Loopin Playback',
        androidNotificationOngoing: true,
      );
    }
    // Construct the native player before any remote settings request. The
    // previous ordering made AudioPlayer readiness depend on a Django round-trip
    // (and its 20s HTTP timeout), even when a song already had a direct URL.
    _player = AudioPlayer();
    unawaited(_playbackCache.ensureReady());
    try {
      final savedPool = await AppStorage().read(
        key: 'loopin_pool_playback_active',
      );
      if (savedPool == 'true') {
        _poolPlaybackActive = true;
      }
    } catch (_) {}
    unawaited(_loadAudioSettings());
    if (defaultTargetPlatform == TargetPlatform.android) {
      _audioSessionSubscription = _player!.androidAudioSessionIdStream.listen((
        id,
      ) {
        if (id != null) unawaited(_applyNativeEffects(id));
      });
    }
    _indexSubscription = _player!.currentIndexStream.listen((index) {
      _currentIndex = index;
      if (_replacingQueue) return;
      _scheduleUpcomingCache();
      _schedulePlaybackSnapshotPersistence();
      _currentIndexController.add(index);

      final song = index != null && index >= 0 && index < _queue.length
          ? _queue[index]
          : null;
      if (song != null) {
        _syncWebMediaSession(song: song);
        // Only the authoritative device owns recommendation generation and
        // listening statistics. Followers mirror its queue instead of creating
        // a competing recommendation list of their own.
        if (_realtime.isPlaybackOwner) {
          _recommendations.recordPlay(song);
          unawaited(StatsService().recordSongPlayed(song));
          unawaited(_refreshRecommendationsForCurrentTrack());
        }
        unawaited(_fetchLyricsForWidget(song));
      }
      // Track transitions must bypass the normal realtime throttle.
      unawaited(_syncRealtime(force: true));
      unawaited(_syncOriginIsland(force: true));
    });
    _playbackEventSubscription = _player!.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _audioLog.error('AUDIO playback error: $error');
        _audioLog.error(
          stack.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
        );
      },
    );
    _playerStateSubscription = _player!.playerStateStream.listen((state) {
      if (!_usingNativeEngine) {
        _playerStateStreamController.add(state);
      }
      if (_usingNativeEngine) return;
      if (_replacingQueue) {
        _lastObservedPlaying = state.playing;
        return;
      }
      _syncWebMediaSession();
      if (state.playing && _realtime.isPlaybackOwner) {
        _startListeningHeartbeat();
        _startListeningEventsTimer();
      } else if (!state.playing) {
        _stopListeningHeartbeat();
        _stopListeningEventsTimer();
        unawaited(_persistPlaybackSnapshot());
        if (_realtime.isPlaybackOwner) {
          unawaited(StatsService().flushPendingProgress());
        }
      }
      if (_realtime.isPlaybackOwner && _lastObservedPlaying != state.playing) {
        _lastObservedPlaying = state.playing;
        final index = _currentIndex;
        final trackId = index != null && index >= 0 && index < _queue.length
            ? _queue[index].id
            : null;
        unawaited(
          _realtime.publishPlaybackEvent(
            state.playing ? 'play' : 'pause',
            trackId: trackId,
          ),
        );
      }
      if (state.processingState == ProcessingState.completed) {
        unawaited(_handlePlaybackCompleted());
        unawaited(OriginIslandService.clear());
      } else {
        unawaited(_syncOriginIsland(force: true));
      }
    });
    _positionSubscription = _player!.positionStream.listen((pos) {
      if (!_usingNativeEngine) {
        _positionStreamController.add(pos);
        _checkAbLoop(pos);
      }
      if (_usingNativeEngine) return;
      if (_replacingQueue) return;
      _syncWebMediaSession();
      // Position ticks are local UI/lyrics updates. Explicit events and periodic
      // snapshots keep remote clients synchronized without flooding the socket.
      unawaited(_syncOriginIsland());
      _updateWidgetLyricsLine();
      final index = _currentIndex;
      final now = DateTime.now();
      if (_lastPlaybackSnapshotAt == null ||
          now.difference(_lastPlaybackSnapshotAt!) >=
              const Duration(seconds: 5)) {
        _lastPlaybackSnapshotAt = now;
        unawaited(_persistPlaybackSnapshot());
      }
      if (_realtime.isPlaybackOwner &&
          _player?.playing == true &&
          index != null &&
          index >= 0 &&
          index < _queue.length) {
        unawaited(StatsService().recordActiveProgress(pos, _queue[index]));
      }

      // Refill before the listener can hear the end of the queue. This also
      // retries recommendation generation if a previous network/stream
      // resolution attempt failed, instead of waiting until playback stops.
      if (_realtime.isPlaybackOwner &&
          !_poolPlaybackActive &&
          _remainingAhead < _recommendationRefillThreshold) {
        unawaited(_ensureRecommendations());
      }

      // Keep output volume constant during automatic transitions.
    });
    _positionDiscontinuitySubscription = _player!.positionDiscontinuityStream
        .listen(_recordRepeatedPlaybackIfNeeded);
    // If the WebSocket ownership handshake completed before the player was
    // initialized, publish the now-ready local state once initialization ends.
    unawaited(_syncRealtime(force: true));
    unawaited(_restorePlaybackSnapshot());
  }

  /// Count a LoopMode.one replay from just_audio's semantic discontinuity
  /// event. Unlike position polling, this cannot mistake a user seek back to
  /// the beginning for a completed listen.
  void _recordRepeatedPlaybackIfNeeded(PositionDiscontinuity discontinuity) {
    final player = _player;
    if (player == null ||
        !player.playing ||
        player.loopMode != LoopMode.one ||
        !_realtime.isPlaybackOwner ||
        _replacingQueue ||
        discontinuity.reason != PositionDiscontinuityReason.autoAdvance) {
      return;
    }

    final previous = discontinuity.previousEvent;
    final current = discontinuity.event;
    // autoAdvance is also used for normal next-track transitions. A repeat-one
    // loop keeps the same sequence index and restarts close to position zero.
    if (previous.currentIndex == null ||
        previous.currentIndex != current.currentIndex ||
        current.updatePosition > const Duration(milliseconds: 300)) {
      return;
    }

    final index = current.currentIndex ?? _currentIndex;
    if (index == null || index < 0 || index >= _queue.length) return;
    final song = _queue[index];

    _audioLog.info(
      'AUDIO repeat-one completed: ${song.id}; recording another play',
    );
    if (!song.id.startsWith('ytm:')) {
      _recommendations.recordPlay(song);
      _recommendations.recordCompletion(
        song,
        sessionId: StatsService().activeSessionId,
      );
    }
    unawaited(StatsService().recordSongPlayed(song));

    // Listen Together uses this event to restart listener playback at the same
    // point in the track without relying on a queue-index change.
    _repeatEventController.add(null);
  }

  Future<void> _loadAudioSettings() async {
    try {
      final settings = await AudioSettingsService().load();
      _audioSettings = settings;
      _audioLog.info('AUDIO settings loaded in background');
    } catch (error) {
      _audioLog.warning('AUDIO settings unavailable; using defaults: $error');
    }
  }

  void _syncWebMediaSession({Song? song}) {
    if (!kIsWeb) return;
    final activePlayer = _player;
    if (activePlayer == null) return;

    final index = activePlayer.currentIndex ?? _currentIndex;
    final activeSong =
        song ??
        (index != null && index >= 0 && index < _queue.length
            ? _queue[index]
            : null);
    if (activeSong == null) {
      MediaSessionService.clear();
      return;
    }

    MediaSessionService.update(
      title: TrackNormalizer.unescapeHtml(activeSong.title),
      artist: TrackNormalizer.unescapeHtml(activeSong.artist),
      album: activeSong.album == null
          ? 'Loopin'
          : TrackNormalizer.unescapeHtml(activeSong.album!),
      artworkUrl: activeSong.imageUrl,
      playing: activePlayer.playing,
      position: activePlayer.position,
      duration: activePlayer.duration,
      onPlay: () async {
        if (!_realtime.isPlaybackOwner) {
          await _realtime.sendCommand('play');
          return;
        }
        final currentPlayer = await player;
        unawaited(currentPlayer.play());
      },
      onPause: () async {
        if (!_realtime.isPlaybackOwner) {
          await _realtime.sendCommand('pause');
          return;
        }
        final currentPlayer = await player;
        await currentPlayer.pause();
      },
      onNext: next,
      onPrevious: previous,
      onSeek: seek,
    );
  }

  AudioPlayer? get currentPlayer => _player;
  Future<AudioPlayer> get player async {
    await ready;
    return _player!;
  }

  Stream<List<Song>> get queueStream => _queueController.stream;
  Stream<int?> get currentIndexStream => _currentIndexController.stream;
  Stream<Duration> get seekEventStream => _seekEventController.stream;
  Stream<void> get repeatEventStream => _repeatEventController.stream;
  Stream<Duration> get positionStream => _positionStreamController.stream;
  Stream<PlayerState> get playerStateStream =>
      _playerStateStreamController.stream;
  Duration get currentPosition =>
      _usingNativeEngine ? _nativePosition : (_player?.position ?? Duration.zero);
  Duration? get currentDuration => _usingNativeEngine
      ? (_nativeDuration > Duration.zero ? _nativeDuration : null)
      : _player?.duration;
  bool get isPlaying =>
      _usingNativeEngine ? _nativePlaying : (_player?.playing ?? false);
  List<Song> get queue => List.unmodifiable(_queue);
  int? get currentIndex => _currentIndex;

  Future<void> seek(Duration position) async {
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendCommand('seek', positionMs: position.inMilliseconds);
      return;
    }
    if (_usingNativeEngine) {
      var target = position.isNegative ? Duration.zero : position;
      if (_nativeDuration > Duration.zero && target > _nativeDuration) {
        target = _nativeDuration;
      }
      await NativeAudioEngineService().seek(target.inMilliseconds);
      _nativePosition = target;
      _positionStreamController.add(target);
      _seekEventController.add(target);
      return;
    }
    final p = await player;
    final duration = p.duration;
    var target = position.isNegative ? Duration.zero : position;
    if (duration != null && target > duration) target = duration;
    _pendingSeekPosition = target;
    final activeJob = _seekJob;
    if (activeJob != null) {
      await activeJob;
      return;
    }
    final job = _drainSeekRequests(p);
    _seekJob = job;
    try {
      await job;
    } finally {
      if (identical(_seekJob, job)) _seekJob = null;
      if (_pendingSeekPosition != null) {
        unawaited(seek(_pendingSeekPosition!));
      }
    }
    final activeIndex = _currentIndex;
    final activeSong =
        activeIndex != null && activeIndex >= 0 && activeIndex < _queue.length
        ? _queue[activeIndex]
        : null;
    _seekEventController.add(p.position);
    unawaited(
      _realtime.publishPlaybackEvent(
        'seek',
        positionMs: p.position.inMilliseconds,
        trackId: activeSong?.id,
      ),
    );
    unawaited(_syncRealtime(force: true));
  }

  Future<void> _drainSeekRequests(AudioPlayer player) async {
    while (_pendingSeekPosition != null) {
      final target = _pendingSeekPosition!;
      _pendingSeekPosition = null;
      try {
        await player.seek(target);
      } catch (error) {
        _audioLog.warning('AUDIO seek failed: $error');
      }
    }
  }

  Future<void> playAtIndex(int index) async {
    _playSelectionGeneration++;
    if (!_realtime.isPlaybackOwner) {
      if (index >= 0 && index < _queue.length) {
        final song = _queue[index];
        await _realtime.sendPlayTrack({
          'id': song.id,
          'title': song.title,
          'artist': song.artist,
          'album': song.album,
          'image_url': song.imageUrl,
          'language': song.language,
          'genre': song.genre,
          'tempo': song.tempo,
          'duration_seconds': song.durationSeconds,
        });
      }
      return;
    }
    final p = await player;
    if (_manualTransitionInProgress ||
        index < 0 ||
        index >= _queue.length ||
        index >= (p.sequence?.length ?? 0)) {
      return;
    }
    if (index == (p.currentIndex ?? _currentIndex)) {
      if (!p.playing) {
        unawaited(
          p.play().catchError((Object error, StackTrace stack) {
            _audioLog.error('AUDIO resume failed: $error');
          }),
        );
      }
      return;
    }
    await _transitionToIndex(p, index);
    await _syncRealtime(force: true);
  }

  Future<void> setQueue(
    List<Song> songs, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    int? selectionGeneration,
    bool generateRecommendations = true,
    bool recordSelection = true,
    bool poolMode = false,
  }) async {
    if (songs.isEmpty) return;
    await _playbackCache.ensureReady();
    final activePlayer = await player;
    final previousMutation = _queueMutationJob;
    final mutationDone = Completer<void>();
    _queueMutationJob = mutationDone.future;
    try {
      await previousMutation;
      // A newer Home/Search selection may have arrived while this request was
      // waiting for a previous source mutation. Never let an older tap win.
      if (selectionGeneration != null &&
          selectionGeneration != _playSelectionGeneration) {
        return;
      }
      _queueGeneration++;
      _poolPlaybackActive = poolMode;
      unawaited(
        AppStorage()
            .write(
              key: 'loopin_pool_playback_active',
              value: poolMode ? 'true' : 'false',
            )
            .catchError((Object _) {}),
      );
      if (poolMode) {
        await activePlayer.setLoopMode(LoopMode.all);
      } else if (activePlayer.loopMode == LoopMode.all) {
        await activePlayer.setLoopMode(LoopMode.off);
      }
      // A new explicit queue selection invalidates any unprocessed candidates
      // generated for the previous seed track.
      _pendingRecommendationCandidates = [];
      _dismissedRecommendationIds.clear();
      _dismissedRecommendationKeys.clear();
      _manualTransitionInProgress = false;

      final sources = songs.map(_audioSourceFor).toList();
      final safeIndex = initialIndex.clamp(0, sources.length - 1);
      final nextPlaylist = ConcatenatingAudioSource(children: sources);

      // Keep the old queue metadata intact until just_audio confirms that the
      // replacement source has loaded successfully.
      _replacingQueue = true;
      try {
        // Attach the source without waiting for full media preloading. The
        // subsequent play() call starts loading and buffering immediately.
        await activePlayer
            .setAudioSource(
              nextPlaylist,
              initialIndex: safeIndex,
              initialPosition: initialPosition,
              preload: false,
            )
            .timeout(const Duration(seconds: 15));
        _queue = List.of(songs);
        _playlist = nextPlaylist;
        _currentIndex = safeIndex;
        unawaited(_cacheComebackSongs(_queue));
      } catch (_) {
        _currentIndex = activePlayer.currentIndex;
        _currentIndexController.add(_currentIndex);
        rethrow;
      } finally {
        _replacingQueue = false;
      }

      _publishQueue();
      _currentIndexController.add(_currentIndex);
      final selectedSong = _queue[safeIndex];
      _syncWebMediaSession(song: selectedSong);
      if (_realtime.isPlaybackOwner && recordSelection) {
        // Keep YouTube-only IDs out of the Django/Monochrome recommendation
        // history; general playback statistics can still record the track.
        if (!selectedSong.id.startsWith('ytm:')) {
          _recommendations.recordPlay(selectedSong);
        }
        unawaited(StatsService().recordSongPlayed(selectedSong));
      }
      unawaited(_fetchLyricsForWidget(selectedSong));
    } finally {
      _replacingQueue = false;
      mutationDone.complete();
    }
    unawaited(_syncOriginIsland(force: true));
    // Queue replacement is a track-selection event; publish the new track
    // and ordered queue immediately instead of waiting for the 20s snapshot.
    unawaited(_syncRealtime(force: true));
    // Queue selections from library, playlists, history and other player
    // entry points must receive the same recommendation refill as search.
    if (generateRecommendations && _realtime.isPlaybackOwner) {
      unawaited(_ensureRecommendations(force: true));
    }
  }

  /// Drop the old generated queue while keeping the currently playing track
  /// and its playhead. The next refill is generated from the fresh profile.
  Future<void> clearUpcomingRecommendationQueue() async {
    if (!_realtime.isPlaybackOwner) return;
    final activePlayer = await player;
    final index = activePlayer.currentIndex ?? _currentIndex;
    if (index == null || index < 0 || index >= _queue.length) {
      _pendingRecommendationCandidates = [];
      return;
    }
    final currentSong = _queue[index];
    final position = activePlayer.position;
    final wasPlaying = activePlayer.playing;
    _pendingRecommendationCandidates = [];
    _recommendationFailures = 0;
    _nextRecommendationRetryAt = null;
    await setQueue(
      [currentSong],
      initialPosition: position,
      generateRecommendations: false,
      recordSelection: false,
    );
    if (wasPlaying) {
      unawaited(
        activePlayer.play().catchError((Object error, StackTrace stack) {
          _audioLog.error(
            'AUDIO resume after recommendation reset failed: $error',
          );
        }),
      );
    }
    // Refill immediately with whichever engine is now selected.
    unawaited(_ensureRecommendations(force: true));
  }

  /// Starts a dedicated Loopin Pool queue and repeats the entire collection.
  /// Recommendation refill is intentionally disabled while this mode is active.
  Future<void> playPool(List<Song> songs, {int initialIndex = 0}) async {
    if (songs.isEmpty) return;
    if (!_realtime.isPlaybackOwner) {
      throw StateError(
        'Leave the active Listen Together session to play your own Pool.',
      );
    }

    final selectionGeneration = ++_playSelectionGeneration;
    final safeStart = initialIndex.clamp(0, songs.length - 1).toInt();
    final ordered = <Song>[
      ...songs.sublist(safeStart),
      ...songs.sublist(0, safeStart),
    ];

    // Resolve only the selected track first so Pool playback starts immediately.
    Song? firstPlayable;
    var firstOffset = 0;
    for (var i = 0; i < ordered.length; i++) {
      final candidate = ordered[i];
      try {
        final mediaUrl = candidate.mediaUrl.isNotEmpty
            ? candidate.mediaUrl
            : await _resolvePlaybackUrl(
                candidate,
                quality: _audioSettings.quality,
              );
        if (mediaUrl != null && mediaUrl.isNotEmpty) {
          firstPlayable = Song(
            id: candidate.id,
            title: candidate.title,
            artist: candidate.artist,
            album: candidate.album,
            imageUrl: candidate.imageUrl,
            mediaUrl: mediaUrl,
            isrc: candidate.isrc,
            language: candidate.language,
            durationSeconds: candidate.durationSeconds,
            tempo: candidate.tempo,
            genre: candidate.genre,
            lyricsId: candidate.lyricsId,
          );
          firstOffset = i;
          break;
        }
      } catch (_) {}
    }

    if (firstPlayable == null) {
      throw StateError('No playable tracks could be resolved from your Pool.');
    }
    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }

    await setQueue(
      [firstPlayable],
      initialIndex: 0,
      selectionGeneration: selectionGeneration,
      generateRecommendations: false,
      recordSelection: true,
      poolMode: true,
    );
    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }

    final activePlayer = await player;
    await activePlayer.setLoopMode(LoopMode.all);
    unawaited(
      activePlayer.play().catchError((Object error, StackTrace stack) {
        _audioLog.error('AUDIO pool play failed: $error');
      }),
    );

    final remaining = ordered.skip(firstOffset + 1).toList();
    if (remaining.isNotEmpty) {
      unawaited(
        _appendRemainingPoolSongs(
          remaining,
          selectionGeneration: selectionGeneration,
          queueGeneration: _queueGeneration,
        ),
      );
    }
  }

  Future<void> _appendRemainingPoolSongs(
    List<Song> remaining, {
    required int selectionGeneration,
    required int queueGeneration,
  }) async {
    final playlist = _playlist;
    if (playlist == null) return;
    for (var offset = 0; offset < remaining.length; offset += 4) {
      if (!_realtime.isPlaybackOwner ||
          selectionGeneration != _playSelectionGeneration ||
          queueGeneration != _queueGeneration ||
          !_poolPlaybackActive ||
          !identical(_playlist, playlist)) {
        return;
      }
      final batch = remaining.skip(offset).take(4).toList();
      final resolved = await _resolveRemoteQueue(batch);
      if (!_realtime.isPlaybackOwner ||
          selectionGeneration != _playSelectionGeneration ||
          queueGeneration != _queueGeneration ||
          !_poolPlaybackActive ||
          !identical(_playlist, playlist)) {
        return;
      }
      for (final song in resolved) {
        if (song.mediaUrl.isEmpty && _playbackCache.readyPath(song.id) == null) {
          continue;
        }
        if (_queue.any((existing) => existing.id == song.id)) continue;
        try {
          await playlist.add(_audioSourceFor(song));
          if (queueGeneration != _queueGeneration ||
              !identical(_playlist, playlist)) {
            return;
          }
          _queue = [..._queue, song];
          _publishQueue();
        } catch (_) {}
      }
    }
  }

  Future<void> playSong(Song song, {List<Song>? context}) async {
    if (Song.isBlockedAlbum(song.album)) {
      throw StateError('This album is unavailable on Loopin.');
    }
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendPlayTrack({
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'image_url': song.imageUrl,
        'language': song.language,
        'genre': song.genre,
        'duration_seconds': song.durationSeconds,
      });
      return;
    }
    // Explicit selections must resolve a fresh stream instead of reusing a
    // possibly stale queue entry with an expired media URL.
    final selectionGeneration = ++_playSelectionGeneration;
    final startupTimer = Stopwatch()..start();
    _audioLog.info('AUDIO start requested: ${song.id}');
    final services = ServiceConfigService();
    // Never put a network round-trip on the tap-to-play path. Use the last
    // known service configuration (fail open before the first response) and
    // refresh it in the background for the next selection.
    final streamingEnabled = services.enabledCached('streaming');
    final highQualityEnabled = services.enabledCached('high_quality_audio');
    unawaited(services.refresh());
    if (!streamingEnabled) {
      throw StateError('Music streaming is temporarily unavailable.');
    }
    if (!highQualityEnabled && _audioSettings.quality == '320') {
      _audioSettings = _audioSettings.copyWith(quality: 'auto');
    }
    final quality = highQualityEnabled ? _audioSettings.quality : 'auto';
    // Start fetching the web auth token alongside stream resolution. Both
    // operations are needed for the authenticated browser proxy, but neither
    // should unnecessarily wait for the other to begin.
    final accessTokenFuture = kIsWeb
        ? AuthService().accessToken().catchError((Object _) => null)
        : Future<String?>.value(null);
    Song streamSong = song;
    String? directMediaUrl;
    try {
      if (song.id.startsWith('ytm:')) {
        final matched = await _matchCatalogSongFromMetadata(song);
        if (matched != null) {
          streamSong = matched;
          directMediaUrl = await MonochromeApi().resolveStream(
            matched,
            quality: quality,
          );
        }
      } else {
        directMediaUrl = await MonochromeApi().resolveStream(
          song,
          quality: quality,
        );
      }
      _audioLog.info(
        'AUDIO stream resolution completed in ${startupTimer.elapsedMilliseconds}ms: ${song.id}',
      );
    } catch (error) {
      _audioLog.error(
        'AUDIO stream resolution failed after ${startupTimer.elapsedMilliseconds}ms: $error',
      );
      rethrow;
    }
    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }
    if (directMediaUrl == null) {
      throw StateError('No playable stream was found for "${song.title}".');
    }

    // Web playback uses a lightweight Django redirect to the provider's
    // media URL. The browser then downloads audio from the provider directly,
    // rather than relaying every audio byte through Render. Keep the authenticated
    // byte proxy available as a fallback for signed-in sessions if source setup
    // fails. Native platforms continue to use the direct provider URL.
    final accessToken = await accessTokenFuture;
    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }
    String? redirectMediaUrl;
    String? proxyMediaUrl;
    if (kIsWeb &&
        !_realtime.standaloneMode &&
        !streamSong.id.startsWith('ytm:')) {
      redirectMediaUrl = Uri.parse(
        '${AuthService.baseUrl}/catalog/music/stream/${Uri.encodeComponent(streamSong.id)}/',
      ).replace(queryParameters: {'redirect': '1'}).toString();
      if (accessToken != null && accessToken.isNotEmpty) {
        proxyMediaUrl = Uri.parse(
          '${AuthService.baseUrl}/catalog/music/stream/${Uri.encodeComponent(streamSong.id)}/',
        ).replace(queryParameters: {'proxy': '1', 'token': accessToken}).toString();
      }
    }
    final playableSong = Song(
      id: song.id,
      title: TrackNormalizer.unescapeHtml(song.title),
      artist: TrackNormalizer.unescapeHtml(song.artist),
      album: song.album != null
          ? TrackNormalizer.unescapeHtml(song.album!)
          : null,
      imageUrl: song.imageUrl,
      mediaUrl: kIsWeb ? (redirectMediaUrl ?? directMediaUrl) : directMediaUrl,
      isrc: song.isrc,
      language: song.language,
      durationSeconds: song.durationSeconds,
      tempo: song.tempo,
      genre: song.genre,
      lyricsId: song.lyricsId,
    );

    final remainingContext = <Song>[];
    if (context != null && context.isNotEmpty) {
      final startIndex = context.indexWhere(
        (s) => s.id == song.id || TrackNormalizer.isDuplicate(s, song),
      );
      final orderedList = startIndex >= 0
          ? [...context.skip(startIndex + 1), ...context.take(startIndex)]
          : context
                .where(
                  (s) =>
                      s.id != song.id && !TrackNormalizer.isDuplicate(s, song),
                )
                .toList();

      for (final candidate in orderedList) {
        if (!remainingContext.any(
              (existing) => TrackNormalizer.isDuplicate(existing, candidate),
            ) &&
            !TrackNormalizer.isDuplicate(song, candidate)) {
          remainingContext.add(candidate);
        }
      }
    }

    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }
    try {
      await setQueue(
        [playableSong],
        selectionGeneration: selectionGeneration,
        generateRecommendations: false,
      );
      _audioLog.info(
        'AUDIO source attached in ${startupTimer.elapsedMilliseconds}ms: ${song.id}',
      );
    } catch (error) {
      if (!_realtime.isPlaybackOwner ||
          selectionGeneration != _playSelectionGeneration) {
        return;
      }
      _audioLog.warning('Primary audio source failed: $error');
      if (proxyMediaUrl == null) rethrow;
      final proxySong = Song(
        id: playableSong.id,
        title: playableSong.title,
        artist: playableSong.artist,
        album: playableSong.album,
        imageUrl: playableSong.imageUrl,
        mediaUrl: proxyMediaUrl,
        isrc: playableSong.isrc,
        language: playableSong.language,
        durationSeconds: playableSong.durationSeconds,
        tempo: playableSong.tempo,
        genre: playableSong.genre,
        lyricsId: playableSong.lyricsId,
      );
      await setQueue(
        [proxySong],
        selectionGeneration: selectionGeneration,
        generateRecommendations: false,
      );
    }
    if (!_realtime.isPlaybackOwner ||
        selectionGeneration != _playSelectionGeneration) {
      return;
    }
    final player = await this.player;

    // just_audio's play() future completes when playback stops or finishes,
    // not when playback has merely started. Do not await it here: awaiting it
    // would defer recommendation generation until the selected song ends.
    // Kick off playback first, then let queue generation run independently.
    unawaited(
      player.play().catchError((Object error, StackTrace stack) {
        _audioLog.error('AUDIO failed to start playback: $error');
        _audioLog.error(
          stack.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
        );
      }),
    );
    // Position progress is the first reliable client-side signal that decoded
    // audio is advancing. Keep this diagnostic independent of play()'s future,
    // which intentionally completes only when playback stops.
    unawaited(
      player.positionStream
          .firstWhere((position) => position > Duration.zero)
          .timeout(const Duration(seconds: 30))
          .then((_) {
            _audioLog.success(
              'AUDIO first playback progress after ${startupTimer.elapsedMilliseconds}ms: ${song.id}',
            );
          })
          .catchError((Object error) {
            _audioLog.warning('AUDIO no playback progress within 30s: $error');
          }),
    );

    // Permission prompts and now-playing metadata must not delay audio start.
    if (!_originPermissionRequested) {
      _originPermissionRequested = true;
      unawaited(OriginIslandService.requestNotificationPermission());
    }
    unawaited(_syncOriginIsland(force: true));

    // Start personalized discovery alongside playback. A context/playlist
    // queue is preserved, while backend recommendations fill the rolling queue.
    _pendingRecommendationCandidates = remainingContext;
    unawaited(_ensureRecommendations(force: true));
  }

  Future<Song?> _matchCatalogSongFromMetadata(Song song) async {
    final rawTitle = TrackNormalizer.unescapeHtml(song.title).trim();
    if (rawTitle.isEmpty) return null;
    final cleanTitle = TrackNormalizer.normalizeTitle(rawTitle);
    final titleQuery = cleanTitle.isNotEmpty ? cleanTitle : rawTitle;
    final rawArtist = TrackNormalizer.unescapeHtml(
      song.artist,
    ).split('•').first.trim();
    final cleanArtist = TrackNormalizer.primaryArtist(rawArtist);
    final artistTokens = TrackNormalizer.extractArtistTokens(rawArtist).toSet();

    var candidates = await MonochromeApi().searchPage(
      '$titleQuery $cleanArtist'.trim(),
      limit: 5,
    );
    if (candidates.isEmpty && cleanArtist.isNotEmpty) {
      candidates = await MonochromeApi().searchPage(titleQuery, limit: 5);
    }
    if (candidates.isEmpty) return null;

    Song best = candidates.first;
    var bestScore = -1;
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
    return best;
  }

  Future<String?> resolveDownloadSource(Song song) async {
    await _playbackCache.ensureReady();
    final cached = _playbackCache.readyPath(song.id);
    if (cached != null) return cached;
    if (song.mediaUrl.startsWith('http://') ||
        song.mediaUrl.startsWith('https://')) {
      return song.mediaUrl;
    }
    return _resolvePlaybackUrl(song, quality: _audioSettings.quality);
  }

  Future<String?> _resolvePlaybackUrl(
    Song song, {
    required String quality,
  }) async {
    // V2 queue entries carry YouTube Music metadata with a ytm: ID; resolve a
    // matching track in Loopin's catalog using its title and artist metadata.
    var target = song;
    if (song.id.startsWith('ytm:')) {
      final matched = await _matchCatalogSongFromMetadata(song);
      if (matched == null) return null;
      target = matched;
    }
    final direct = await MonochromeApi().resolveStream(
      target,
      quality: quality,
    );
    if (direct == null) return null;

    final token = await AuthService().accessToken();
    // The Django proxy is required for browser CORS, but native Windows and
    // mobile players should use the provider URL directly. Proxying every
    // queued track on native platforms can turn a valid stream into a response
    // that the platform audio decoder cannot consume reliably.
    if (!kIsWeb ||
        _realtime.standaloneMode ||
        token == null ||
        token.isEmpty) {
      return direct;
    }

    return Uri.parse(
      '${AuthService.baseUrl}/catalog/music/stream/${Uri.encodeComponent(target.id)}/',
    ).replace(queryParameters: {'proxy': '1', 'token': token}).toString();
  }

  Future<List<Song>> _resolveRemoteQueue(List<Song> songs) async {
    final resolved = <Song>[];
    // Resolve in small batches to avoid opening dozens of provider requests
    // when a follower joins an already-running long queue.
    for (var offset = 0; offset < songs.length; offset += 4) {
      final batch = songs.skip(offset).take(4).toList();
      final playableBatch = await Future.wait(
        batch.map((song) async {
          try {
            final mediaUrl = await _resolvePlaybackUrl(
              song,
              quality: _audioSettings.quality,
            );
            if (mediaUrl == null) return song;
            return Song(
              id: song.id,
              title: song.title,
              artist: song.artist,
              album: song.album,
              imageUrl: song.imageUrl,
              mediaUrl: mediaUrl,
              isrc: song.isrc,
              language: song.language,
              durationSeconds: song.durationSeconds,
              tempo: song.tempo,
              genre: song.genre,
              lyricsId: song.lyricsId,
            );
          } catch (error) {
            _audioLog.warning(
              'Remote queue stream resolution failed for ${song.id}: $error',
            );
            return song;
          }
        }),
      );
      resolved.addAll(playableBatch);
    }
    return resolved;
  }

  String _recommendationDismissalKey(Song song) {
    // Preserve Unicode titles/artists (including Malayalam, Tamil and Hindi)
    // rather than using the ASCII-only recommendation normalizer.
    String clean(String value) => TrackNormalizer.unescapeHtml(value)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\\s+'), ' ')
        .trim();
    return '${clean(song.title)}|${clean(song.artist)}';
  }

  bool _wasRecommendationDismissed(Song song) =>
      _dismissedRecommendationIds.contains(song.id) ||
      _dismissedRecommendationKeys.contains(_recommendationDismissalKey(song));

  String _recommendationArtistKey(String artist) =>
      TrackNormalizer.unescapeHtml(artist)
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  List<Song> _buildV2RecommendationSeeds(
    Song current,
    List<Map<String, dynamic>> listeningHistory,
    List<Song> likedSongs,
  ) {
    final seeds = <Song>[current];
    final seenIds = <String>{current.id};
    final seenArtists = <String>{_recommendationArtistKey(current.artist)};

    final candidates = <Song>[
      for (final entry in listeningHistory)
        Song(
          id: entry['song_id']?.toString() ?? '',
          title: entry['title']?.toString() ?? '',
          artist: entry['artist']?.toString() ?? '',
          album: entry['album']?.toString(),
          imageUrl: entry['image_url']?.toString() ?? '',
          mediaUrl: '',
        ),
      ...likedSongs,
    ];

    for (final candidate in candidates) {
      if (!candidate.id.startsWith('ytm:') ||
          candidate.id == current.id ||
          !seenIds.add(candidate.id)) {
        continue;
      }
      final artist = _recommendationArtistKey(candidate.artist);
      if (artist.isNotEmpty && !seenArtists.add(artist)) continue;
      seeds.add(candidate);
      if (seeds.length >= 3) break;
    }
    return seeds;
  }

  List<Song> _diversifyV2Recommendations(
    List<Song> candidates, {
    int limit = 50,
  }) {
    final selected = <Song>[];
    final deferred = <Song>[];
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final artistCounts = <String, int>{};
    final albumCounts = <String, int>{};

    for (final song in candidates) {
      if (song.id.isEmpty || !seenIds.add(song.id)) continue;
      final key = _recommendationDismissalKey(song);
      if (!seenKeys.add(key)) continue;
      final artist = _recommendationArtistKey(song.artist);
      final album = _recommendationArtistKey(song.album ?? '');
      final artistLimit = (selected.length ~/ 10 + 1) * 2;
      final artistCrowded =
          artist.isNotEmpty && (artistCounts[artist] ?? 0) >= artistLimit;
      final albumCrowded =
          album.isNotEmpty && (albumCounts[album] ?? 0) >= 2;
      if (artistCrowded || albumCrowded) {
        deferred.add(song);
        continue;
      }
      selected.add(song);
      if (artist.isNotEmpty) {
        artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
      }
      if (album.isNotEmpty) {
        albumCounts[album] = (albumCounts[album] ?? 0) + 1;
      }
      if (selected.length >= limit) break;
    }

    if (selected.length < limit) {
      for (final song in deferred) {
        if (selected.length >= limit) break;
        selected.add(song);
      }
    }
    return selected;
  }

  int get _remainingAhead {
    final index = _currentIndex;
    if (index == null || index < 0 || index >= _queue.length) return 0;
    return _queue.length - index - 1;
  }

  Future<void> _ensureRecommendations({bool force = false}) {
    if (_poolPlaybackActive) return Future<void>.value();
    final activeJob = _recommendationJob;
    if (activeJob != null) {
      if (_recommendationJobGeneration == _queueGeneration && !force) {
        return activeJob;
      }
      return activeJob
          .catchError((Object _) {})
          .then((_) => _ensureRecommendations(force: force));
    }
    final retryAt = _nextRecommendationRetryAt;
    if (!force && retryAt != null && DateTime.now().isBefore(retryAt)) {
      return Future<void>.value();
    }
    if (force) _nextRecommendationRetryAt = null;
    _recommendationJobGeneration = _queueGeneration;
    _recommendationJob = _populateRecommendations(force: force).whenComplete(
      () {
        _recommendationJob = null;
        _recommendationJobGeneration = null;
      },
    );
    return _recommendationJob!;
  }

  Future<void> _handlePlaybackCompleted() {
    if (_completionAdvanceJob != null) return _completionAdvanceJob!;
    _completionAdvanceJob = _advanceAfterCompletion().whenComplete(() {
      _completionAdvanceJob = null;
    });
    return _completionAdvanceJob!;
  }

  Future<void> _advanceAfterCompletion() async {
    if (!_realtime.isPlaybackOwner) return;
    final player = await this.player;
    final completedIndex = player.currentIndex ?? _currentIndex;
    if (completedIndex != null &&
        completedIndex >= 0 &&
        completedIndex < _queue.length) {
      final completedSong = _queue[completedIndex];
      if (!completedSong.id.startsWith('ytm:')) {
        _recommendations.recordCompletion(
          completedSong,
          sessionId: StatsService().activeSessionId,
        );
      }
    }

    // just_audio normally advances while a next source is loaded. If the queue
    // ran dry, however, it enters completed; adding sources later does not
    // restart it. Force a refill attempt and explicitly resume the next source.
    if (player.loopMode == LoopMode.one ||
        player.processingState != ProcessingState.completed) {
      return;
    }

    await _ensureRecommendations(force: true);
    if (player.processingState != ProcessingState.completed) return;

    final index = player.currentIndex ?? completedIndex;
    if (index == null) return;
    final nextIndex = index + 1;
    final sequenceLength = player.sequence?.length ?? 0;
    if (nextIndex >= sequenceLength || nextIndex >= _queue.length) {
      _audioLog.warning(
        'Playback completed with no playable next track; queue refill failed or returned no playable songs.',
      );
      return;
    }

    try {
      await player.seek(Duration.zero, index: nextIndex);
      unawaited(
        player.play().catchError((Object error, StackTrace stack) {
          _audioLog.error('AUDIO play failed: $error');
        }),
      );
      _audioLog.success('Auto-advanced to next track after queue refill.');
      await _syncRealtime(force: true);
    } catch (error) {
      _audioLog.error('Auto-advance failed after track completion: $error');
    }
  }

  void _scheduleRecommendationRetry() {
    _recommendationFailures = (_recommendationFailures + 1).clamp(1, 5).toInt();
    final seconds = (5 * (1 << (_recommendationFailures - 1)))
        .clamp(5, 80)
        .toInt();
    _nextRecommendationRetryAt = DateTime.now().add(Duration(seconds: seconds));
  }

  Future<void> _refreshRecommendationsForCurrentTrack() async {
    if (!_realtime.isPlaybackOwner) return;
    // Track changes should preserve the upcoming queue. The refill method
    // appends unique recommendations only when the remaining queue is short.
    await _ensureRecommendations();
  }

  Future<void> _populateRecommendations({bool force = false}) async {
    if (!_realtime.isPlaybackOwner) return;
    if (_currentIndex == null ||
        _currentIndex! < 0 ||
        _currentIndex! >= _queue.length) {
      return;
    }
    if (!force && _remainingAhead >= _recommendationRefillThreshold) return;

    final playlist = _playlist;
    if (playlist == null) {
      return;
    }
    final queueGeneration = _queueGeneration;

    // This is a rolling queue, not a one-shot playlist. Whenever the listener
    // gets close to the end, ask Django for another page and keep doing that
    // until there is a healthy amount of music ahead. If stream resolution
    // rejects some candidates, later candidates are still attempted.
    var attempts = 0;
    while (_realtime.isPlaybackOwner &&
        attempts < 6 &&
        _remainingAhead < _recommendationTargetAhead) {
      attempts++;
      final currentIndex = _currentIndex;
      if (currentIndex == null ||
          currentIndex < 0 ||
          currentIndex >= _queue.length) {
        return;
      }
      final current = _queue[currentIndex];
      _audioLog.record('queue.refill.start', {
        'attempt': attempts,
        'queue_generation': queueGeneration,
        'current_index': currentIndex,
        'current_track_id': current.id,
        'current_title': current.title,
        'current_artist': current.artist,
        'queue_length': _queue.length,
        'remaining_ahead': _remainingAhead,
        'pending_candidates': _pendingRecommendationCandidates.length,
        'target_ahead': _recommendationTargetAhead,
      });

      List<Song> recommendations;
      try {
        // Consume the previous ranked batch before asking Django to discover
        // more candidates. This avoids repeating the same provider searches
        // for every +12 refill and keeps recommendation generation off the
        // playback-critical path.
        _pendingRecommendationCandidates = _pendingRecommendationCandidates
            .where((song) => !_wasRecommendationDismissed(song))
            .toList();
        if (_pendingRecommendationCandidates.isNotEmpty) {
          // Consume only the next resolution-sized slice. Clearing the whole
          // buffer here discarded every candidate beyond the first 12.
          final takeCount = _pendingRecommendationCandidates.length.clamp(
            1,
            _recommendationResolvePerRequest,
          );
          recommendations = _pendingRecommendationCandidates
              .take(takeCount)
              .toList();
          _pendingRecommendationCandidates = _pendingRecommendationCandidates
              .skip(takeCount)
              .toList();
        } else {
          final engine = RecommendationEngineService();
          await engine.initialize();
          if (engine.isV2Enabled) {
            final localData = LocalDataService();
            final exposureHistory =
                await localData.loadRecommendationHistory();
            final listeningHistory = await localData.loadListeningHistory();
            final likedSongs = await localData.loadLikedSongs();
            final seeds = _buildV2RecommendationSeeds(
              current,
              listeningHistory,
              likedSongs,
            );
            recommendations = await YouTubeMusicService()
                .recommendationsForSeeds(seeds, limit: 50);

            if (queueGeneration != _queueGeneration ||
                !identical(_playlist, playlist)) {
              return;
            }

            // Keep the 30-song listening history separate from the longer
            // recommendation cooldown. Relax the exposure window when a
            // provider returns a small pool so the queue can still recover.
            final playedIds = listeningHistory
                .take(20)
                .map((entry) => entry['song_id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toSet();
            final relaxedPlayedIds = listeningHistory
                .take(8)
                .map((entry) => entry['song_id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toSet();
            final exposedIds = exposureHistory
                .take(120)
                .map((entry) => entry['song_id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toSet();
            final activeQueueIds = _queue.map((song) => song.id).toSet();
            bool eligible(Song song, Set<String> blockedExposure) =>
                !playedIds.contains(song.id) &&
                !blockedExposure.contains(song.id) &&
                !activeQueueIds.contains(song.id) &&
                !_wasRecommendationDismissed(song) &&
                !TrackNormalizer.isDuplicate(song, current);

            var fresh = recommendations
                .where((song) => eligible(song, exposedIds))
                .toList();
            if (fresh.length < _recommendationResolvePerRequest) {
              final relaxedExposureIds = exposureHistory
                  .take(40)
                  .map((entry) => entry['song_id']?.toString() ?? '')
                  .where((id) => id.isNotEmpty)
                  .toSet();
              fresh = recommendations
                  .where((song) => eligible(song, relaxedExposureIds))
                  .toList();
            }
            if (fresh.length < _recommendationResolvePerRequest) {
              final lastChanceExposureIds = exposureHistory
                  .take(10)
                  .map((entry) => entry['song_id']?.toString() ?? '')
                  .where((id) => id.isNotEmpty)
                  .toSet();
              fresh = recommendations.where((song) {
                return !relaxedPlayedIds.contains(song.id) &&
                    !lastChanceExposureIds.contains(song.id) &&
                    !activeQueueIds.contains(song.id) &&
                    !_wasRecommendationDismissed(song) &&
                    !TrackNormalizer.isDuplicate(song, current);
              }).toList();
            }
            recommendations = _diversifyV2Recommendations(
              fresh,
              limit: 50,
            );
          } else {
            recommendations = await _recommendations.buildRecommendations(
              current,
              limit: 50,
              currentQueue: _queue,
            );
          }
          if (queueGeneration != _queueGeneration ||
              !identical(_playlist, playlist)) {
            return;
          }
          recommendations = recommendations
              .where((song) => !_wasRecommendationDismissed(song))
              .toList();
          if (recommendations.length > _recommendationResolvePerRequest) {
            _pendingRecommendationCandidates = recommendations
                .skip(_recommendationResolvePerRequest)
                .toList();
            recommendations = recommendations
                .take(_recommendationResolvePerRequest)
                .toList();
          }
        }
      } catch (error, stackTrace) {
        _scheduleRecommendationRetry();
        _audioLog.warning(
          'Recommendation page failed; retry scheduled: $error\n$stackTrace',
        );
        return;
      }

      _audioLog.record('queue.refill.candidates', {
        'attempt': attempts,
        'queue_generation': queueGeneration,
        'candidate_count': recommendations.length,
        'candidate_sample': recommendations
            .take(12)
            .map(
              (song) => {
                'id': song.id,
                'title': song.title,
                'artist': song.artist,
                'album': song.album,
                'language': song.language,
                'genre': song.genre,
              },
            )
            .toList(),
        'pending_candidates_after_slice':
            _pendingRecommendationCandidates.length,
        'remaining_ahead': _remainingAhead,
      });

      if (recommendations.isEmpty) {
        _scheduleRecommendationRetry();
        _audioLog.warning(
          'Recommendation page returned no candidates; retry scheduled.',
        );
        return;
      }

      var added = 0;
      final neededAhead = (_recommendationTargetAhead - _remainingAhead)
          .clamp(1, _recommendationResolvePerRequest)
          .toInt();
      for (
        var offset = 0;
        offset < recommendations.length && added < neededAhead;
        offset += 4
      ) {
        final batch = recommendations.skip(offset).take(4).toList();

        final resolved = await Future.wait(
          batch.map((candidate) async {
            try {
              if (_playbackCache.readyPath(candidate.id) != null) {
                return Song(
                  id: candidate.id,
                  title: TrackNormalizer.unescapeHtml(candidate.title),
                  artist: TrackNormalizer.unescapeHtml(candidate.artist),
                  album: candidate.album != null
                      ? TrackNormalizer.unescapeHtml(candidate.album!)
                      : null,
                  imageUrl: candidate.imageUrl,
                  mediaUrl: '',
                  isrc: candidate.isrc,
                  language: candidate.language,
                  durationSeconds: candidate.durationSeconds,
                  tempo: candidate.tempo,
                  genre: candidate.genre,
                  lyricsId: candidate.lyricsId,
                );
              }
              final mediaUrl = await _resolvePlaybackUrl(
                candidate,
                quality: _audioSettings.quality,
              );
              if (mediaUrl == null) {
                _audioLog.warning(
                  'QUEUE candidate rejected: no playable URL · ${candidate.id} · ${candidate.title} · ${candidate.artist}',
                );
                return null;
              }

              return Song(
                id: candidate.id,
                title: TrackNormalizer.unescapeHtml(candidate.title),
                artist: TrackNormalizer.unescapeHtml(candidate.artist),
                album: candidate.album != null
                    ? TrackNormalizer.unescapeHtml(candidate.album!)
                    : null,
                imageUrl: candidate.imageUrl,
                mediaUrl: mediaUrl,
                isrc: candidate.isrc,
                language: candidate.language,
                durationSeconds: candidate.durationSeconds,
                tempo: candidate.tempo,
                genre: candidate.genre,
                lyricsId: candidate.lyricsId,
              );
            } catch (error) {
              _audioLog.warning('AUDIO recommendation resolve failed: $error');
              return null;
            }
          }),
        );
        if (queueGeneration != _queueGeneration ||
            !identical(_playlist, playlist)) {
          return;
        }

        final newlyAdded = <Song>[];
        for (final playable in resolved.whereType<Song>()) {
          if (!_realtime.isPlaybackOwner ||
              queueGeneration != _queueGeneration ||
              !identical(_playlist, playlist)) {
            return;
          }
          // The backend owns recommendation filtering. The queue can still
          // change while network requests are in flight, so avoid appending a
          // track that has already been inserted by another result batch.
          if (_wasRecommendationDismissed(playable) ||
              _queue.any(
                (existing) => TrackNormalizer.isDuplicate(existing, playable),
              )) {
            continue;
          }
          await playlist.add(_audioSourceFor(playable));
          if (queueGeneration != _queueGeneration ||
              !identical(_playlist, playlist)) {
            return;
          }
          _queue = [..._queue, playable];
          newlyAdded.add(playable);
          added++;
        }

        if (newlyAdded.isNotEmpty) {
          _audioLog.record('queue.refill.appended', {
            'attempt': attempts,
            'queue_generation': queueGeneration,
            'added_count': newlyAdded.length,
            'added_tracks': newlyAdded
                .map(
                  (song) => {
                    'id': song.id,
                    'title': song.title,
                    'artist': song.artist,
                    'album': song.album,
                    'language': song.language,
                    'genre': song.genre,
                  },
                )
                .toList(),
            'queue_length_after_append': _queue.length,
            'remaining_ahead_after_append': _remainingAhead,
          });
          // Persist exposure only after a candidate has actually entered the
          // queue. This survives app restarts without marking rejected streams.
          await LocalDataService().recordRecommendationExposure(newlyAdded);
          if (newlyAdded.any((song) => !song.id.startsWith('ytm:'))) {
            _recommendations.recordQueueGenerated(
              newlyAdded.where((song) => !song.id.startsWith('ytm:')).toList(),
            );
          }
        }
      }

      _publishQueue();
      if (added > 0) {
        // Publish immediately so web, mobile, and desktop followers all receive
        // the exact same ordered queue without waiting for a position tick.
        unawaited(_syncRealtime(force: true));
      }
      if (added == 0) {
        // Do not spin forever on an exhausted/broken provider response.
        _scheduleRecommendationRetry();
        return;
      }
      _recommendationFailures = 0;
      _nextRecommendationRetryAt = null;
    }
  }

  Future<void> _cacheComebackSongs(Iterable<Song> songs) async {
    final batch = songs
        .where((s) => s.id.trim().isNotEmpty && s.title.trim().isNotEmpty)
        .toList();
    if (batch.isEmpty) return;
    try {
      const key = 'loopin_comeback_song_pool';
      final storage = AppStorage();
      final merged = <Song>[];
      final seen = <String>{};
      for (final song in batch) {
        if (seen.add(song.id)) {
          merged.add(
            Song(
              id: song.id,
              title: song.title,
              artist: song.artist,
              imageUrl: song.imageUrl,
              mediaUrl: '',
              album: song.album,
              isrc: song.isrc,
              language: song.language,
              durationSeconds: song.durationSeconds,
              tempo: song.tempo,
              genre: song.genre,
              lyricsId: song.lyricsId,
            ),
          );
        }
      }
      final raw = await storage.read(key: key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            final existing = Song.fromJson(Map<String, dynamic>.from(item));
            if (existing.id.isNotEmpty && seen.add(existing.id)) {
              merged.add(existing);
              if (merged.length >= 20) break;
            }
          }
        }
      }
      await storage.write(
        key: key,
        value: jsonEncode(merged.take(20).map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> applyAudioSettings(AudioSettings settings) async {
    _audioSettings = settings;
    final id = _usingNativeEngine
        ? (_nativeSessionId > 0
              ? _nativeSessionId
              : _player?.androidAudioSessionId)
        : _player?.androidAudioSessionId;
    if (id != null) await _applyNativeEffects(id);
  }

  Future<void> _applyNativeEffects(int sessionId) async {
    final pan = spatial3dNotifier.value
        ? (spatial3dOffsetNotifier.value * math.sin(_spatial3dPhase))
            .clamp(-1.0, 1.0)
        : _audioSettings.balance;
    if (_usingNativeEngine) {
      await Future.wait([
        NativeAudioEngineService().setSpatialActive(spatial3dNotifier.value),
        NativeAudioEngineService().setBalance(pan),
        NativeAudioEngineService().setEq(
          equalizerEnabled: _audioSettings.equalizerEnabled,
          eqIntensity: spatial3dNotifier.value
              ? spatial3dEqIntensityNotifier.value
              : 0.0,
          bands: _audioSettings.equalizerBands,
        ),
        NativeAudioEngineService().setReverb(
          wetMix: spatial3dNotifier.value ? spatial3dReverbNotifier.value : 0.0,
          roomSize: (0.45 + spatial3dAmbienceNotifier.value * 0.45)
              .clamp(0.0, 0.95),
          damping: (0.42 - spatial3dAmbienceNotifier.value * 0.25)
              .clamp(0.02, 0.95),
          ambience:
              spatial3dNotifier.value ? spatial3dAmbienceNotifier.value : 0.0,
        ),
      ]);
      return;
    }
    await AudioEffectsService().apply(
      sessionId: sessionId,
      settings: _audioSettings.copyWith(balance: pan),
      eqIntensity: spatial3dEqIntensityNotifier.value,
      reverb: spatial3dReverbNotifier.value,
      ambience: spatial3dAmbienceNotifier.value,
    );
  }

  String? get _abActiveSongId {
    final idx = _currentIndex;
    if (idx == null || idx < 0 || idx >= _queue.length) return null;
    return _queue[idx].id;
  }

  void setLoopPointA([Duration? position]) {
    final songId = _abActiveSongId;
    if (songId == null) return;
    _abLoopSongId = songId;
    final a = position ?? currentPosition;
    final currentB = abLoopNotifier.value.$2;
    final nextB = (currentB != null && currentB > a) ? currentB : null;
    abLoopNotifier.value = (a, nextB);
  }

  void setLoopPointB([Duration? position]) {
    final songId = _abActiveSongId;
    if (songId == null) return;
    _abLoopSongId = songId;
    var b = position ?? currentPosition;
    var a = abLoopNotifier.value.$1 ?? Duration.zero;
    if (b <= a) {
      final swapped = a;
      a = b;
      b = swapped;
      if (b <= a) b = a + const Duration(seconds: 1);
    }
    abLoopNotifier.value = (a, b);
    if (currentPosition >= b) {
      unawaited(seek(a));
    }
  }

  void setAbLoopRange(Duration a, Duration b) {
    final songId = _abActiveSongId;
    if (songId == null || b <= a) return;
    _abLoopSongId = songId;
    abLoopNotifier.value = (a, b);
  }

  void clearAbLoop() {
    _abLoopSongId = null;
    _abLoopFadeInProgress = false;
    if (abLoopNotifier.value != (null, null)) {
      abLoopNotifier.value = (null, null);
    }
    unawaited(_setEngineVolume(1.0));
  }

  Future<void> _setEngineVolume(double volume) async {
    final v = volume.clamp(0.0, 1.0).toDouble();
    if (_usingNativeEngine) {
      await NativeAudioEngineService().setVolume(v);
      return;
    }
    try {
      await _player?.setVolume(v);
    } catch (_) {}
  }

  void _checkAbLoop(Duration pos) {
    final (a, b) = abLoopNotifier.value;
    if (a == null || b == null || b <= a) return;
    final activeId = _abActiveSongId;
    if (activeId != null && _abLoopSongId != null && activeId != _abLoopSongId) {
      clearAbLoop();
      return;
    }
    if (_abLoopFadeInProgress) return;
    final spanMs = (b - a).inMilliseconds;
    final leadMs = spanMs > 1200 ? 260 : 0;
    final triggerAt = b - Duration(milliseconds: leadMs);
    if (pos >= triggerAt) {
      unawaited(_fadeTransitionToLoopStart(a, activeId));
    }
  }

  Future<void> _fadeTransitionToLoopStart(
    Duration targetA,
    String? songId,
  ) async {
    if (_abLoopFadeInProgress) return;
    _abLoopFadeInProgress = true;
    try {
      const steps = 6;
      const stepDelay = Duration(milliseconds: 38);
      for (var i = steps - 1; i >= 0; i--) {
        if (_abActiveSongId != songId || abLoopNotifier.value.$1 == null) {
          return;
        }
        await _setEngineVolume(i / steps);
        await Future<void>.delayed(stepDelay);
      }
      if (_abActiveSongId != songId || abLoopNotifier.value.$1 == null) {
        return;
      }
      await seek(targetA);
      for (var i = 1; i <= steps; i++) {
        if (_abActiveSongId != songId || abLoopNotifier.value.$1 == null) {
          return;
        }
        await _setEngineVolume(i / steps);
        if (i < steps) await Future<void>.delayed(stepDelay);
      }
    } finally {
      await _setEngineVolume(1.0);
      _abLoopFadeInProgress = false;
    }
  }

  Future<bool> toggle3dAudio() => set3dAudioEnabled(!spatial3dNotifier.value);

  void set3dAudioSpeed(double speed) {
    spatial3dSpeedNotifier.value = speed.clamp(0.4, 2.5).toDouble();
  }

  void set3dPlaybackSpeed(double speed) {
    final value = speed.clamp(0.75, 1.25).toDouble();
    spatial3dPlaybackSpeedNotifier.value = value;
    if (_usingNativeEngine) {
      unawaited(NativeAudioEngineService().setSpeed(value));
    } else {
      final player = _player;
      if (player != null) unawaited(player.setSpeed(value));
    }
  }

  void _refresh3dDsp() {
    unawaited(_syncNativeEngineMode());
    if (_usingNativeEngine) {
      unawaited(_applyNativeEffects(_nativeSessionId));
      return;
    }
    final id = _player?.androidAudioSessionId;
    if (id != null && spatial3dNotifier.value) {
      unawaited(_applyNativeEffects(id));
    }
  }

  Future<void> _syncNativeEngineMode() async {
    if (!NativeAudioEngineService().isSupported || _nativeTransitioningMode) {
      return;
    }
    final wantNative = spatial3dNotifier.value;
    if (wantNative == _usingNativeEngine) return;
    // Turning Effects OFF stays on the native engine in zero-cost bypass mode
    // for the current track so toggling Effects never pauses or stutters audio.
    if (!wantNative && _usingNativeEngine) return;

    _nativeTransitioningMode = true;
    try {
      final player = await this.player;
      if (wantNative) {
        if (_queue.isEmpty) return;
        final idx = (_currentIndex ?? player.currentIndex ?? 0)
            .clamp(0, _queue.length - 1);
        final posMs = player.position.inMilliseconds;
        final wasPlaying = player.playing;

        // Resolve local cached paths or direct URLs; ensure the active track has
        // a valid playable URI before pausing just_audio.
        final urls = <String>[];
        for (var i = 0; i < _queue.length; i++) {
          final s = _queue[i];
          final cached = _playbackCache.readyPath(s.id);
          if (cached != null) {
            urls.add(Uri.file(cached).toString());
          } else if (s.mediaUrl.trim().isNotEmpty) {
            urls.add(s.mediaUrl.trim());
          } else if (i == idx) {
            final resolved = await _resolvePlaybackUrl(
              s,
              quality: _audioSettings.quality,
            );
            urls.add(resolved?.trim() ?? '');
          } else {
            urls.add('');
          }
        }
        if (urls[idx].isEmpty) return;

        await player.pause();
        await NativeAudioEngineService().setReverb(
          wetMix: spatial3dReverbNotifier.value,
          roomSize: (0.45 + spatial3dAmbienceNotifier.value * 0.45)
              .clamp(0.0, 0.95),
          damping: (0.42 - spatial3dAmbienceNotifier.value * 0.25)
              .clamp(0.02, 0.95),
          ambience: spatial3dAmbienceNotifier.value,
        );
        await NativeAudioEngineService().setQueue(
          urls: urls,
          startIndex: idx,
          startPositionMs: posMs,
          autoPlay: wasPlaying,
        );
        if (spatial3dPlaybackSpeedNotifier.value != 1.0) {
          await NativeAudioEngineService().setSpeed(
            spatial3dPlaybackSpeedNotifier.value,
          );
        }
        _usingNativeEngine = true;
        _nativePlaying = wasPlaying;
        _nativePosition = Duration(milliseconds: posMs);
        _nativeDuration = player.duration ?? Duration.zero;
        _playerStateStreamController.add(
          PlayerState(_nativePlaying, ProcessingState.ready),
        );
        _positionStreamController.add(_nativePosition);
        _startNativeStatePolling();
      } else {
        final state = await NativeAudioEngineService().getState();
        _stopNativeStatePolling();
        _usingNativeEngine = false;
        await NativeAudioEngineService().pause();
        final posMs = (state?['positionMs'] as num?)?.toInt() ??
            _nativePosition.inMilliseconds;
        final idx = (state?['currentIndex'] as num?)?.toInt() ??
            (_currentIndex ?? 0);
        final wasPlaying = state?['playing'] == true || _nativePlaying;
        if (idx >= 0 && idx < (player.sequence?.length ?? 0)) {
          await player.seek(Duration(milliseconds: posMs), index: idx);
        } else {
          await player.seek(Duration(milliseconds: posMs));
        }
        if (wasPlaying) {
          unawaited(player.play());
        }
      }
    } finally {
      _nativeTransitioningMode = false;
    }
  }

  void _startNativeStatePolling() {
    _nativeStateTimer?.cancel();
    _nativeStateTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) async {
        if (!_usingNativeEngine) return;
        final state = await NativeAudioEngineService().getState();
        if (state == null || !_usingNativeEngine) return;
        final playing = state['playing'] == true;
        final posMs = (state['positionMs'] as num?)?.toInt() ?? 0;
        final durMs = (state['durationMs'] as num?)?.toInt() ?? 0;
        final idx = (state['currentIndex'] as num?)?.toInt();
        final playbackState = (state['playbackState'] as num?)?.toInt() ?? 1;
        final sessionId = (state['audioSessionId'] as num?)?.toInt() ?? 0;

        _nativePlaying = playing;
        _nativePosition = Duration(milliseconds: posMs);
        _checkAbLoop(_nativePosition);
        if (durMs > 0) _nativeDuration = Duration(milliseconds: durMs);
        if (sessionId > 0 && sessionId != _nativeSessionId) {
          _nativeSessionId = sessionId;
          unawaited(_applyNativeEffects(sessionId));
        }
        if (idx != null && idx != _currentIndex && idx < _queue.length) {
          _currentIndex = idx;
          _currentIndexController.add(idx);
        }
        final proc = switch (playbackState) {
          2 => ProcessingState.buffering,
          3 => ProcessingState.ready,
          4 => ProcessingState.completed,
          _ => ProcessingState.idle,
        };
        _playerStateStreamController.add(PlayerState(playing, proc));
        _positionStreamController.add(_nativePosition);
        if (playbackState == 4) {
          unawaited(next());
        }
      },
    );
  }

  void _stopNativeStatePolling() {
    _nativeStateTimer?.cancel();
    _nativeStateTimer = null;
  }

  void set3dEqIntensity(double value) {
    spatial3dEqIntensityNotifier.value = value.clamp(0.0, 1.0).toDouble();
    _refresh3dDsp();
  }

  void set3dReverb(double value) {
    spatial3dReverbNotifier.value = value.clamp(0.0, 1.0).toDouble();
    _refresh3dDsp();
  }

  void set3dAmbience(double value) {
    spatial3dAmbienceNotifier.value = value.clamp(0.0, 1.0).toDouble();
    _refresh3dDsp();
  }

  void set3dAudioOffset(double offset) {
    spatial3dOffsetNotifier.value = offset.clamp(0.0, 1.0).toDouble();
    _refresh3dDsp();
  }

  Future<bool> set3dAudioEnabled(bool enabled) async {
    spatial3dNotifier.value = enabled;
    _spatial3dTimer?.cancel();
    _spatial3dTimer = null;

    if (!enabled) {
      _spatial3dPhase = 0.0;
      set3dPlaybackSpeed(1.0);
      if (_usingNativeEngine) {
        await _applyNativeEffects(_nativeSessionId);
        return false;
      }
      final id = _player?.androidAudioSessionId;
      if (id != null) {
        await AudioEffectsService().apply(
          sessionId: id,
          settings: _audioSettings,
          eqIntensity: 0.0,
          reverb: 0.0,
          ambience: 0.0,
        );
      }
      return false;
    }

    const tickMs = 80;
    const baseCycleSeconds = 8.0;
    _spatial3dTimer = Timer.periodic(const Duration(milliseconds: tickMs), (_) {
      final currentlyPlaying =
          _usingNativeEngine ? _nativePlaying : (_player?.playing == true);
      if (!currentlyPlaying) return;
      final cycleSeconds = baseCycleSeconds / spatial3dSpeedNotifier.value;
      final phaseStep = (2 * math.pi) / (cycleSeconds / (tickMs / 1000.0));
      _spatial3dPhase = (_spatial3dPhase + phaseStep) % (2 * math.pi);
      final pan = (spatial3dOffsetNotifier.value * math.sin(_spatial3dPhase))
          .clamp(-1.0, 1.0);
      if (_usingNativeEngine) {
        unawaited(
          AudioEffectsService().setBalance(
            sessionId: _nativeSessionId,
            balance: pan,
            usingNativeEngine: true,
          ),
        );
        return;
      }
      final id = _player?.androidAudioSessionId;
      if (id == null) return;
      unawaited(AudioEffectsService().setBalance(sessionId: id, balance: pan));
    });

    await _syncNativeEngineMode();
    final id = _usingNativeEngine
        ? (_nativeSessionId > 0 ? _nativeSessionId : null)
        : _player?.androidAudioSessionId;
    if (id != null) await _applyNativeEffects(id);
    return true;
  }

  Future<void> next() async {
    _playSelectionGeneration++;
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendCommand('next');
      return;
    }
    final player = await this.player;
    var index = _currentIndex ?? player.currentIndex;
    if (index != null && index >= 0 && index < _queue.length) {
      _recommendations.recordSkip(
        _queue[index],
        listened: player.position,
        sessionId: StatsService().activeSessionId,
      );
    }

    // Refill in the background; never hold the Next button hostage to a
    // recommendation/API request when there is already a queued track.
    if (_remainingAhead < 3) {
      unawaited(_ensureRecommendations());
    }

    index = _currentIndex ?? player.currentIndex;
    var targetIndex = index == null ? 0 : index + 1;
    if (targetIndex >= 0 &&
        targetIndex < _queue.length &&
        targetIndex < (player.sequence?.length ?? 0)) {
      await _transitionToIndex(player, targetIndex);
      await _syncRealtime(force: true);
      return;
    }

    // Recover an empty queue with a forced request that bypasses retry backoff.
    // Never fall back to index 0, which can replay the current/previous song.
    if (targetIndex >= _queue.length) {
      try {
        await _ensureRecommendations(
          force: true,
        ).timeout(const Duration(seconds: 12));
      } catch (error) {
        _audioLog.warning('Next-track recommendation recovery failed: $error');
      }
      index = _currentIndex ?? player.currentIndex;
      targetIndex = index == null ? -1 : index + 1;
    }
    if (targetIndex >= 0 &&
        targetIndex < _queue.length &&
        targetIndex < (player.sequence?.length ?? 0)) {
      await _transitionToIndex(player, targetIndex);
      await _syncRealtime(force: true);
    } else if (player.hasNext) {
      final nextIndex = player.nextIndex;
      if (nextIndex != null) {
        await _transitionToIndex(player, nextIndex);
        await _syncRealtime(force: true);
      } else {
        await player.seekToNext();
        unawaited(player.play());
      }
    }
  }

  Future<void> previous() async {
    _playSelectionGeneration++;
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendCommand('previous');
      return;
    }
    final player = await this.player;
    if (player.position > const Duration(seconds: 3)) {
      // Route this through the shared seek path so the explicit seek event is
      // broadcast to the web player and IDE extension as well.
      await seek(Duration.zero);
      return;
    }
    if (player.hasPrevious) {
      final previousIndex = player.previousIndex;
      if (previousIndex != null) {
        await _transitionToIndex(player, previousIndex);
      } else {
        await player.seekToPrevious();
        unawaited(player.play());
      }
      return;
    }

    final targetIndex = _currentIndex == null ? -1 : _currentIndex! - 1;
    if (targetIndex >= 0 && targetIndex < (player.sequence?.length ?? 0)) {
      await _transitionToIndex(player, targetIndex);
    }
  }

  Future<void> _transitionToIndex(AudioPlayer player, int targetIndex) async {
    if (targetIndex < 0 ||
        targetIndex >= (player.sequence?.length ?? 0)) {
      return;
    }

    final transitionGen = ++_transitionGeneration;
    _manualTransitionInProgress = true;
    _currentIndex = targetIndex;
    _currentIndexController.add(targetIndex);
    try {
      if (_usingNativeEngine) {
        await NativeAudioEngineService().seek(0, index: targetIndex);
        await NativeAudioEngineService().play();
        _nativePlaying = true;
        _nativePosition = Duration.zero;
        _playerStateStreamController.add(
          PlayerState(true, ProcessingState.ready),
        );
        _positionStreamController.add(Duration.zero);
        return;
      }
      // Never fade the output to silence while a next-track source is loading.
      await player.seek(Duration.zero, index: targetIndex);
      if (transitionGen != _transitionGeneration) return;
      unawaited(
        player.play().catchError((Object error, StackTrace stack) {
          _audioLog.error('AUDIO transition playback failed: $error');
        }),
      );
    } finally {
      if (transitionGen == _transitionGeneration) {
        _manualTransitionInProgress = false;
      }
    }
  }

  Future<void> pausePlayback() async {
    if (!_realtime.isPlaybackOwner) return;
    if (_usingNativeEngine) {
      if (_nativePlaying) {
        await NativeAudioEngineService().pause();
        _nativePlaying = false;
        _playerStateStreamController.add(
          PlayerState(false, ProcessingState.ready),
        );
      }
      return;
    }
    final p = await player;
    if (p.playing) await p.pause();
  }

  Future<void> resumePlayback() async {
    if (!_realtime.isPlaybackOwner) return;
    if (_usingNativeEngine) {
      if (!_nativePlaying) {
        await NativeAudioEngineService().play();
        _nativePlaying = true;
        _playerStateStreamController.add(
          PlayerState(true, ProcessingState.ready),
        );
      }
      return;
    }
    final p = await player;
    if (!p.playing) {
      unawaited(
        p.play().catchError((Object error, StackTrace stack) {
          _audioLog.error('AUDIO resume failed: $error');
        }),
      );
    }
  }

  Future<void> togglePlayback() async {
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendCommand('toggle');
      return;
    }
    if (_usingNativeEngine) {
      if (_nativePlaying) {
        await NativeAudioEngineService().pause();
        _nativePlaying = false;
      } else {
        await NativeAudioEngineService().play();
        _nativePlaying = true;
      }
      _playerStateStreamController.add(
        PlayerState(_nativePlaying, ProcessingState.ready),
      );
      return;
    }
    final p = await player;
    if (p.playing) {
      await p.pause();
    } else {
      unawaited(
        p.play().catchError((Object error, StackTrace stack) {
          _audioLog.error('AUDIO play failed: $error');
        }),
      );
    }
  }

  Future<void> toggleShuffle() async {
    final player = await this.player;
    await player.setShuffleModeEnabled(!player.shuffleModeEnabled);
  }

  Future<void> toggleRepeat() async {
    final player = await this.player;
    if (_poolPlaybackActive) {
      await player.setLoopMode(LoopMode.all);
      return;
    }
    await player.setLoopMode(
      player.loopMode == LoopMode.one ? LoopMode.off : LoopMode.one,
    );
  }

  /// Insert a track immediately after the active track without restarting playback.
  Future<void> playNext(Song song) async {
    if (Song.isBlockedAlbum(song.album)) {
      throw StateError('This album is unavailable on Loopin.');
    }
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendAppendTrack(_songQueuePayload(song));
      return;
    }
    final playlist = _playlist;
    if (playlist == null) {
      await playSong(song);
      return;
    }
    final activePlayer = await player;
    final current = _usingNativeEngine
        ? (_currentIndex ?? 0)
        : (activePlayer.currentIndex ?? _currentIndex ?? -1);
    final existingIndex = _queue.indexWhere(
      (item) => TrackNormalizer.isDuplicate(item, song),
    );
    if (existingIndex >= 0) {
      if (existingIndex == current || existingIndex == current + 1) return;
      if (existingIndex > current + 1) {
        await reorderQueue(existingIndex, current + 1);
      } else {
        final targetIndex = current.clamp(0, _queue.length - 1);
        final reordered = List<Song>.of(_queue);
        final moved = reordered.removeAt(existingIndex);
        reordered.insert(targetIndex, moved);
        _queue = reordered;
        _publishQueue();
        await playlist.move(existingIndex, targetIndex);
        _currentIndex = activePlayer.currentIndex ?? targetIndex;
        _currentIndexController.add(_currentIndex);
        unawaited(_syncRealtime(force: true));
      }
      return;
    }
    final insertAt = (current + 1).clamp(0, _queue.length);
    final playable = await _prepareQueueSong(song);
    await playlist.insert(insertAt, _audioSourceFor(playable));
    _queue = List<Song>.of(_queue)..insert(insertAt, playable);
    _currentIndex = _usingNativeEngine
        ? current
        : (activePlayer.currentIndex ?? current);
    _publishQueue();
    _currentIndexController.add(_currentIndex);
    unawaited(_syncRealtime(force: true));
  }

  /// Append a track to the active queue.
  Future<void> addToQueue(Song song) async {
    if (Song.isBlockedAlbum(song.album)) {
      throw StateError('This album is unavailable on Loopin.');
    }
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendAppendTrack(_songQueuePayload(song));
      return;
    }
    final playlist = _playlist;
    if (playlist == null) {
      await playSong(song);
      return;
    }
    if (_queue.any((item) => TrackNormalizer.isDuplicate(item, song))) return;
    final playable = await _prepareQueueSong(song);
    await playlist.add(_audioSourceFor(playable));
    _queue = [..._queue, playable];
    _publishQueue();
    unawaited(_syncRealtime(force: true));
  }

  Map<String, dynamic> _songQueuePayload(Song song) => {
    'id': song.id,
    'title': song.title,
    'artist': song.artist,
    'album': song.album,
    'image_url': song.imageUrl,
    'language': song.language,
    'genre': song.genre,
    'duration_seconds': song.durationSeconds,
  };

  Future<Song> _prepareQueueSong(Song song) async {
    if (song.mediaUrl.startsWith('http://') ||
        song.mediaUrl.startsWith('https://') ||
        song.mediaUrl.startsWith('content://') ||
        song.mediaUrl.startsWith('/')) {
      return song;
    }
    final mediaUrl = await _resolvePlaybackUrl(
      song,
      quality: _audioSettings.quality,
    );
    if (mediaUrl == null) {
      throw StateError('No playable stream found for "${song.title}".');
    }
    return Song(
      id: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      imageUrl: song.imageUrl,
      mediaUrl: mediaUrl,
      isrc: song.isrc,
      language: song.language,
      durationSeconds: song.durationSeconds,
      tempo: song.tempo,
      genre: song.genre,
      lyricsId: song.lyricsId,
    );
  }

  MediaItem _mediaItemFor(Song song) => MediaItem(
    id: song.id,
    album: song.album ?? 'Loopin',
    title: song.title,
    artist: song.artist,
    artUri: Uri.tryParse(song.imageUrl),
  );

  AudioSource _networkSourceFor(Song song) => AudioSource.uri(
    Uri.parse(song.mediaUrl),
    tag: _mediaItemFor(song),
  );

  AudioSource _audioSourceFor(Song song) {
    final cached = _playbackCache.readyPath(song.id);
    if (cached != null) {
      return AudioSource.file(cached, tag: _mediaItemFor(song));
    }
    if (song.mediaUrl.startsWith('/')) {
      return AudioSource.file(song.mediaUrl, tag: _mediaItemFor(song));
    }
    return _networkSourceFor(song);
  }

  void _publishQueue() {
    _queueController.add(List.unmodifiable(_queue));
    _scheduleUpcomingCache();
    _schedulePlaybackSnapshotPersistence();
  }

  void _schedulePlaybackSnapshotPersistence() {
    if (_restoringPlaybackSnapshot) return;
    _playbackSnapshotTimer?.cancel();
    _playbackSnapshotTimer = Timer(const Duration(milliseconds: 350), () {
      _playbackSnapshotTimer = null;
      unawaited(_persistPlaybackSnapshot());
    });
  }

  Future<void> _persistPlaybackSnapshot() {
    if (_restoringPlaybackSnapshot || _queue.isEmpty) {
      return Future<void>.value();
    }
    final index = _currentIndex ?? _player?.currentIndex;
    if (index == null || index < 0 || index >= _queue.length) {
      return Future<void>.value();
    }
    final snapshot = PlaybackQueueSnapshot(
      queue: _queue,
      pendingCandidates: _pendingRecommendationCandidates,
      currentIndex: index,
      position: _player?.position ?? Duration.zero,
      poolMode: _poolPlaybackActive,
    );
    final write = _playbackSnapshotWriteJob.then(
      (_) => AppStorage().write(
        key: _playbackSnapshotKey,
        value: snapshot.encode(),
      ),
    );
    _playbackSnapshotWriteJob = write.catchError((Object error) {
      _audioLog.warning('AUDIO playback snapshot save failed: $error');
    });
    return write;
  }

  Future<void> _restorePlaybackSnapshot() async {
    if (_queue.isNotEmpty) return;
    try {
      final raw = await AppStorage().read(key: _playbackSnapshotKey);
      if (raw == null || raw.isEmpty) return;
      String? proxyToken;
      if (kIsWeb) {
        proxyToken = await AuthService().accessToken().catchError(
          (Object _) => null,
        );
      }
      final snapshot = PlaybackQueueSnapshot.decode(
        raw,
        proxyToken: proxyToken,
      );
      if (snapshot == null || _queue.isNotEmpty) return;

      await _playbackCache.ensureReady();
      final queue = snapshot.queue.skip(snapshot.currentIndex).toList();
      if (queue.isEmpty) return;
      var currentSong = queue.first;
      if (_playbackCache.readyPath(currentSong.id) == null) {
        try {
          final freshUrl = await _resolvePlaybackUrl(
            currentSong,
            quality: _audioSettings.quality,
          );
          if (freshUrl != null && freshUrl.isNotEmpty) {
            currentSong = _songWithMediaUrl(currentSong, freshUrl);
          }
        } catch (error) {
          _audioLog.warning('AUDIO restore stream refresh failed: $error');
        }
      }
      if (_queue.isNotEmpty) return;
      if (currentSong.mediaUrl.isEmpty &&
          _playbackCache.readyPath(currentSong.id) == null) {
        _audioLog.warning(
          'AUDIO could not restore ${currentSong.id}: no stream or cached file',
        );
        return;
      }
      queue[0] = currentSong;
      var position = snapshot.position;
      final durationSeconds = currentSong.durationSeconds;
      if (durationSeconds != null &&
          position > Duration(seconds: durationSeconds)) {
        position = Duration(seconds: durationSeconds);
      }

      _restoringPlaybackSnapshot = true;
      try {
        await setQueue(
          queue,
          initialIndex: 0,
          initialPosition: position,
          generateRecommendations: false,
          recordSelection: false,
          poolMode: snapshot.poolMode,
        );
        _pendingRecommendationCandidates = snapshot.pendingCandidates;
      } finally {
        _restoringPlaybackSnapshot = false;
      }
      _lastPlaybackSnapshotAt = DateTime.now();
      unawaited(_persistPlaybackSnapshot());
      _scheduleUpcomingCache();
      if (!snapshot.poolMode &&
          _remainingAhead < _recommendationRefillThreshold) {
        unawaited(_ensureRecommendations(force: true));
      }
      _audioLog.info(
        'AUDIO restored ${queue.length} queued tracks at ${position.inSeconds}s',
      );
    } catch (error) {
      _restoringPlaybackSnapshot = false;
      _audioLog.warning('AUDIO playback snapshot restore failed: $error');
    }
  }

  Song _songWithMediaUrl(Song song, String mediaUrl) => Song(
    id: song.id,
    title: song.title,
    artist: song.artist,
    album: song.album,
    imageUrl: song.imageUrl,
    mediaUrl: mediaUrl,
    isrc: song.isrc,
    language: song.language,
    durationSeconds: song.durationSeconds,
    tempo: song.tempo,
    genre: song.genre,
    lyricsId: song.lyricsId,
  );

  /// Keep the next three tracks on disk so playback can continue on a weak
  /// connection. Queue bursts are collapsed so a refill does not restart the
  /// download that is already in progress.
  void _scheduleUpcomingCache() {
    if (kIsWeb) return;
    _cacheDebounce?.cancel();
    _cacheDebounce = Timer(
      const Duration(milliseconds: 400),
      _startUpcomingCache,
    );
  }

  void _startUpcomingCache() {
    _cacheDebounce = null;
    if (_replacingQueue) {
      _scheduleUpcomingCache();
      return;
    }
    final upcoming = upcomingSongsToCache(_queue, _currentIndex);
    final key =
        '${_currentIndex ?? -1}:${upcoming.map((song) => song.id).join('|')}';
    if (key == _cacheWindowKey) return;
    _cacheWindowKey = key;
    _cacheRetryTimer?.cancel();
    _cacheRetryTimer = null;
    if (upcoming.isNotEmpty) {
      _audioLog.info(
        'AUDIO caching the next ${upcoming.length} tracks for offline playback',
      );
    }
    unawaited(_runUpcomingCache(key, upcoming));
  }

  Future<void> _runUpcomingCache(String key, List<Song> upcoming) async {
    try {
      final result = await _playbackCache.prefetch(
        songs: upcoming,
        pinnedIds: _pinnedPlaybackCacheIds(upcoming),
        refreshUrl: (song) =>
            _resolvePlaybackUrl(song, quality: _audioSettings.quality),
        onReady: (song, path) {
          unawaited(_promoteCachedTrack(song.id));
        },
      );
      if (_cacheWindowKey != key) return;
      if (result == PlaybackCacheRun.incomplete) {
        _cacheWindowKey = null;
        _cacheRetryTimer?.cancel();
        _cacheRetryTimer = Timer(
          const Duration(seconds: 15),
          _scheduleUpcomingCache,
        );
      }
    } catch (error) {
      _audioLog.warning('AUDIO playback cache failed: $error');
      if (_cacheWindowKey == key) {
        _cacheWindowKey = null;
        _cacheRetryTimer?.cancel();
        _cacheRetryTimer = Timer(
          const Duration(seconds: 15),
          _scheduleUpcomingCache,
        );
      }
    }
  }

  Set<String> _pinnedPlaybackCacheIds(List<Song> upcoming) {
    final pinned = upcoming.map((song) => song.id).toSet();
    final index = _currentIndex;
    if (index != null && index >= 0 && index < _queue.length) {
      pinned.add(_queue[index].id);
      if (index > 0) pinned.add(_queue[index - 1].id);
    }
    final playlist = _playlist;
    if (playlist != null) {
      final limit = playlist.children.length < _queue.length
          ? playlist.children.length
          : _queue.length;
      for (var i = 0; i < limit; i++) {
        final child = playlist.children[i];
        if (child is UriAudioSource && child.uri.isScheme('file')) {
          pinned.add(_queue[i].id);
        }
      }
    }
    pinned.addAll(_pendingRecommendationCandidates.map((song) => song.id));
    return pinned;
  }

  Future<void> _promoteCachedTrack(String songId) async {
    final previousMutation = _queueMutationJob;
    final mutationDone = Completer<void>();
    _queueMutationJob = mutationDone.future;
    try {
      await previousMutation;
      final playlist = _playlist;
      final activePlayer = _player;
      if (playlist == null || activePlayer == null || _replacingQueue) return;
      final current = activePlayer.currentIndex ?? _currentIndex ?? -1;
      if (_playbackCache.readyPath(songId) == null) return;
      for (
        var index = current + 1;
        index < _queue.length && index < playlist.children.length;
        index++
      ) {
        if (_queue[index].id != songId) continue;
        if (!shouldPromoteCachedTrack(
          trackIndex: index,
          currentIndex: current,
          duration: activePlayer.duration,
          position: activePlayer.position,
        )) {
          continue;
        }
        final child = playlist.children[index];
        if (child is UriAudioSource && child.uri.isScheme('file')) continue;
        final song = _queue[index];
        await playlist.removeAt(index);
        try {
          await playlist.insert(index, _audioSourceFor(song));
        } catch (error) {
          await playlist.insert(index, _networkSourceFor(song));
          rethrow;
        }
        _audioLog.info('AUDIO upcoming track ready offline: ${song.title}');
      }
    } catch (error) {
      _audioLog.warning('AUDIO cache swap failed for $songId: $error');
    } finally {
      mutationDone.complete();
    }
  }

  Future<void> removeFromQueue(int index, {String? expectedSongId}) async {
    if (!_realtime.isPlaybackOwner) return;

    // Serialize source mutations with queue replacement so simultaneous swipes
    // cannot remove the wrong source or race a newly selected playlist.
    final previousMutation = _queueMutationJob;
    final mutationDone = Completer<void>();
    _queueMutationJob = mutationDone.future;
    try {
      await previousMutation;
      final player = await this.player;
      final playlist = _playlist;

      // Dismiss animations can finish out of order. Resolve by stable song ID
      // instead of trusting a list index captured before another item vanished.
      if (expectedSongId != null) {
        index = _queue.indexWhere((song) => song.id == expectedSongId);
      }
      final currentIndex = player.currentIndex ?? _currentIndex ?? -1;
      // Never remove the currently active track, and retain at least one source.
      if (playlist == null ||
          index == currentIndex ||
          index < 0 ||
          index >= _queue.length ||
          _queue.length <= 1) {
        return;
      }

      final removed = _queue[index];
      _dismissedRecommendationIds.add(removed.id);
      _dismissedRecommendationKeys.add(_recommendationDismissalKey(removed));
      _pendingRecommendationCandidates = _pendingRecommendationCandidates
          .where((song) => song.id != removed.id)
          .toList();

      // Invalidate any recommendation request already in flight. Its response
      // will be discarded and the refill below will use the updated queue.
      _queueGeneration++;
      try {
        await playlist.removeAt(index);
      } catch (error) {
        _dismissedRecommendationIds.remove(removed.id);
        _dismissedRecommendationKeys.remove(_recommendationDismissalKey(removed));
        _audioLog.warning('Could not remove dismissed queue item: $error');
        return;
      }

      _queue = List.of(_queue)..removeAt(index);
      _publishQueue();
      _currentIndex = player.currentIndex;
      _currentIndexController.add(_currentIndex);
      unawaited(_syncRealtime(force: true));
      await _syncOriginIsland(force: true);
    } finally {
      mutationDone.complete();
    }

    unawaited(_ensureRecommendations(force: true));
  }

  /// Reorders only upcoming tracks. The currently playing source is anchored
  /// so a drag operation cannot interrupt playback or change the active song.
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final playlist = _playlist;
    final currentIndex = _player?.currentIndex ?? _currentIndex;
    if (playlist == null ||
        currentIndex == null ||
        oldIndex <= currentIndex ||
        oldIndex >= _queue.length) {
      return;
    }

    // ReorderableListView.onReorderItem (Flutter 3.44+) already adjusts
    // newIndex for the removed item. Do not decrement it a second time.
    final targetIndex = newIndex
        .clamp(currentIndex + 1, _queue.length - 1)
        .toInt();
    if (targetIndex == oldIndex) return;

    final previousQueue = _queue;
    final reordered = List<Song>.of(_queue);
    final movedSong = reordered.removeAt(oldIndex);
    reordered.insert(targetIndex, movedSong);

    // Update local queue synchronously so ReorderableListView does not blink
    // the item back to its original position while playlist.move awaits.
    _queue = reordered;
    _publishQueue();

    try {
      final player = await this.player;
      await playlist.move(oldIndex, targetIndex);
      _currentIndex = player.currentIndex ?? currentIndex;
      _currentIndexController.add(_currentIndex);
      unawaited(_syncRealtime(force: true));
    } catch (_) {
      _queue = previousQueue;
      _publishQueue();
      rethrow;
    }
  }

  Future<void> _syncRealtime({bool force = false}) async {
    if (_applyingRemoteState || _applyingRemoteCommand) return;
    if (_realtimeSyncJob != null) {
      _realtimeSyncPending = true;
      _realtimeSyncForcePending = _realtimeSyncForcePending || force;
      return;
    }
    _realtimeSyncJob = _sendRealtimeSnapshot(force: force);
    try {
      await _realtimeSyncJob;
    } finally {
      _realtimeSyncJob = null;
      if (_realtimeSyncPending) {
        final pendingForce = _realtimeSyncForcePending;
        _realtimeSyncPending = false;
        _realtimeSyncForcePending = false;
        unawaited(_syncRealtime(force: pendingForce));
      }
    }
  }

  Future<void> _sendRealtimeSnapshot({bool force = false}) async {
    if (_realtime.standaloneMode ||
        _applyingRemoteState ||
        _applyingRemoteCommand ||
        !_realtime.isPlaybackOwner) {
      return;
    }
    if (!force &&
        _lastRemoteSync != null &&
        DateTime.now().difference(_lastRemoteSync!) <
            const Duration(milliseconds: 350)) {
      return;
    }
    final index = _currentIndex;
    final player = _player;
    final song = index != null && index >= 0 && index < _queue.length
        ? _queue[index]
        : null;
    if (player == null) return;
    await _realtime.sync(
      currentSong: song,
      position: player.position,
      duration: player.duration,
      playing: player.playing,
      queue: _queue,
      lyrics: _currentLyricsData?.isSynced == true
          ? _currentLyricsData!.lines
                .where((line) => line.time != null)
                .map((line) {
                  final ms = line.time!.inMilliseconds;
                  final minutes = ms ~/ 60000;
                  final seconds = (ms ~/ 1000) % 60;
                  final millis = ms % 1000;
                  return '[${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${millis.toString().padLeft(3, '0')}]${line.text}';
                })
                .join('\n')
          : _currentLyricsData?.text,
    );
  }

  Song? _songFromRealtime(dynamic value) {
    if (value is! Map) return null;
    final data = Map<String, dynamic>.from(value);
    final id = data['id']?.toString();
    final title = data['title']?.toString();
    final artist = data['artist']?.toString();
    final mediaUrl = data['media_url']?.toString();
    if (id == null ||
        id.isEmpty ||
        title == null ||
        artist == null ||
        mediaUrl == null ||
        mediaUrl.isEmpty) {
      return null;
    }
    return Song(
      id: id,
      title: title,
      artist: artist,
      album: data['album']?.toString(),
      imageUrl: data['image_url']?.toString() ?? '',
      mediaUrl: mediaUrl,
      isrc: data['isrc']?.toString(),
      language: data['language']?.toString(),
      durationSeconds: int.tryParse('${data['duration_seconds'] ?? ''}'),
      tempo: double.tryParse('${data['tempo'] ?? ''}'),
      genre: data['genre']?.toString(),
      lyricsId: data['lyrics_id']?.toString(),
    );
  }

  Future<void> _handleRealtimeState(Map<String, dynamic> state) async {
    if (_applyingRemoteCommand) return;
    if (_applyingRemoteState) {
      final incomingRevision = int.tryParse('${state['revision'] ?? 0}') ?? 0;
      final pendingRevision =
          int.tryParse('${_pendingRealtimeState?['revision'] ?? 0}') ?? 0;
      if (_pendingRealtimeState == null ||
          incomingRevision >= pendingRevision) {
        _pendingRealtimeState = Map<String, dynamic>.from(state);
      }
      return;
    }
    final revision = int.tryParse('${state['revision'] ?? 0}') ?? 0;
    if (revision > 0 && revision <= _lastRealtimeRevision) return;
    if (revision > 0) _lastRealtimeRevision = revision;
    // The owner is authoritative. Reconnect snapshots must never seek or
    // replace the source that this device is currently playing.
    if (_realtime.isPlaybackOwner) return;
    final remoteTrack = _songFromRealtime(state['track']);
    final remotePlaying = state['playing'] == true;
    final remotePosition = Duration(
      milliseconds: int.tryParse('${state['position_ms'] ?? 0}') ?? 0,
    );
    final localIndex = _currentIndex;
    final localSong =
        localIndex != null && localIndex >= 0 && localIndex < _queue.length
        ? _queue[localIndex]
        : null;
    final trackChanged =
        remoteTrack != null &&
        (localSong == null || localSong.id != remoteTrack.id);
    if (!trackChanged && localSong == null && remoteTrack == null) return;

    _lastRemoteSync = DateTime.now();
    _applyingRemoteState = true;
    try {
      final player = await this.player;

      if (!_realtime.isPlaybackOwner) {
        final rawQueue = state['queue'];
        final remoteQueue = rawQueue is List
            ? rawQueue.map(_songFromRealtime).whereType<Song>().toList()
            : <Song>[];
        final remoteIds = remoteQueue.map((song) => song.id).toList();
        final localIds = _queue.map((song) => song.id).toList();
        final queueChanged =
            remoteQueue.isNotEmpty &&
            (remoteIds.length != localIds.length ||
                List.generate(
                  remoteIds.length,
                  (i) => i >= localIds.length || remoteIds[i] != localIds[i],
                ).any((v) => v));

        if (queueChanged) {
          final isAppend =
              remoteQueue.length >= _queue.length &&
              List.generate(
                _queue.length,
                (i) => _queue[i].id == remoteQueue[i].id,
              ).every((same) => same);
          if (isAppend && _playlist != null && _queue.isNotEmpty) {
            final activePlaylist = _playlist!;
            final queueGeneration = _queueGeneration;
            final additions = await _resolveRemoteQueue(
              remoteQueue.skip(_queue.length).toList(),
            );
            if (_realtime.isPlaybackOwner ||
                queueGeneration != _queueGeneration ||
                !identical(_playlist, activePlaylist)) {
              return;
            }
            for (final song in additions) {
              if (_realtime.isPlaybackOwner ||
                  queueGeneration != _queueGeneration ||
                  !identical(_playlist, activePlaylist)) {
                return;
              }
              if (song.mediaUrl.isEmpty &&
                  _playbackCache.readyPath(song.id) == null) {
                continue;
              }
              await activePlaylist.add(_audioSourceFor(song));
              if (_realtime.isPlaybackOwner ||
                  queueGeneration != _queueGeneration ||
                  !identical(_playlist, activePlaylist)) {
                return;
              }
              _queue = [..._queue, song];
            }
            _publishQueue();
            // The current source remains loaded and playback continues.
            if (trackChanged) {
              final target = _queue.indexWhere(
                (song) => song.id == remoteTrack.id,
              );
              if (target >= 0) await player.seek(remotePosition, index: target);
            }
          } else if (trackChanged) {
            // A different ordered queue is not a reason to reload the active
            // source. Rebuild only when the owner has actually changed tracks.
            final playableQueue = await _resolveRemoteQueue(remoteQueue);
            final targetIndex = playableQueue.indexWhere(
              (song) => song.id == remoteTrack.id,
            );
            if (targetIndex >= 0) {
              final wasPlaying = player.playing;
              await setQueue(playableQueue, initialIndex: targetIndex);
              await player.seek(remotePosition);
              if (wasPlaying || remotePlaying) {
                unawaited(
                  player.play().catchError((Object error, StackTrace stack) {
                    _audioLog.error('AUDIO remote track resume failed: $error');
                  }),
                );
              }
            }
          } else {
            // Queue reorder/removal while the current track is unchanged is
            // deferred. Replacing the ConcatenatingAudioSource here interrupts
            // playback; the next authoritative track change reconciles it.
            _audioLog.info(
              'Realtime queue changed while the current track stayed the same; deferring source reconciliation.',
            );
          }
        } else if (trackChanged) {
          final targetIndex = _queue.indexWhere(
            (song) => song.id == remoteTrack.id,
          );
          if (targetIndex >= 0 &&
              targetIndex < (player.sequence?.length ?? 0)) {
            await player.seek(remotePosition, index: targetIndex);
          } else {
            await setQueue([remoteTrack]);
            await player.seek(remotePosition);
          }
        } else if (!player.playing &&
            (player.position - remotePosition).abs() >
                const Duration(seconds: 4)) {
          // Position snapshots are delayed by transport latency. Never
          // repeatedly seek a playing follower to stale positions.
          await player.seek(remotePosition);
        }

        if (remotePlaying != player.playing) {
          if (remotePlaying) {
            unawaited(
              player.play().catchError((Object error, StackTrace stack) {
                _audioLog.error('AUDIO play failed: $error');
              }),
            );
          } else {
            await player.pause();
          }
        }
        return;
      }

      if (trackChanged) {
        final targetIndex = _queue.indexWhere(
          (song) => song.id == remoteTrack.id,
        );
        if (targetIndex >= 0 && targetIndex < (player.sequence?.length ?? 0)) {
          await player.seek(remotePosition, index: targetIndex);
        } else {
          await setQueue([remoteTrack]);
          await player.seek(remotePosition);
        }
        if (remotePlaying) {
          unawaited(
            player.play().catchError((Object error, StackTrace stack) {
              _audioLog.error('AUDIO play failed: $error');
            }),
          );
        } else {
          await player.pause();
        }
        return;
      }

      // Owner state is authoritative; never apply a stale incoming snapshot.
    } finally {
      _applyingRemoteState = false;
      _drainPendingRealtimeUpdates();
    }
  }

  Future<void> _waitForPlaybackStart(AudioPlayer player) async {
    if (player.playing) return;
    await player.playingStream
        .firstWhere((playing) => playing)
        .timeout(
          const Duration(seconds: 10),
          onTimeout: () => throw TimeoutException(
            'Playback did not start within 10 seconds.',
          ),
        );
  }

  void _handleRealtimeCommandResult(Map<String, dynamic> result) {
    if (result['success'] == true) return;
    _audioLog.warning(
      "Realtime command failed (request ${result['request_id'] ?? 'unknown'}): ${result['error'] ?? 'Unknown error'}",
    );
  }

  Future<void> _handleRealtimePlaybackEvent(Map<String, dynamic> event) async {
    if (_realtime.isPlaybackOwner || _applyingRemoteCommand) return;
    if (_applyingRemoteState) {
      final queued = Map<String, dynamic>.from(event);
      if (queued['event'] == 'seek') {
        _pendingRealtimePlaybackEvents.removeWhere(
          (item) =>
              item['event'] == 'seek' && item['track_id'] == queued['track_id'],
        );
      }
      _pendingRealtimePlaybackEvents.add(queued);
      return;
    }
    final eventType = event['event']?.toString();
    final eventTrackId = event['track_id']?.toString();
    final index = _currentIndex;
    final localTrackId = index != null && index >= 0 && index < _queue.length
        ? _queue[index].id
        : null;
    // A track transition snapshot may still be in transit. Do not consume the
    // event revision until its matching track has been applied locally.
    if (eventTrackId != null && eventTrackId != localTrackId) {
      if (event['_defer_once'] != true) {
        final deferred = Map<String, dynamic>.from(event)
          ..['_defer_once'] = true;
        _pendingRealtimePlaybackEvents.add(deferred);
      }
      return;
    }
    final revision = int.tryParse('${event['revision'] ?? 0}') ?? 0;
    if (revision > 0 && revision <= _lastRealtimeRevision) return;
    if (revision > 0) _lastRealtimeRevision = revision;

    final activePlayer = await player;
    _applyingRemoteState = true;
    try {
      switch (eventType) {
        case 'play':
          if (!activePlayer.playing) {
            unawaited(
              activePlayer.play().catchError((Object error, StackTrace stack) {
                _audioLog.error('AUDIO synchronized play failed: $error');
              }),
            );
          }
          break;
        case 'pause':
          if (activePlayer.playing) await activePlayer.pause();
          break;
        case 'seek':
          final requested = int.tryParse('${event['position_ms'] ?? 0}') ?? 0;
          final duration = activePlayer.duration?.inMilliseconds;
          final target = requested.clamp(0, duration ?? requested).toInt();
          await activePlayer.seek(Duration(milliseconds: target));
          break;
      }
    } finally {
      _applyingRemoteState = false;
      _drainPendingRealtimeUpdates();
    }
  }

  void _drainPendingRealtimeUpdates() {
    if (_applyingRemoteState ||
        _applyingRemoteCommand ||
        _realtime.isPlaybackOwner) {
      return;
    }
    final pendingState = _pendingRealtimeState;
    if (pendingState != null) {
      _pendingRealtimeState = null;
      unawaited(_handleRealtimeState(pendingState));
      return;
    }
    if (_pendingRealtimePlaybackEvents.isNotEmpty) {
      final nextEvent = _pendingRealtimePlaybackEvents.removeAt(0);
      unawaited(_handleRealtimePlaybackEvent(nextEvent));
    }
  }

  Future<void> _handleRealtimeLyrics(String? trackId, String? lyrics) async {
    if (lyrics == null || lyrics.isEmpty) return;
    if (trackId != null &&
        _currentIndex != null &&
        _currentIndex! >= 0 &&
        _currentIndex! < _queue.length &&
        _queue[_currentIndex!].id != trackId) {
      return;
    }
    _lastRemoteSync = DateTime.now();
  }

  Future<void> _handleRealtimeQueue(
    List<Map<String, dynamic>> remoteQueue,
  ) async {
    if (remoteQueue.isEmpty || _applyingRemoteState) return;
    final songs = remoteQueue.map(_songFromRealtime).toList();
    if (songs.any((song) => song == null)) return;
    final remoteSongs = songs.whereType<Song>().toList();
    if (remoteSongs.any((song) => Song.isBlockedAlbum(song.album))) return;
    // A queue notification must never replace the owner's audio source.
    if (_realtime.isPlaybackOwner) return;
    final localIds = _queue.map((song) => song.id).toList();
    final remoteIdsBeforeResolve = remoteSongs.map((song) => song.id).toList();
    if (remoteIdsBeforeResolve.length >= localIds.length &&
        List.generate(
          localIds.length,
          (i) => localIds[i] == remoteIdsBeforeResolve[i],
        ).every((v) => v)) {
      // The owner appended tracks. Extend the playlist without calling
      // setAudioSource, which would interrupt the currently playing song.
      final additions = remoteSongs.skip(localIds.length).toList();
      if (additions.isEmpty) {
        return;
      }
      final playlist = _playlist;
      if (playlist == null) {
        return;
      }
      final queueGeneration = _queueGeneration;
      final resolvedAdditions = await _resolveRemoteQueue(additions);
      if (_realtime.isPlaybackOwner ||
          queueGeneration != _queueGeneration ||
          !identical(_playlist, playlist)) {
        return;
      }
      for (final song in resolvedAdditions) {
        if (_realtime.isPlaybackOwner ||
            queueGeneration != _queueGeneration ||
            !identical(_playlist, playlist)) {
          return;
        }
        if (song.mediaUrl.isEmpty && _playbackCache.readyPath(song.id) == null) {
          continue;
        }
        await playlist.add(_audioSourceFor(song));
        if (_realtime.isPlaybackOwner ||
            queueGeneration != _queueGeneration ||
            !identical(_playlist, playlist)) {
          return;
        }
        _queue = [..._queue, song];
      }
      _publishQueue();
      return;
    }
    // Full queue replacement can interrupt a playing source. This handler
    // therefore applies append-only updates; a new current track is reconciled
    // by the authoritative player_state handler.
    return;
  }

  Future<void> _handleRealtimeCommand(
    String command,
    Map<String, dynamic> payload,
  ) async {
    if (!_realtime.isPlaybackOwner) {
      throw StateError('This device is no longer the active playback owner.');
    }
    final previousCommand = _remoteCommandJob;
    final commandDone = Completer<void>();
    _remoteCommandJob = commandDone.future;
    try {
      await previousCommand;
      if (!_realtime.isPlaybackOwner) {
        throw StateError(
          'Playback ownership changed before the command could run.',
        );
      }
      await _applyRealtimeCommand(command, payload);
    } finally {
      commandDone.complete();
    }
  }

  Future<void> _applyRealtimeCommand(
    String command,
    Map<String, dynamic> payload,
  ) async {
    if (!_realtime.isPlaybackOwner) {
      throw StateError('This device is no longer the active playback owner.');
    }
    _applyingRemoteCommand = true;
    try {
      final player = await this.player;
      switch (command) {
        case 'play':
          if (!player.playing) {
            // just_audio's play() future completes when playback ends. Dispatch
            // it without waiting for a playing-state timeout so the realtime
            // command queue can acknowledge and process the next control tap.
            unawaited(
              player.play().catchError((Object error, StackTrace stack) {
                _audioLog.error('AUDIO play failed: $error');
              }),
            );
          }
          break;
        case 'pause':
          await player.pause();
          break;
        case 'toggle':
          if (player.playing) {
            await player.pause();
          } else {
            unawaited(
              player.play().catchError((Object error, StackTrace stack) {
                _audioLog.error('AUDIO toggle play failed: $error');
              }),
            );
          }
          break;
        case 'next':
          {
            final previousIndex = player.currentIndex;
            await next();
            if (player.currentIndex != previousIndex && !player.playing) {
              await _waitForPlaybackStart(player);
            }
            break;
          }
        case 'previous':
          {
            final previousIndex = player.currentIndex;
            await previous();
            if (player.currentIndex != previousIndex && !player.playing) {
              await _waitForPlaybackStart(player);
            }
            break;
          }
        case 'seek':
          final duration = player.duration;
          final requested = int.tryParse('${payload['position_ms'] ?? 0}') ?? 0;
          final target = requested
              .clamp(0, duration?.inMilliseconds ?? requested)
              .toInt();
          await player.seek(Duration(milliseconds: target));
          break;
        case 'append_track':
          final raw = payload['track'];
          if (raw is! Map) {
            throw StateError(
              'The requested track payload is missing or invalid.',
            );
          }
          final data = Map<String, dynamic>.from(raw);
          final trackId = data['id']?.toString() ?? '';
          final trackTitle = data['title']?.toString() ?? '';
          if (trackId.isEmpty || trackTitle.isEmpty) {
            throw StateError('The requested track is missing its ID or title.');
          }
          final track = Song(
            id: trackId,
            title: trackTitle,
            artist: data['artist']?.toString() ?? 'Unknown Artist',
            album: data['album']?.toString(),
            imageUrl: data['image_url']?.toString() ?? '',
            mediaUrl: '',
            isrc: data['isrc']?.toString(),
            language: data['language']?.toString(),
            genre: data['genre']?.toString(),
            durationSeconds: int.tryParse('${data['duration_seconds'] ?? ''}'),
            tempo: double.tryParse('${data['tempo'] ?? ''}'),
            lyricsId: data['lyrics_id']?.toString(),
          );
          if (Song.isBlockedAlbum(track.album)) {
            throw StateError('This album is unavailable on Loopin.');
          }
          final streamUrl = await _resolvePlaybackUrl(
            track,
            quality: _audioSettings.quality,
          );
          if (streamUrl == null || streamUrl.isEmpty) {
            throw StateError('Could not resolve the requested track.');
          }
          await appendSongToQueue(
            Song(
              id: track.id,
              title: track.title,
              artist: track.artist,
              album: track.album,
              imageUrl: track.imageUrl,
              mediaUrl: streamUrl,
              isrc: track.isrc,
              language: track.language,
              durationSeconds: track.durationSeconds,
              tempo: track.tempo,
              genre: track.genre,
              lyricsId: track.lyricsId,
            ),
          );
          break;
        case 'play_track':
          final raw = payload['track'];
          if (raw is! Map) {
            throw StateError(
              'The requested track payload is missing or invalid.',
            );
          }
          final track = Map<String, dynamic>.from(raw);
          final id = track['id']?.toString() ?? '';
          final title = track['title']?.toString() ?? '';
          if (id.isEmpty || title.isEmpty) {
            throw StateError('The requested track is missing its ID or title.');
          }
          if (Song.isBlockedAlbum(track['album']?.toString())) {
            throw StateError('This album is unavailable on Loopin.');
          }
          final existingIndex = _queue.indexWhere((song) => song.id == id);
          if (existingIndex >= 0) {
            await playAtIndex(existingIndex);
            await _waitForPlaybackStart(player);
            break;
          }
          await playSong(
            Song(
              id: id,
              title: title,
              artist: track['artist']?.toString() ?? 'Unknown Artist',
              album: track['album']?.toString(),
              imageUrl: track['image_url']?.toString() ?? '',
              mediaUrl: track['media_url']?.toString() ?? '',
              language: track['language']?.toString(),
              genre: track['genre']?.toString(),
              durationSeconds: int.tryParse(
                '${track['duration'] ?? track['duration_seconds'] ?? ''}',
              ),
              tempo: double.tryParse('${track['tempo'] ?? ''}'),
            ),
          );
          await _waitForPlaybackStart(player);
          break;
      }
    } finally {
      _applyingRemoteCommand = false;
    }
    if (command == 'seek') {
      final index = _currentIndex;
      final trackId = index != null && index >= 0 && index < _queue.length
          ? _queue[index].id
          : null;
      unawaited(
        _realtime.publishPlaybackEvent(
          'seek',
          positionMs: _player?.position.inMilliseconds ?? 0,
          trackId: trackId,
        ),
      );
    }
    if (command == 'next' ||
        command == 'previous' ||
        command == 'play' ||
        command == 'pause' ||
        command == 'seek' ||
        command == 'toggle' ||
        command == 'play_track' ||
        command == 'append_track') {
      // Remote commands are state transitions. Publish the resulting player
      // state immediately instead of waiting for the normal 350ms throttle;
      // otherwise the web client can briefly keep rendering the old track.
      unawaited(_syncRealtime(force: true));
    }
  }

  Future<void> _syncOriginIsland({bool force = false}) async {
    if (_queue.isEmpty || _currentIndex == null) return;
    final now = DateTime.now();
    if (!force &&
        _lastOriginIslandUpdate != null &&
        now.difference(_lastOriginIslandUpdate!) < const Duration(seconds: 2)) {
      return;
    }
    final index = _currentIndex!;
    if (index < 0 || index >= _queue.length) return;
    final player = _player;
    if (player == null) return;
    _lastOriginIslandUpdate = now;
    final song = _queue[index];
    await OriginIslandService.update(
      mediaId: song.id,
      title: song.title,
      artist: song.artist,
      position: player.position,
      duration: player.duration,
      isPlaying: player.playing,
      artworkUrl: song.imageUrl,
    );
    await HomeWidgetService.updateNowPlaying(
      title: song.title,
      artist: song.artist,
      isPlaying: player.playing,
    );
  }

  Future<void> _fetchLyricsForWidget(Song song) async {
    _currentLyricsSongId = song.id;
    _currentLyricsData = null;
    _lastWidgetLyricIndex = null;
    try {
      final data = await _lyricsService.fetch(song);
      if (_currentLyricsSongId == song.id) {
        _currentLyricsData = data;
        _updateWidgetLyricsLine();
        final lyricsText = data.isSynced
            ? data.lines
                  .where((line) => line.time != null)
                  .map((line) {
                    final ms = line.time!.inMilliseconds;
                    final minutes = ms ~/ 60000;
                    final seconds = (ms ~/ 1000) % 60;
                    final millis = ms % 1000;
                    return '[${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${millis.toString().padLeft(3, '0')}] ${line.text}';
                  })
                  .join('\n')
            : data.text;
        if (lyricsText.trim().isNotEmpty) {
          unawaited(_realtime.publishLyrics(song.id, lyricsText));
        }
      }
    } catch (_) {
      if (_currentLyricsSongId == song.id) {
        unawaited(
          HomeWidgetService.updateLyrics(
            song: '${song.title} · ${song.artist}',
            text: 'Enjoy music on Loopin',
          ),
        );
      }
    }
  }

  void _updateWidgetLyricsLine() {
    final song =
        (_currentIndex != null &&
            _currentIndex! >= 0 &&
            _currentIndex! < _queue.length)
        ? _queue[_currentIndex!]
        : null;
    if (song == null) return;
    final data = _currentLyricsData;
    if (data == null || data.lines.isEmpty) {
      if (_lastWidgetLyricIndex == null) {
        _lastWidgetLyricIndex = 0;
        unawaited(
          HomeWidgetService.updateLyrics(
            song: '${song.title} · ${song.artist}',
            text: 'Playing on Loopin',
          ),
        );
      }
      return;
    }

    if (!data.isSynced) {
      if (_lastWidgetLyricIndex == null) {
        _lastWidgetLyricIndex = 0;
        final preview = data.text
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .take(4)
            .join('\n');
        unawaited(
          HomeWidgetService.updateLyrics(
            song: '${song.title} · ${song.artist}',
            text: preview.isNotEmpty ? preview : data.text,
          ),
        );
      }
      return;
    }

    final pos = _player?.position ?? Duration.zero;
    int? active;
    for (var i = 0; i < data.lines.length; i++) {
      final line = data.lines[i];
      if (line.time != null && line.time! <= pos) {
        active = i;
      } else if (line.time != null && line.time! > pos) {
        break;
      }
    }

    if (active != null && active != _lastWidgetLyricIndex) {
      _lastWidgetLyricIndex = active;
      final currentLine = data.lines[active].text.trim();
      final nextLine = (active + 1 < data.lines.length)
          ? data.lines[active + 1].text.trim()
          : '';
      final textToShow = nextLine.isNotEmpty
          ? '$currentLine\n$nextLine'
          : currentLine;
      unawaited(
        HomeWidgetService.updateLyrics(
          song: '${song.title} · ${song.artist}',
          text: textToShow.isNotEmpty ? textToShow : '♪',
        ),
      );
    }
  }

  /// Append a host-approved Listen Together suggestion without replacing the
  /// currently playing source or resetting its playhead.
  Future<void> appendSongToQueue(Song song) async {
    if (Song.isBlockedAlbum(song.album)) {
      throw StateError('This album is unavailable on Loopin.');
    }
    if (!_realtime.isPlaybackOwner) {
      await _realtime.sendAppendTrack({
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'image_url': song.imageUrl,
        'language': song.language,
        'genre': song.genre,
        'duration_seconds': song.durationSeconds,
        'tempo': song.tempo,
        'lyrics_id': song.lyricsId,
        'isrc': song.isrc,
      });
      return;
    }
    final activePlayer = await player;
    final playlist = _playlist;
    if (playlist == null || activePlayer.audioSource == null) {
      await playSong(song);
      return;
    }
    if (_queue.any((item) => item.id == song.id)) return;
    final playable = song.mediaUrl.isNotEmpty
        ? song
        : Song(
            id: song.id,
            title: song.title,
            artist: song.artist,
            album: song.album,
            imageUrl: song.imageUrl,
            mediaUrl: song.mediaUrl,
            isrc: song.isrc,
            language: song.language,
            durationSeconds: song.durationSeconds,
            tempo: song.tempo,
            genre: song.genre,
            lyricsId: song.lyricsId,
          );
    await playlist.add(_audioSourceFor(playable));
    _queue = [..._queue, playable];
    _publishQueue();
    unawaited(_syncRealtime(force: true));
  }

  void dispose() {
    _cacheDebounce?.cancel();
    _cacheRetryTimer?.cancel();
    _playbackSnapshotTimer?.cancel();
    unawaited(_persistPlaybackSnapshot());
    _playbackCache.dispose();
    _backgroundSyncTimer?.cancel();
    _stopListeningHeartbeat();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_realtime.dispose());
    _indexSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _playbackEventSubscription?.cancel();
    _positionSubscription?.cancel();
    _positionDiscontinuitySubscription?.cancel();
    _audioSessionSubscription?.cancel();
    unawaited(OriginIslandService.clear());
    unawaited(
      HomeWidgetService.updateNowPlaying(
        title: 'Nothing Playing',
        artist: 'Tap to open Loopin',
        isPlaying: false,
      ),
    );
    unawaited(
      HomeWidgetService.updateLyrics(
        song: 'No Song Playing',
        text:
            'Play a song with lyrics to see live verses right on your home screen.',
      ),
    );
    _queueController.close();
    _currentIndexController.close();
    _seekEventController.close();
    _repeatEventController.close();
    _player?.dispose();
  }
}
