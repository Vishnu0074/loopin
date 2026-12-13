import 'package:sqflite/sqflite.dart';

/// Small SQLite document store for local music metadata and user library data.
/// Audiovisual media bytes and temporary stream URLs are never stored here.
class LocalMusicDatabase {
  static final LocalMusicDatabase _instance = LocalMusicDatabase._();
  factory LocalMusicDatabase() => _instance;
  LocalMusicDatabase._();

  Future<Database>? _database;

  Future<Database> get database => _database ??= _open();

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
    await db.delete(
      'local_documents',
      where: 'document_key = ?',
      whereArgs: [key],
    );
  }
}
