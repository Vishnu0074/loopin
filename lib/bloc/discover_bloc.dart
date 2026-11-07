import 'package:flutter_bloc/flutter_bloc.dart';
import '../domain/repositories/music_repository.dart';
import '../models/song.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Events
// ─────────────────────────────────────────────────────────────────────────────
sealed class DiscoverEvent {
  const DiscoverEvent();
}

class DiscoverSearchRequested extends DiscoverEvent {
  final String query;
  const DiscoverSearchRequested(this.query);
}

class DiscoverLoadMoreRequested extends DiscoverEvent {
  const DiscoverLoadMoreRequested();
}

class DiscoverCleared extends DiscoverEvent {
  const DiscoverCleared();
}

// ─────────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────────
enum DiscoverStatus { initial, loading, success, failure }

class DiscoverState {
  final DiscoverStatus status;
  final String query;
  final List<Song> songs;
  final int nextPage;
  final bool hasMore;
  final bool isLoadingMore;
  final String? errorMessage;

  const DiscoverState({
    this.status = DiscoverStatus.initial,
    this.query = '',
    this.songs = const [],
    this.nextPage = 1,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.errorMessage,
  });

  bool get isLoading => status == DiscoverStatus.loading;
  bool get hasResults => songs.isNotEmpty;

  DiscoverState copyWith({
    DiscoverStatus? status,
    String? query,
    List<Song>? songs,
    int? nextPage,
    bool? hasMore,
    bool? isLoadingMore,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DiscoverState(
      status: status ?? this.status,
      query: query ?? this.query,
      songs: songs ?? this.songs,
      nextPage: nextPage ?? this.nextPage,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BLoC
// ─────────────────────────────────────────────────────────────────────────────
class DiscoverBloc extends Bloc<DiscoverEvent, DiscoverState> {
  final MusicRepository repository;

  DiscoverBloc(this.repository) : super(const DiscoverState()) {
    on<DiscoverSearchRequested>(_onSearchRequested);
    on<DiscoverLoadMoreRequested>(_onLoadMoreRequested);
    on<DiscoverCleared>((e, emit) => emit(const DiscoverState()));
  }

  Future<void> _onSearchRequested(
    DiscoverSearchRequested event,
    Emitter<DiscoverState> emit,
  ) async {
    final clean = event.query.trim();
    if (clean.isEmpty) {
      emit(const DiscoverState());
      return;
    }

    emit(
      state.copyWith(
        status: DiscoverStatus.loading,
        query: clean,
        clearError: true,
      ),
    );

    try {
      final results = await repository.search(clean, pages: 2);
      emit(
        state.copyWith(
          status: DiscoverStatus.success,
          songs: results,
          nextPage: 3,
          hasMore: results.length >= 20,
          clearError: true,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          status: DiscoverStatus.failure,
          errorMessage: 'Unable to load music right now. Please try again.',
        ),
      );
    }
  }

  Future<void> _onLoadMoreRequested(
    DiscoverLoadMoreRequested event,
    Emitter<DiscoverState> emit,
  ) async {
    if (state.isLoadingMore || !state.hasMore || state.query.isEmpty) return;

    emit(state.copyWith(isLoadingMore: true));

    try {
      final nextBatch = await repository.searchPage(
        state.query,
        page: state.nextPage,
        limit: 20,
      );

      final existingIds = state.songs.map((s) => s.id).toSet();
      final fresh = nextBatch.where((s) => existingIds.add(s.id)).toList();

      emit(
        state.copyWith(
          songs: [...state.songs, ...fresh],
          nextPage: state.nextPage + 1,
          hasMore: nextBatch.length >= 20 && fresh.isNotEmpty,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      emit(state.copyWith(isLoadingMore: false));
    }
  }
}
