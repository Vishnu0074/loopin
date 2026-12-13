import 'package:sqflite/sqflite.dart';

import 'app_storage.dart';

/// SQLite-backed compact document store on native platforms. The secure
/// key-value store is only a fallback if the SQLite plugin is unavailable.
class LocalMusicDatabase {
  static final LocalMusicDatabase _instance = LocalMusicDatabase._();
  factory LocalMusicDatabase() => _instance;
  LocalMusicDatabase._();

  Future<Database?>? _database;
  final AppStorage _fallback = AppStorage();

  Future<Database?> get database =>
      _database ??= _open().then<Database?>((value) => value).catchError(
        (Object _) => null,
      );

  Future<Database> _open() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      '$directory/loopin_music.db',
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE local_documents (
            document_key TEXT PRIMARY KEY,
            document_value TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<String?> read(String key) async {
    final db = await database;
    if (db == null) return _fallback.read(key: 'music_db_$key');
    final rows = await db.query(
      'local_documents',
      columns: ['document_value'],
      where: 'document_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['document_value'] as String?;
  }

  Future<void> write(String key, String value) async {
    final db = await database;
    if (db == null) {
      await _fallback.write(key: 'music_db_$key', value: value);
      return;
    }
    await db.insert(
      'local_documents',
      {
        'document_key': key,
        'document_value': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(String key) async {
    final db = await database;
    if (db == null) {
      await _fallback.delete(key: 'music_db_$key');
      return;
    }
    await db.delete(
      'local_documents',
      where: 'document_key = ?',
      whereArgs: [key],
    );
  }
}
