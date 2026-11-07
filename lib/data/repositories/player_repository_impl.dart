import 'dart:async';
import '../../domain/repositories/player_repository.dart';
import '../../models/song.dart';
import '../../services/audio_service.dart';

class PlayerRepositoryImpl implements PlayerRepository {
  final GlobalAudioService _audioService;

  PlayerRepositoryImpl([GlobalAudioService? audioService])
    : _audioService = audioService ?? GlobalAudioService();

  @override
  Stream<Song?> get currentSongStream =>
      _audioService.currentIndexStream.map((index) {
        final q = _audioService.queue;
        if (index == null || index < 0 || index >= q.length) return null;
        return q[index];
      });

  @override
  Stream<List<Song>> get queueStream => _audioService.queueStream;

  @override
  Stream<bool> get isPlayingStream =>
      _audioService.playerStateStream.map((state) => state.playing);

  @override
  Stream<Duration> get positionStream => Stream.fromFuture(
    _audioService.player,
  ).asyncExpand((player) => player.positionStream);

  @override
  Stream<Duration?> get durationStream => Stream.fromFuture(
    _audioService.player,
  ).asyncExpand((player) => player.durationStream);

  @override
  Stream<double> get volumeStream => Stream.fromFuture(
    _audioService.player,
  ).asyncExpand((player) => player.volumeStream);

  @override
  Song? get currentSong {
    final idx = _audioService.currentIndex;
    final q = _audioService.queue;
    if (idx == null || idx < 0 || idx >= q.length) return null;
    return q[idx];
  }

  @override
  List<Song> get queue => _audioService.queue;

  @override
  bool get isPlaying => false; // Derived reactively via stream / player

  @override
  Duration get position => _audioService.currentPosition;

  @override
  Duration get duration => Duration.zero;

  @override
  Future<void> playSong(Song song, {List<Song>? context}) =>
      _audioService.playSong(song, context: context);

  @override
  Future<void> togglePlayback() => _audioService.togglePlayback();

  @override
  Future<void> pause() async {
    final p = await _audioService.player;
    await p.pause();
  }

  @override
  Future<void> resume() async {
    final p = await _audioService.player;
    await p.play();
  }

  @override
  Future<void> next() => _audioService.next();

  @override
  Future<void> previous() => _audioService.previous();

  @override
  Future<void> seek(Duration position) => _audioService.seek(position);

  @override
  Future<void> setVolume(double volume) async {
    final p = await _audioService.player;
    await p.setVolume(volume);
  }
}
