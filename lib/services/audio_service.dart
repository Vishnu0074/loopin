import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models/song.dart';
import 'monochrome_api.dart';
import 'origin_island_service.dart';
import 'debug_log_service.dart';
import 'recommendation_service.dart';
import '../models/audio_settings.dart';
import 'audio_settings_service.dart';
import 'audio_effects_service.dart';
import 'service_config_service.dart';

final _audioLog = LoopinDebugLogService.instance;

class GlobalAudioService {
  static final GlobalAudioService _instance = GlobalAudioService._internal();

  late final Future<void> ready;
  AudioPlayer? _player;
  ConcatenatingAudioSource? _playlist;

  final _queueController = StreamController<List<Song>>.broadcast();
  final _currentIndexController = StreamController<int?>.broadcast();
  final _recommendations = RecommendationService();
  Future<void>? _recommendationJob;

  StreamSubscription<int?>? _indexSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  DateTime? _lastOriginIslandUpdate;
  bool _originPermissionRequested = false;
  AudioSettings _audioSettings = const AudioSettings();
  StreamSubscription<int?>? _audioSessionSubscription;

  List<Song> _queue = const [];
  int? _currentIndex;

  factory GlobalAudioService() => _instance;

  GlobalAudioService._internal() {
    ready = _initialize();
  }

  Future<void> _initialize() async {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.example.loopin.audio',
      androidNotificationChannelName: 'Loopin Playback',
      androidNotificationOngoing: true,
    );

    _player = AudioPlayer();
    _audioSettings = await AudioSettingsService().load();
    _audioSessionSubscription = _player!.androidAudioSessionIdStream.listen((id) {
      if (id != null) unawaited(_applyNativeEffects(id));
    });

    _indexSubscription = _player!.currentIndexStream.listen((index) {
      _currentIndex = index;
      _currentIndexController.add(index);
      final song = index != null && index >= 0 && index < _queue.length ? _queue[index] : null;
      if (song != null) {
        _recommendations.recordPlay(song);
        unawaited(_ensureRecommendations());
      }
      unawaited(_syncOriginIsland(force: true));
    });

