import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/song.dart';
import 'lyrics_index_store_interface.dart';
import 'lyrics_index_store_storage.dart';

LyricsIndexStoreBackend createLyricsIndexStore() {
  if (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux) {
    return createStorageLyricsIndexStore();
  }
  return _SqliteLyricsIndexStore();
}

class _SqliteLyricsIndexStore implements LyricsIndexStoreBackend {
  static final Future<Database> _database = _openDatabase();

  static Future<Database> _openDatabase() async {
    final path = '${await getDatabasesPath()}/loopin_lyrics_index.db';
    return openDatabase(
      path,
      version: 1,
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE lyrics_index (
            song_id TEXT PRIMARY KEY,
            song_json TEXT NOT NULL,
            lyrics TEXT NOT NULL,
            normalized_lyrics TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  @override
  Future<bool> contains(String songId) async {
    final database = await _database;
    final rows = await database.query(
      'lyrics_index',
      columns: ['song_id'],
      where: 'song_id = ?',
      whereArgs: [songId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<void> cache({
    required Song song,
    required String lyrics,
    required String normalizedLyrics,
  }) async {
    final database = await _database;
    await database.insert(
      'lyrics_index',
      {
        'song_id': song.id,
        'song_json': jsonEncode(song.toJson()),
        'lyrics': lyrics,
        'normalized_lyrics': normalizedLyrics,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Song>> search(
    String normalizedPhrase, {
    required int limit,
  }) async {
    final database = await _database;
    final rows = await database.rawQuery(
      '''
      SELECT song_json FROM lyrics_index
      WHERE instr(normalized_lyrics, ?) > 0
      ORDER BY updated_at DESC
      LIMIT ?
      ''',
      [normalizedPhrase, limit],
    );
    return rows
        .map(
          (row) => Song.fromJson(
            Map<String, dynamic>.from(
              jsonDecode(row['song_json'] as String) as Map,
            ),
          ),
        )
        .toList();
  }
}
