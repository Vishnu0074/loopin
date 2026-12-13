import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/playlist_service.dart';

sealed class LibraryEvent { const LibraryEvent(); }
class LibraryRequested extends LibraryEvent { const LibraryRequested(); }
class LibraryRefreshed extends LibraryEvent { const LibraryRefreshed(); }
class LikeToggled extends LibraryEvent { final Song song; const LikeToggled(this.song); }
class PlaylistCreationAcknowledged extends LibraryEvent { const PlaylistCreationAcknowledged(); }
class PlaylistCreated extends LibraryEvent { final String name; final bool isPublic; const PlaylistCreated(this.name,{this.isPublic=false}); }
class PlaylistSongAdded extends LibraryEvent { final int playlistId; final Song song; const PlaylistSongAdded(this.playlistId,this.song); }
class PlaylistSongRemoved extends LibraryEvent { final int playlistId; final String songId; const PlaylistSongRemoved(this.playlistId,this.songId); }
class PlaylistReordered extends LibraryEvent { final int playlistId; final List<String> songIds; const PlaylistReordered(this.playlistId,this.songIds); }
class PlaylistRenamed extends LibraryEvent { final int playlistId; final String name; const PlaylistRenamed(this.playlistId,this.name); }
class PlaylistDeleted extends LibraryEvent { final int playlistId; const PlaylistDeleted(this.playlistId); }

class LibraryState {
  final List<Playlist> playlists;
  final List<Song> likedSongs;
  final bool loading;
  final bool mutating;
  final String? error;
  final Set<String> pendingLikeIds;
  final Playlist? createdPlaylist;
  const LibraryState({this.playlists=const [],this.likedSongs=const [],this.loading=false,this.mutating=false,this.error,this.pendingLikeIds=const {},this.createdPlaylist});
  LibraryState copyWith({List<Playlist>? playlists,List<Song>? likedSongs,bool? loading,bool? mutating,String? error,bool clearError=false,Set<String>? pendingLikeIds,Playlist? createdPlaylist,bool clearCreatedPlaylist=false})=>LibraryState(
    playlists:playlists??this.playlists,likedSongs:likedSongs??this.likedSongs,
    loading:loading??this.loading,mutating:mutating??this.mutating,
    error:clearError?null:(error??this.error),pendingLikeIds:pendingLikeIds??this.pendingLikeIds,createdPlaylist:clearCreatedPlaylist?null:(createdPlaylist??this.createdPlaylist),
  );
}

/// UI-first library state: user actions are reflected synchronously, then persisted
/// in the background. Failed writes roll back only their own optimistic change.
class LibraryBloc extends Bloc<LibraryEvent,LibraryState> {
  final PlaylistService repository;
  int _activeMutations = 0;
  int _temporaryPlaylistId = -1;

  LibraryBloc(this.repository):super(const LibraryState()) {
    on<LibraryRequested>((event,emit)=>_load(emit));
    on<LibraryRefreshed>((event,emit)=>_load(emit));
    on<LikeToggled>(_toggleLike);
    on<PlaylistCreated>(_createPlaylist);
    on<PlaylistCreationAcknowledged>((event,emit)=>emit(state.copyWith(clearCreatedPlaylist:true)));
    on<PlaylistSongAdded>(_addSong);
    on<PlaylistSongRemoved>(_removeSong);
    on<PlaylistReordered>(_reorder);
    on<PlaylistRenamed>(_renamePlaylist);
    on<PlaylistDeleted>(_deletePlaylist);
  }

  void _beginMutation(Emitter<LibraryState> emit) {
    _activeMutations++;
    emit(state.copyWith(mutating:true,clearError:true));
  }

  void _endMutation(Emitter<LibraryState> emit) {
    _activeMutations = (_activeMutations - 1).clamp(0, 1 << 30).toInt();
    emit(state.copyWith(mutating:_activeMutations > 0));
  }

  Future<void> _load(Emitter<LibraryState> emit) async {
    // Keep already-rendered content on screen during refresh/resume.
    final hasContent = state.playlists.isNotEmpty || state.likedSongs.isNotEmpty;
    emit(state.copyWith(loading:!hasContent,clearError:true));
    try {
      final results = await Future.wait([
        repository.list(),
        repository.likedSongs(),
      ]);
      if (isClosed) return;
      // Render SQLite/localStorage immediately. Remote migration is a one-time
      // background import and never blocks the first usable library state.
      if (_activeMutations == 0) {
        emit(state.copyWith(
          playlists: results[0] as List<Playlist>,
          likedSongs: results[1] as List<Song>,
          loading: false,
          clearError: true,
        ));
      } else {
        emit(state.copyWith(loading: false));
        return;
      }

      try {
        await repository.importRemoteLibraryOnce();
        if (isClosed || _activeMutations > 0) return;
        final refreshed = await Future.wait([
          repository.list(),
          repository.likedSongs(),
        ]);
        if (!isClosed && _activeMutations == 0) {
          emit(state.copyWith(
            playlists: refreshed[0] as List<Playlist>,
            likedSongs: refreshed[1] as List<Song>,
            loading: false,
            clearError: true,
          ));
        }
      } catch (_) {
        // Local data remains authoritative and usable when migration is offline.
      }
    } catch(error) {
      if (!isClosed) emit(state.copyWith(loading:false,error:error.toString()));
    }
  }

  Future<void> _toggleLike(LikeToggled event, Emitter<LibraryState> emit) async {
    final song = event.song;
    if (state.pendingLikeIds.contains(song.id)) return;
    emit(state.copyWith(
      pendingLikeIds: {...state.pendingLikeIds, song.id},
      clearError: true,
    ));
    try {
      await repository.toggleLike(song);
      final latest = await repository.likedSongs();
      if (!isClosed) emit(state.copyWith(likedSongs: latest, clearError: true));
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) {
        emit(state.copyWith(
          pendingLikeIds: {...state.pendingLikeIds}..remove(song.id),
        ));
      }
    }
  }

  Future<void> _createPlaylist(PlaylistCreated event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      final created = await repository.create(event.name, isPublic: event.isPublic);
      final playlists = await repository.list();
      if (!isClosed) emit(state.copyWith(
        playlists: playlists,
        createdPlaylist: created,
        clearError: true,
      ));
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

  Future<void> _refreshAfterMutation(Emitter<LibraryState> emit) async {
    final playlists = await repository.list();
    if (!isClosed) emit(state.copyWith(playlists: playlists, clearError: true));
  }

  Future<void> _addSong(PlaylistSongAdded event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      await repository.addSong(event.playlistId, event.song);
      await _refreshAfterMutation(emit);
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

  Future<void> _removeSong(PlaylistSongRemoved event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      await repository.removeSong(event.playlistId, event.songId);
      await _refreshAfterMutation(emit);
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

  Future<void> _reorder(PlaylistReordered event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      await repository.reorder(event.playlistId, event.songIds);
      await _refreshAfterMutation(emit);
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

  Future<void> _renamePlaylist(PlaylistRenamed event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      await repository.rename(event.playlistId, event.name);
      await _refreshAfterMutation(emit);
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

  Future<void> _deletePlaylist(PlaylistDeleted event, Emitter<LibraryState> emit) async {
    _beginMutation(emit);
    try {
      await repository.delete(event.playlistId);
      await _refreshAfterMutation(emit);
    } catch (error) {
      if (!isClosed) emit(state.copyWith(error: error.toString()));
    } finally {
      if (!isClosed) _endMutation(emit);
    }
  }

}
