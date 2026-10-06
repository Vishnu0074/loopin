import '../models/song.dart';
import '../models/playlist.dart';
import 'auth_service.dart';
import 'stats_service.dart';

class PlaylistService {
  final AuthService _api=AuthService();
  Future<List<Playlist>> list() async { final d=await _api.get('/listening/playlists/'); return (d['playlists'] as List? ?? const []).whereType<Map>().map((x)=>Playlist.fromJson(Map<String,dynamic>.from(x))).toList(); }
  Future<Playlist> create(String name) async { final d=await _api.post('/listening/playlists/',{'name':name}); return Playlist.fromJson(d); }
  Future<Map<String,dynamic>> detail(int id) => _api.get('/listening/playlists/$id/');
  Future<void> addSong(int id,Song s) async { await _api.post('/listening/playlists/$id/songs/',{'song_id':s.id,'title':s.title,'artist':s.artist,'album':s.album??'','image_url':s.imageUrl}); }
  Future<void> removeSong(int id,String songId) async { await _api.delete('/listening/playlists/$id/songs/?song_id=${Uri.encodeComponent(songId)}'); }
  Future<void> reorder(int id,List<String> ids) async { await _api.patch('/listening/playlists/$id/reorder/',{'song_ids':ids}); }
  Future<Map<String,dynamic>> sources() => _api.get('/listening/playlists/sources/');
  Future<Map<String,dynamic>> stats() => StatsService().getCombinedStats();
}
