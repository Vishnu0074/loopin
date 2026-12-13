import 'app_storage.dart';

/// Web storage adapter. IndexedDB/localStorage stores only compact JSON
/// metadata; remote artwork remains referenced by URL and audio is not cached.
class LocalMusicDatabase {
  static final LocalMusicDatabase _instance = LocalMusicDatabase._();
  factory LocalMusicDatabase() => _instance;
  LocalMusicDatabase._();

  final AppStorage _storage = AppStorage();

  Future<String?> read(String key) => _storage.read(key: 'music_db_$key');

  Future<void> write(String key, String value) =>
      _storage.write(key: 'music_db_$key', value: value);

  Future<void> delete(String key) =>
      _storage.delete(key: 'music_db_$key');
}
