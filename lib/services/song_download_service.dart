import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/song.dart';
import 'app_storage.dart';
import 'audio_service.dart';
import 'local_data_service.dart';

class OfflineMusicLibrary {
  final List<Song> loopinDownloads;
  final List<Song> otherAudioFiles;
  final bool hasAudioPermission;

  const OfflineMusicLibrary({
    required this.loopinDownloads,
    required this.otherAudioFiles,
    required this.hasAudioPermission,
  });

  List<Song> get combined => [...loopinDownloads, ...otherAudioFiles];
}

class SongDownloadService {
  SongDownloadService._();
  static final SongDownloadService _instance = SongDownloadService._();
  factory SongDownloadService() => _instance;

  static const _channel = MethodChannel('com.example.loopin/downloads');
  static const _downloadsIndexKey = 'loopin_downloaded_songs_v1';
  static const _audioExtensions = {
    '.m4a',
    '.mp3',
    '.flac',
    '.wav',
    '.ogg',
    '.aac',
    '.opus',
    '.webm',
  };

  final AppStorage _storage = AppStorage();
  final Set<String> _inFlightSongIds = {};

  Future<bool> isDownloaded(Song song) async {
    final existing = await _readDownloadedIndex();
    final baseName = _sanitizeFileName(
      song.artist.trim().isNotEmpty
          ? '${song.artist} - ${song.title}'
          : song.title,
    ).toLowerCase();
    for (final row in existing) {
      final matchesId =
          song.id.isNotEmpty && row['id']?.toString() == song.id;
      final fileName = row['file_name']?.toString().toLowerCase() ?? '';
      final matchesName =
          fileName.isNotEmpty && _stem(fileName) == baseName;
      if (!matchesId && !matchesName) continue;
      final localPath = row['local_path']?.toString() ?? '';
      if (localPath.isNotEmpty) {
        return File(localPath).exists();
      }
      return true;
    }
    return false;
  }

