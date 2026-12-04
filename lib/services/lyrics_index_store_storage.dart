import 'dart:convert';

import '../models/song.dart';
import 'app_storage.dart';
import 'lyrics_index_store_interface.dart';

LyricsIndexStoreBackend createLyricsIndexStore() => _StorageLyricsIndexStore();

LyricsIndexStoreBackend createStorageLyricsIndexStore() =>
    _StorageLyricsIndexStore();

class _StorageLyricsIndexStore implements LyricsIndexStoreBackend {
  static const _key = 'loopin_local_lyrics_index';
  static const _maxEntries = 500;
  final AppStorage _storage = AppStorage();

  Future<List<Map<String, dynamic>>> _read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Stored lyrics index is not a list.');
    }
    return decoded.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  @override
  Future<bool> contains(String songId) async {
    final entries = await _read();
    return entries.any((entry) => entry['song_id'] == songId);
  }

  @override
  Future<void> cache({
    required Song song,
    required String lyrics,
    required String normalizedLyrics,
  }) async {
    final entries = await _read()
      ..removeWhere((entry) => entry['song_id'] == song.id);
    entries.insert(0, {
      'song_id': song.id,
      'song': song.toJson(),
      'lyrics': lyrics,
      'normalized_lyrics': normalizedLyrics,
    });
    await _storage.write(
      key: _key,
      value: jsonEncode(entries.take(_maxEntries).toList()),
    );
  }

  @override
  Future<List<Song>> search(
    String normalizedPhrase, {
    required int limit,
  }) async {
    final entries = await _read();
    final matches = <Song>[];
    for (final entry in entries) {
      final normalized = entry['normalized_lyrics']?.toString() ?? '';
      final song = entry['song'];
      if (normalized.contains(normalizedPhrase) && song is Map) {
        matches.add(Song.fromJson(Map<String, dynamic>.from(song)));
        if (matches.length >= limit) break;
      }
    }
    return matches;
  }
}
