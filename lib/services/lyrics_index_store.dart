import 'package:flutter/foundation.dart';

import '../models/song.dart';
import 'lyrics_index_store_interface.dart';
import 'lyrics_index_store_storage.dart'
    if (dart.library.io) 'lyrics_index_store_io.dart' as platform;

class LyricsIndexStore {
  LyricsIndexStore() : _backend = platform.createLyricsIndexStore();

  LyricsIndexStore.withBackend(this._backend);

  final LyricsIndexStoreBackend _backend;

  Future<bool> contains(String songId) => _backend.contains(songId);

  Future<void> cache(Song song, String lyrics) {
    final normalized = normalizeLyrics(lyrics);
    if (song.id.isEmpty || normalized.isEmpty) return Future<void>.value();
    return _backend.cache(
      song: song,
      lyrics: lyrics,
      normalizedLyrics: normalized,
    );
  }

  Future<List<Song>> search(String phrase, {int limit = 50}) {
    final normalized = normalizeLyrics(phrase);
    if (normalized.isEmpty) return Future<List<Song>>.value(const []);
    return _backend.search(normalized, limit: limit.clamp(1, 200));
  }

  static String normalizeLyrics(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

@visibleForTesting
LyricsIndexStore createLyricsIndexStoreForTesting(
  LyricsIndexStoreBackend backend,
) => LyricsIndexStore.withBackend(backend);