  Future<String> downloadSong(Song song) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Direct Downloads folder saving is not supported on web.',
      );
    }
    if (await isDownloaded(song)) {
      throw StateError('Already downloaded');
    }
    if (_inFlightSongIds.contains(song.id)) {
      throw StateError('Download already in progress');
    }
    _inFlightSongIds.add(song.id);
    try {

    final source = await GlobalAudioService().resolveDownloadSource(song);
    if (source == null || source.isEmpty) {
      throw StateError('Could not resolve an audio stream for this song.');
    }

    final baseName = _sanitizeFileName(
      song.artist.trim().isNotEmpty
          ? '${song.artist} - ${song.title}'
          : song.title,
    );

    if (source.startsWith('http://') || source.startsWith('https://')) {
      final response = await http
          .get(Uri.parse(source))
          .timeout(const Duration(minutes: 2));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Download failed (HTTP ${response.statusCode})',
          uri: Uri.parse(source),
        );
      }
      final extInfo = _extensionAndMime(
        contentType: response.headers['content-type'],
        url: source,
      );
      final fileName = '$baseName.${extInfo.$1}';
      final saved = await _saveBytesToDownloads(
        bytes: response.bodyBytes,
        fileName: fileName,
        mimeType: extInfo.$2,
      );
      await _recordDownloadedSong(
        song,
        fileName: saved.$1,
        localPath: saved.$2,
        bytes: response.bodyBytes.length,
      );
      return saved.$1;
    }

    final localFile = File(source);
    if (!await localFile.exists()) {
      throw const FileSystemException('Cached audio file no longer exists.');
    }
    final extInfo = _extensionAndMime(url: source);
    final fileName = '$baseName.${extInfo.$1}';
    final bytes = await localFile.readAsBytes();
    final saved = await _saveBytesToDownloads(
      bytes: bytes,
      fileName: fileName,
      mimeType: extInfo.$2,
    );
    await _recordDownloadedSong(
      song,
      fileName: saved.$1,
      localPath: saved.$2,
      bytes: bytes.length,
    );
    return saved.$1;
    } finally {
      _inFlightSongIds.remove(song.id);
    }
  }

  Future<bool> requestAudioPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return (await _channel.invokeMethod<bool>('requestAudioPermission')) ==
          true;
    } on MissingPluginException {
      throw StateError(
        'Audio permission requires a full app rebuild/reinstall.',
      );
    }
  }

  Future<OfflineMusicLibrary> loadOfflineMusic() async {
    final recorded = await _readDownloadedIndex();
    final recordedByFileName = <String, Map<String, dynamic>>{
      for (final row in recorded)
        if ((row['file_name']?.toString() ?? '').isNotEmpty)
          row['file_name'].toString().toLowerCase(): row,
    };
    final knownImageByKey = await _knownImagesByTitleArtist();

    if (kIsWeb) {
      return const OfflineMusicLibrary(
        loopinDownloads: [],
        otherAudioFiles: [],
        hasAudioPermission: true,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      var hasPermission = false;
      final loopinSongs = <Song>[];
      final otherSongs = <Song>[];
      final seenLoopinFiles = <String>{};

      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'listOfflineAudio',
        );
        hasPermission = raw?['hasPermission'] == true;
        final items = (raw?['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

        for (final item in items) {
          final uri = item['uri']?.toString() ?? '';
          if (uri.isEmpty) continue;
          final displayName = item['displayName']?.toString() ?? '';
          final key = displayName.toLowerCase();
          final matched = recordedByFileName[key];
          if (matched != null) {
            seenLoopinFiles.add(key);
            loopinSongs.add(
              Song(
                id: matched['id']?.toString() ?? item['id']?.toString() ?? uri,
                title: matched['title']?.toString() ??
                    item['title']?.toString() ??
                    'Unknown Title',
                artist: matched['artist']?.toString() ??
                    item['artist']?.toString() ??
                    'Unknown Artist',
                album: matched['album']?.toString() ?? item['album']?.toString(),
                imageUrl: matched['image_url']?.toString() ?? '',
                mediaUrl: uri,
                durationSeconds: (item['duration'] as num?)?.toInt(),
              ),
            );
          } else {
            final parsed = _parseTitleArtist(
              rawTitle: item['title']?.toString() ?? '',
              rawArtist: item['artist']?.toString() ?? '',
              displayName: displayName,
            );
            final imageUrl =
                knownImageByKey['${parsed.$2.toLowerCase()}|${parsed.$1.toLowerCase()}'] ??
                '';
            otherSongs.add(
              Song(
                id: item['id']?.toString() ?? uri,
                title: parsed.$1,
                artist: parsed.$2,
                album: item['album']?.toString(),
                imageUrl: imageUrl,
                mediaUrl: uri,
                durationSeconds: (item['duration'] as num?)?.toInt(),
              ),
            );
          }
        }
      } catch (_) {}

      // Expose Loopin downloads directly via their saved MediaStore content URI
      // or local path even if MediaStore audio permission is not granted.
      for (final row in recorded) {
        final fileName = row['file_name']?.toString().toLowerCase() ?? '';
        if (seenLoopinFiles.contains(fileName)) continue;
        final contentUri = row['content_uri']?.toString() ?? '';
        final localPath = row['local_path']?.toString() ?? '';
        final playableSource = contentUri.isNotEmpty
            ? contentUri
            : (localPath.isNotEmpty && await File(localPath).exists()
                  ? localPath
                  : '');
        if (playableSource.isNotEmpty) {
          loopinSongs.add(
            Song(
              id: row['id']?.toString() ?? playableSource,
              title: row['title']?.toString() ?? 'Unknown Title',
              artist: row['artist']?.toString() ?? 'Unknown Artist',
              album: row['album']?.toString(),
              imageUrl: row['image_url']?.toString() ?? '',
              mediaUrl: playableSource,
            ),
          );
        }
      }

      return OfflineMusicLibrary(
        loopinDownloads: loopinSongs,
        otherAudioFiles: otherSongs,
        hasAudioPermission: hasPermission,
      );
    }

    // Desktop (macOS, Windows, Linux)
    final loopinSongs = <Song>[];
    final otherSongs = <Song>[];
    final downloadsDir = await getDownloadsDirectory();
    if (downloadsDir != null && await downloadsDir.exists()) {
      await for (final entity in downloadsDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final dot = name.lastIndexOf('.');
        final ext = dot >= 0 ? name.substring(dot).toLowerCase() : '';
        if (!_audioExtensions.contains(ext)) continue;
        final matched = recordedByFileName[name.toLowerCase()];
        if (matched != null) {
          loopinSongs.add(
            Song(
              id: matched['id']?.toString() ?? entity.path,
              title: matched['title']?.toString() ?? _stem(name),
              artist: matched['artist']?.toString() ?? 'Loopin Download',
              album: matched['album']?.toString(),
              imageUrl: matched['image_url']?.toString() ?? '',
              mediaUrl: entity.path,
            ),
          );
        } else {
          otherSongs.add(
            Song(
              id: 'offline:${entity.path}',
              title: _stem(name),
              artist: 'Local audio',
              imageUrl: '',
              mediaUrl: entity.path,
            ),
          );
        }
      }
    }

    return OfflineMusicLibrary(
      loopinDownloads: loopinSongs,
      otherAudioFiles: otherSongs,
      hasAudioPermission: true,
    );
  }

  String _stem(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  (String, String) _parseTitleArtist({
    required String rawTitle,
    required String rawArtist,
    required String displayName,
  }) {
    final cleanArtist = rawArtist.trim() == '<unknown>' ? '' : rawArtist.trim();
    final stem = _stem(displayName).trim();
    if (cleanArtist.isNotEmpty) {
      return (rawTitle.trim().isNotEmpty ? rawTitle.trim() : stem, cleanArtist);
    }
    final source = stem.isNotEmpty ? stem : rawTitle.trim();
    final sep = source.indexOf(' - ');
    if (sep > 0 && sep + 3 < source.length) {
      final artist = source.substring(0, sep).trim();
      final title = source.substring(sep + 3).trim();
      if (artist.isNotEmpty && title.isNotEmpty) {
        return (title, artist);
      }
    }
    return (source.isNotEmpty ? source : 'Unknown Title', 'Unknown Artist');
  }

  Future<Map<String, String>> _knownImagesByTitleArtist() async {
    final map = <String, String>{};
    try {
      final local = LocalDataService();
      final liked = await local.loadLikedSongs();
      for (final s in liked) {
        if (s.imageUrl.isNotEmpty) {
          map['${s.artist.toLowerCase()}|${s.title.toLowerCase()}'] =
              s.imageUrl;
        }
      }
      final history = await local.loadListeningHistory();
      for (final h in history) {
        final img = h['image_url']?.toString() ?? '';
        final title = h['title']?.toString() ?? '';
        final artist = h['artist']?.toString() ?? '';
        if (img.isNotEmpty && title.isNotEmpty && artist.isNotEmpty) {
          map['${artist.toLowerCase()}|${title.toLowerCase()}'] = img;
        }
      }
    } catch (_) {}
    return map;
  }

  Future<List<Map<String, dynamic>>> _readDownloadedIndex() async {
    try {
      final raw = await _storage.read(key: _downloadsIndexKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _recordDownloadedSong(
    Song song, {
    required String fileName,
    String? localPath,
    int bytes = 0,
  }) async {
    final existing = await _readDownloadedIndex();
    final isContentUri =
        localPath != null && localPath.startsWith('content://');
    final updated = <Map<String, dynamic>>[
      {
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        if (song.album != null && song.album!.isNotEmpty) 'album': song.album,
        'image_url': song.imageUrl,
        'file_name': fileName,
        if (bytes > 0) 'bytes': bytes,
        if (isContentUri) 'content_uri': localPath,
        if (!isContentUri && localPath != null && localPath.isNotEmpty)
          'local_path': localPath,
      },
      ...existing.where(
        (e) =>
            e['file_name']?.toString().toLowerCase() != fileName.toLowerCase(),
      ),
    ];
    await _storage.write(
      key: _downloadsIndexKey,
      value: jsonEncode(updated),
    );
  }

  Future<(String, String?)> _saveBytesToDownloads({
    required List<int> bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/$fileName');
      await tempFile.writeAsBytes(bytes, flush: true);
      try {
        final result = await _channel.invokeMethod<dynamic>(
          'saveToDownloads',
          {
            'sourcePath': tempFile.path,
            'fileName': fileName,
            'mimeType': mimeType,
          },
        );
        if (result is Map) {
          final savedName = result['fileName']?.toString() ?? fileName;
          final savedUri = result['uri']?.toString();
          return (savedName, savedUri);
        }
        return (result?.toString() ?? fileName, null);
      } finally {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    }

    final downloadsDir = await getDownloadsDirectory();
    if (downloadsDir == null) {
      throw StateError('Downloads directory is unavailable on this platform.');
    }
    final target = await _uniqueFile(downloadsDir, fileName);
    await target.writeAsBytes(bytes, flush: true);
    return (target.uri.pathSegments.last, target.path);
  }

  Future<File> _uniqueFile(Directory dir, String fileName) async {
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    var candidate = File('${dir.path}/$fileName');
    var counter = 1;
    while (await candidate.exists()) {
      candidate = File('${dir.path}/$stem ($counter)$ext');
      counter++;
    }
    return candidate;
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'loopin_track';
    return cleaned.length > 100 ? cleaned.substring(0, 100).trim() : cleaned;
  }

  (String, String) _extensionAndMime({String? contentType, String? url}) {
    final ct = (contentType ?? '').toLowerCase();
    final lowerUrl = (url ?? '').toLowerCase();
    if (ct.contains('flac') || lowerUrl.contains('.flac')) {
      return ('flac', 'audio/flac');
    }
    if (ct.contains('mpeg') ||
        ct.contains('mp3') ||
        lowerUrl.contains('.mp3')) {
      return ('mp3', 'audio/mpeg');
    }
    if (ct.contains('webm') || lowerUrl.contains('.webm')) {
      return ('webm', 'audio/webm');
    }
    if (ct.contains('ogg') || lowerUrl.contains('.ogg')) {
      return ('ogg', 'audio/ogg');
    }
    return ('m4a', 'audio/mp4');
  }
}
