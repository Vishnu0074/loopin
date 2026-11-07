import '../../models/song.dart';

abstract class PlayerRepository {
  Stream<Song?> get currentSongStream;
  Stream<List<Song>> get queueStream;
  Stream<bool> get isPlayingStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<double> get volumeStream;

  Song? get currentSong;
  List<Song> get queue;
  bool get isPlaying;
  Duration get position;
  Duration get duration;

  Future<void> playSong(Song song, {List<Song>? context});
  Future<void> togglePlayback();
  Future<void> pause();
  Future<void> resume();
  Future<void> next();
  Future<void> previous();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
}

