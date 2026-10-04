import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models/song.dart';

class GlobalAudioService {
  static final GlobalAudioService _instance = GlobalAudioService._internal();

  late final Future<void> ready;
  AudioPlayer? _player;
  ConcatenatingAudioSource? _playlist;

  final _queueController = StreamController<List<Song>>.broadcast();
  final _currentIndexController = StreamController<int?>.broadcast();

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
    _player!.currentIndexStream.listen((index) {
      _currentIndex = index;
      _currentIndexController.add(index);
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
    if (songs.isEmpty) return;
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

    await player.setAudioSource(
      playlist,
      initialIndex: safeIndex,
      initialPosition: Duration.zero,
    );

    _currentIndex = safeIndex;
    _currentIndexController.add(_currentIndex);
  }

  Future<void> playSong(Song song, {List<Song>? context}) async {
    final songs = context ?? [song];
    final index = songs.indexWhere((item) => item.id == song.id);
    await setQueue(songs, initialIndex: index < 0 ? 0 : index);
    final player = await this.player;
    await player.play();
  }

  Future<void> next() async {
    final player = await this.player;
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
  }

  void dispose() {
    _queueController.close();
    _currentIndexController.close();
    _player?.dispose();
  }
}
