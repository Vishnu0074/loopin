import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../domain/repositories/player_repository.dart';
import '../models/song.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Events
// ─────────────────────────────────────────────────────────────────────────────
sealed class PlayerEvent {
  const PlayerEvent();
}

class PlayerStarted extends PlayerEvent {
  const PlayerStarted();
}

class PlayerSongUpdated extends PlayerEvent {
  final Song? song;
  const PlayerSongUpdated(this.song);
}

class PlayerQueueUpdated extends PlayerEvent {
  final List<Song> queue;
  const PlayerQueueUpdated(this.queue);
}

class PlayerPlayingUpdated extends PlayerEvent {
  final bool isPlaying;
  const PlayerPlayingUpdated(this.isPlaying);
}

class PlayerPositionUpdated extends PlayerEvent {
  final Duration position;
  const PlayerPositionUpdated(this.position);
}

class PlayerDurationUpdated extends PlayerEvent {
  final Duration duration;
  const PlayerDurationUpdated(this.duration);
}

class PlayerVolumeUpdated extends PlayerEvent {
  final double volume;
  const PlayerVolumeUpdated(this.volume);
}

class PlayerPlayRequested extends PlayerEvent {
  final Song song;
  final List<Song>? context;
  const PlayerPlayRequested(this.song, {this.context});
}

class PlayerToggleRequested extends PlayerEvent {
  const PlayerToggleRequested();
}

class PlayerNextRequested extends PlayerEvent {
  const PlayerNextRequested();
}

class PlayerPreviousRequested extends PlayerEvent {
  const PlayerPreviousRequested();
}

class PlayerSeekRequested extends PlayerEvent {
  final Duration position;
  const PlayerSeekRequested(this.position);
}

class PlayerVolumeSetRequested extends PlayerEvent {
  final double volume;
  const PlayerVolumeSetRequested(this.volume);
}

// ─────────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────────
class PlayerState {
  final Song? currentSong;
  final List<Song> queue;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double volume;

  const PlayerState({
    this.currentSong,
    this.queue = const [],
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
  });

  bool get hasTrack => currentSong != null;

  PlayerState copyWith({
    Song? currentSong,
    bool clearCurrentSong = false,
    List<Song>? queue,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    double? volume,
  }) {
    return PlayerState(
      currentSong: clearCurrentSong ? null : (currentSong ?? this.currentSong),
      queue: queue ?? this.queue,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BLoC
// ─────────────────────────────────────────────────────────────────────────────
class PlayerBloc extends Bloc<PlayerEvent, PlayerState> {
  final PlayerRepository repository;

  StreamSubscription<Song?>? _songSub;
  StreamSubscription<List<Song>>? _queueSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<double>? _volumeSub;

  PlayerBloc(this.repository) : super(const PlayerState()) {
    on<PlayerStarted>(_onStarted);
    on<PlayerSongUpdated>(
      (e, emit) => emit(
        state.copyWith(currentSong: e.song, clearCurrentSong: e.song == null),
      ),
    );
    on<PlayerQueueUpdated>((e, emit) => emit(state.copyWith(queue: e.queue)));
    on<PlayerPlayingUpdated>(
      (e, emit) => emit(state.copyWith(isPlaying: e.isPlaying)),
    );
    on<PlayerPositionUpdated>(
      (e, emit) => emit(state.copyWith(position: e.position)),
    );
    on<PlayerDurationUpdated>(
      (e, emit) => emit(state.copyWith(duration: e.duration)),
    );
    on<PlayerVolumeUpdated>(
      (e, emit) => emit(state.copyWith(volume: e.volume)),
    );

    on<PlayerPlayRequested>((e, emit) async {
      await repository.playSong(e.song, context: e.context);
    });

    on<PlayerToggleRequested>((e, emit) async {
      await repository.togglePlayback();
    });

    on<PlayerNextRequested>((e, emit) async {
      await repository.next();
    });

    on<PlayerPreviousRequested>((e, emit) async {
      await repository.previous();
    });

    on<PlayerSeekRequested>((e, emit) async {
      await repository.seek(e.position);
    });

    on<PlayerVolumeSetRequested>((e, emit) async {
      await repository.setVolume(e.volume);
    });
  }

  void _onStarted(PlayerStarted event, Emitter<PlayerState> emit) {
    emit(
      state.copyWith(
        currentSong: repository.currentSong,
        queue: repository.queue,
        position: repository.position,
      ),
    );

    _songSub?.cancel();
    _songSub = repository.currentSongStream.listen((song) {
      if (!isClosed) add(PlayerSongUpdated(song));
    });

    _queueSub?.cancel();
    _queueSub = repository.queueStream.listen((queue) {
      if (!isClosed) add(PlayerQueueUpdated(queue));
    });

    _playingSub?.cancel();
    _playingSub = repository.isPlayingStream.listen((playing) {
      if (!isClosed) add(PlayerPlayingUpdated(playing));
    });

    _positionSub?.cancel();
    _positionSub = repository.positionStream.listen((pos) {
      if (!isClosed) add(PlayerPositionUpdated(pos));
    });

    _durationSub?.cancel();
    _durationSub = repository.durationStream.listen((dur) {
      if (!isClosed && dur != null) add(PlayerDurationUpdated(dur));
    });

    _volumeSub?.cancel();
    _volumeSub = repository.volumeStream.listen((vol) {
      if (!isClosed) add(PlayerVolumeUpdated(vol));
    });
  }

  @override
  Future<void> close() {
    _songSub?.cancel();
    _queueSub?.cancel();
    _playingSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _volumeSub?.cancel();
    return super.close();
  }
}