    _playerStateSubscription = _player!.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        final index = _currentIndex;
        if (index != null && index >= 0 && index < _queue.length) {
          _recommendations.recordCompletion(_queue[index]);
        }
        unawaited(_ensureRecommendations());
        unawaited(OriginIslandService.clear());
      } else {
        unawaited(_syncOriginIsland(force: true));
      }
    });

    _positionSubscription = _player!.positionStream.listen((_) {
      unawaited(_syncOriginIsland());
    });
  }

  Future<AudioPlayer> get player async {
    await ready;
    return _player!;
  }

  Stream<List<Song>> get queueStream => _queueController.stream;
  Stream<int?> get currentIndexStream => _currentIndexController.stream;
  List<Song> get queue => List.unmodifiable(_queue);
  int? get currentIndex => _currentIndex;

  Future<void> setQueue(List<Song> songs, {int initialIndex = 0}) async {
    _audioLog.info('AUDIO setQueue: ${songs.length} song(s)');
    if (songs.isEmpty) {
      _audioLog.warning('AUDIO setQueue skipped because queue is empty');
      return;
    }
    final player = await this.player;

    _queue = List.of(songs);
    _queueController.add(List.unmodifiable(_queue));

    final sources = songs.map((song) {
      return AudioSource.uri(
        Uri.parse(song.mediaUrl),
        tag: MediaItem(
          id: song.id,
          album: song.album ?? 'Loopin',
          title: song.title,
          artist: song.artist,
          artUri: Uri.tryParse(song.imageUrl),
        ),
      );
    }).toList();

    final safeIndex = initialIndex.clamp(0, sources.length - 1);
    final playlist = ConcatenatingAudioSource(children: sources);
    _playlist = playlist;

    _audioLog.info('AUDIO loading playlist into just_audio');
    await player.setAudioSource(
      playlist,
      initialIndex: safeIndex,
      initialPosition: Duration.zero,
    );

    _audioLog.success('AUDIO playlist loaded; initialIndex=$safeIndex');
    _currentIndex = safeIndex;
    _currentIndexController.add(_currentIndex);
    await _syncOriginIsland(force: true);
  }

  Future<void> playSong(Song song, {List<Song>? context}) async {
    if (!await ServiceConfigService().enabled('streaming')) throw StateError('Music streaming is temporarily unavailable.');
    if (!await ServiceConfigService().enabled('high_quality_audio') && _audioSettings.quality == '320') _audioSettings = _audioSettings.copyWith(quality: 'auto');
    _audioLog.info('AUDIO play requested: "${song.title}" by ${song.artist}');
    final quality = await ServiceConfigService().enabled('high_quality_audio') ? _audioSettings.quality : 'auto';
    final mediaUrl = await MonochromeApi().resolveStream(song, quality: quality);
    if (mediaUrl == null) {
      _audioLog.error('AUDIO no playable stream returned for "${song.title}"');
      throw StateError('No playable stream was found for "${song.title}".');
    }
    _audioLog.success('AUDIO stream resolved: ${mediaUrl.substring(0, mediaUrl.length > 180 ? 180 : mediaUrl.length)}');

    final playableSong = Song(
      id: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      imageUrl: song.imageUrl,
      mediaUrl: mediaUrl,
      isrc: song.isrc,
    );

    await setQueue([playableSong]);

    if (!_originPermissionRequested) {
      _originPermissionRequested = true;
      await OriginIslandService.requestNotificationPermission();
    }

    final player = await this.player;
    _audioLog.info('AUDIO calling just_audio.play()');
    try {
      await player.play();
      _audioLog.success('AUDIO playback started');
    } catch (error) {
      _audioLog.error('AUDIO playback failed: $error');
      rethrow;
    }
    await _syncOriginIsland(force: true);

    unawaited(_ensureRecommendations());
  }

  Future<void> _ensureRecommendations() {
    if (_recommendationJob != null) return _recommendationJob!;
    _recommendationJob = _populateRecommendations().whenComplete(() {
      _recommendationJob = null;
    });
    return _recommendationJob!;
  }

  Future<void> _populateRecommendations() async {
    final currentIndex = _currentIndex;
    if (currentIndex == null || currentIndex < 0 || currentIndex >= _queue.length) return;

    final remaining = _queue.length - currentIndex - 1;
    if (remaining >= 3) return;

    final current = _queue[currentIndex];
    final existingIds = _queue.map((song) => song.id).toSet();
    final recommendations = await _recommendations.buildRecommendations(
      current,
      excludeIds: existingIds,
      limit: 6,
    );

    final playlist = _playlist;
    if (playlist == null || recommendations.isEmpty) return;

    for (final candidate in recommendations) {
      try {
        final mediaUrl = await MonochromeApi().resolveStream(candidate, quality: _audioSettings.quality);
        if (mediaUrl == null) continue;

        final playable = Song(
          id: candidate.id,
          title: candidate.title,
          artist: candidate.artist,
          album: candidate.album,
          imageUrl: candidate.imageUrl,
          mediaUrl: mediaUrl,
          isrc: candidate.isrc,
        );

        await playlist.add(
          AudioSource.uri(
            Uri.parse(playable.mediaUrl),
            tag: MediaItem(
              id: playable.id,
              album: playable.album ?? 'Loopin',
              title: playable.title,
              artist: playable.artist,
              artUri: Uri.tryParse(playable.imageUrl),
            ),
          ),
        );

        _queue = [..._queue, playable];
        _queueController.add(List.unmodifiable(_queue));
        _audioLog.success('AUDIO recommendation queued: "\${playable.title}"');
      } catch (error) {
        _audioLog.warning('AUDIO recommendation failed: \${error}');
      }
    }
  }

  Future<void> applyAudioSettings(AudioSettings settings) async {
    _audioSettings = settings;
    final id = _player?.androidAudioSessionId;
    if (id != null) await _applyNativeEffects(id);
  }

  Future<void> _applyNativeEffects(int sessionId) async {
    await AudioEffectsService().apply(sessionId: sessionId, settings: _audioSettings);
  }

  Future<void> next() async {
    final player = await this.player;
    final index=_currentIndex; if(index!=null&&index>=0&&index<_queue.length) _recommendations.recordSkip(_queue[index], listened: player.position);
    if (player.hasNext) {
      await player.seekToNext();
      await player.play();
    }
  }

  Future<void> previous() async {
    final player = await this.player;
    if (player.position > const Duration(seconds: 3)) {
      await player.seek(Duration.zero);
      return;
    }
    if (player.hasPrevious) {
      await player.seekToPrevious();
      await player.play();
    }
  }

  Future<void> toggleShuffle() async {
    final player = await this.player;
    await player.setShuffleModeEnabled(!player.shuffleModeEnabled);
  }

  Future<void> toggleRepeat() async {
    final player = await this.player;
    await player.setLoopMode(
      player.loopMode == LoopMode.one ? LoopMode.off : LoopMode.one,
    );
  }

  Future<void> removeFromQueue(int index) async {
    final player = await this.player;
    final playlist = _playlist;
    if (playlist == null ||
        index < 0 ||
        index >= _queue.length ||
        _queue.length == 1) {
      return;
    }

    await playlist.removeAt(index);
    _queue = List.of(_queue)..removeAt(index);
    _queueController.add(List.unmodifiable(_queue));
    _currentIndex = player.currentIndex;
    _currentIndexController.add(_currentIndex);
    await _syncOriginIsland(force: true);
  }

  Future<void> _syncOriginIsland({bool force = false}) async {
    if (_queue.isEmpty || _currentIndex == null) return;

    final now = DateTime.now();
    if (!force &&
        _lastOriginIslandUpdate != null &&
        now.difference(_lastOriginIslandUpdate!) <
            const Duration(seconds: 2)) {
      return;
    }

    final index = _currentIndex!;
    if (index < 0 || index >= _queue.length) return;

    final player = _player;
    if (player == null) return;

    _lastOriginIslandUpdate = now;
    final song = _queue[index];

    await OriginIslandService.update(
      title: song.title,
      artist: song.artist,
      position: player.position,
      duration: player.duration,
      isPlaying: player.playing,
    );
  }

  void dispose() {
    _indexSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _positionSubscription?.cancel();
    _audioSessionSubscription?.cancel();
    unawaited(OriginIslandService.clear());
    _queueController.close();
    _currentIndexController.close();
    _player?.dispose();
  }
}
