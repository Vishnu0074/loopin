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

class LibraryBloc extends Bloc<LibraryEvent,LibraryState> {
  final PlaylistService repository;
  LibraryBloc(this.repository):super(const LibraryState()) {
    on<LibraryRequested>((event,emit)=>_load(emit));
    on<LibraryRefreshed>((event,emit)=>_load(emit));
    on<LikeToggled>(_toggleLike);
    on<PlaylistCreated>(_createPlaylist);
    on<PlaylistCreationAcknowledged>((event,emit)=>emit(state.copyWith(clearCreatedPlaylist:true)));
    on<PlaylistSongAdded>(_addSong);
    on<PlaylistSongRemoved>(_removeSong);
    on<PlaylistReordered>(_reorder);
  }

  Future<void> _load(Emitter<LibraryState> emit) async {
    emit(state.copyWith(loading:true,clearError:true));
    try {
      final results=await Future.wait([repository.list(),repository.likedSongs()]);
      emit(state.copyWith(playlists:results[0] as List<Playlist>,likedSongs:results[1] as List<Song>,loading:false,clearError:true));
    } catch(error) {
      emit(state.copyWith(loading:false,error:error.toString()));
    }
  }

  Future<void> _toggleLike(LikeToggled event,Emitter<LibraryState> emit) async {
    final song=event.song;
    final previous=state.likedSongs;
    final wasLiked=previous.any((item)=>item.id==song.id);
    final optimistic=wasLiked?previous.where((item)=>item.id!=song.id).toList():[song,...previous];
    final pending={...state.pendingLikeIds,song.id};
    emit(state.copyWith(likedSongs:optimistic,pendingLikeIds:pending,clearError:true));
    try {
      final actual=await repository.toggleLike(song);
      if(actual==wasLiked) throw StateError('The server returned an unexpected like state.');
    } catch(error) {
      emit(state.copyWith(likedSongs:previous,error:error.toString()));
    } finally {
      emit(state.copyWith(pendingLikeIds:{...state.pendingLikeIds}..remove(song.id)));
    }
  }

  Future<void> _createPlaylist(PlaylistCreated event,Emitter<LibraryState> emit) async {
    emit(state.copyWith(mutating:true,clearError:true));
    try {
      final created=await repository.create(event.name,isPublic:event.isPublic);
      emit(state.copyWith(playlists:[created,...state.playlists],mutating:false,createdPlaylist:created));
    } catch(error) { emit(state.copyWith(mutating:false,error:error.toString())); }
  }

  Future<void> _addSong(PlaylistSongAdded event,Emitter<LibraryState> emit) async {
    emit(state.copyWith(mutating:true,clearError:true));
    try { await repository.addSong(event.playlistId,event.song); emit(state.copyWith(mutating:false)); add(const LibraryRefreshed()); }
    catch(error) { emit(state.copyWith(mutating:false,error:error.toString())); }
  }

  Future<void> _removeSong(PlaylistSongRemoved event,Emitter<LibraryState> emit) async {
    emit(state.copyWith(mutating:true,clearError:true));
    try { await repository.removeSong(event.playlistId,event.songId); emit(state.copyWith(mutating:false)); add(const LibraryRefreshed()); }
    catch(error) { emit(state.copyWith(mutating:false,error:error.toString())); }
  }

  Future<void> _reorder(PlaylistReordered event,Emitter<LibraryState> emit) async {
    emit(state.copyWith(mutating:true,clearError:true));
    try { await repository.reorder(event.playlistId,event.songIds); emit(state.copyWith(mutating:false)); add(const LibraryRefreshed()); }
    catch(error) { emit(state.copyWith(mutating:false,error:error.toString())); add(const LibraryRefreshed()); }
  }
}
