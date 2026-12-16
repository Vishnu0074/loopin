import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/song.dart';
import 'debug_log_service.dart';
import 'playback_cache_plan.dart';

final _cacheLog = LoopinDebugLogService.instance;

class _AbortCache implements Exception {
  const _AbortCache();
}

class _CacheEntry {
  final String songId;
  final String fileName;
  final int bytes;

  const _CacheEntry({
    required this.songId,
    required this.fileName,
    required this.bytes,
  });

  Map<String, dynamic> toJson() => {
    'id': songId,
    'file': fileName,
    'bytes': bytes,
  };

  static _CacheEntry? fromJson(Map<String, dynamic> json) {
    final songId = json['id']?.toString() ?? '';
    final fileName = json['file']?.toString() ?? '';
    final bytes = json['bytes'];
    if (songId.isEmpty || fileName.isEmpty || bytes is! num) return null;
    return _CacheEntry(
      songId: songId,
      fileName: fileName,
      bytes: bytes.toInt(),
    );
  }
}

/// Downloads upcoming tracks onto disk so playback can continue offline.
class PlaybackCacheService {
  static const _minBytes = 48 * 1024;
  static const _maxBytes = 32 * 1024 * 1024;

  Directory? _directory;
  Future<void>? _ready;
  final Map<String, _CacheEntry> _entries = {};
  int _token = 0;
  http.Client? _client;
  Future<PlaybackCacheRun> _chain = Future.value(PlaybackCacheRun.completed);

  Future<void> ensureReady() {
    return _ready ??= _load();
  }

  String? readyPath(String songId) {
    final directory = _directory;
    final entry = _entries[songId];
    if (directory == null || entry == null) return null;
    final file = File('${directory.path}/${entry.fileName}');
    if (!file.existsSync()) return null;
    final length = file.lengthSync();
    if (length < _minBytes) return null;
    return file.path;
  }

  Future<PlaybackCacheRun> prefetch({
    required List<Song> songs,
    required Set<String> pinnedIds,
    required Future<String?> Function(Song song) refreshUrl,
    required void Function(Song song, String path) onReady,
  }) {
    final token = ++_token;
    _abortClient();
    final run = _chain
        .catchError((Object _) => PlaybackCacheRun.aborted)
        .then((_) {
          if (token != _token) return Future.value(PlaybackCacheRun.aborted);
          return _downloadAll(
            token: token,
            songs: songs,
            pinnedIds: pinnedIds,
            refreshUrl: refreshUrl,
            onReady: onReady,
          );
        });
    _chain = run.catchError((Object _) => PlaybackCacheRun.aborted);
    return run;
  }

  void dispose() {
    _token++;
    _abortClient();
  }

  Future<void> _load() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory('${support.path}/playback_cache');
    await directory.create(recursive: true);
    await for (final entity in directory.list()) {
      if (entity is File && entity.path.endsWith('.partial')) {
        await entity.delete();
      }
    }
    final manifest = File('${directory.path}/manifest.json');
    if (await manifest.exists()) {
      try {
        final decoded = jsonDecode(await manifest.readAsString());
        final entries = decoded is Map ? decoded['entries'] : null;
        if (entries is List) {
          for (final item in entries.whereType<Map>()) {
            final entry = _CacheEntry.fromJson(Map<String, dynamic>.from(item));
            if (entry == null) continue;
            final file = File('${directory.path}/${entry.fileName}');
            if (await file.exists() && await file.length() >= _minBytes) {
              _entries[entry.songId] = entry;
            }
          }
        }
      } catch (error) {
        _cacheLog.warning('AUDIO playback cache manifest ignored: $error');
      }
    }
    _directory = directory;
  }

  Future<PlaybackCacheRun> _downloadAll({
    required int token,
    required List<Song> songs,
    required Set<String> pinnedIds,
    required Future<String?> Function(Song song) refreshUrl,
    required void Function(Song song, String path) onReady,
  }) async {
    await ensureReady();
    var incomplete = false;
    for (final song in songs) {
      if (token != _token) return PlaybackCacheRun.aborted;
      final existing = readyPath(song.id);
      if (existing != null) {
        onReady(song, existing);
        continue;
      }
      try {
        final path = await _downloadSong(
          token: token,
          song: song,
          refreshUrl: refreshUrl,
        );
        if (token != _token) return PlaybackCacheRun.aborted;
        if (path == null) {
          incomplete = true;
          continue;
        }
        onReady(song, path);
      } on _AbortCache {
        return PlaybackCacheRun.aborted;
      } catch (error) {
        incomplete = true;
        _cacheLog.warning('AUDIO cache failed for ${song.id}: $error');
      }
    }
    if (token != _token) return PlaybackCacheRun.aborted;
    await _evictUnpinned(pinnedIds);
    return incomplete
        ? PlaybackCacheRun.incomplete
        : PlaybackCacheRun.completed;
  }

  Future<String?> _downloadSong({
    required int token,
    required Song song,
    required Future<String?> Function(Song song) refreshUrl,
  }) async {
    final directory = _directory;
    if (directory == null) return null;
    var url = _httpUrl(song.mediaUrl);
    if (url == null) {
      url = _httpUrl(await refreshUrl(song));
    }
    if (url == null) return null;

    final first = await _writeUrl(token: token, song: song, url: url);
    if (first != null || token != _token) return first;
    final refreshed = _httpUrl(await refreshUrl(song));
    if (refreshed == null || refreshed == url) return null;
    return _writeUrl(token: token, song: song, url: refreshed);
  }

  Future<String?> _writeUrl({
    required int token,
    required Song song,
    required String url,
  }) async {
    final directory = _directory;
    if (directory == null) return null;
    final fileName = cacheFileNameFor(song.id);
    final partial = File('${directory.path}/$fileName.partial');
    final target = File('${directory.path}/$fileName');
    final client = http.Client();
    _client = client;
    IOSink? sink;
    var committed = false;
    try {
      if (token != _token) throw const _AbortCache();
      final request = http.Request('GET', Uri.parse(url));
      request.headers['User-Agent'] = 'Mozilla/5.0';
      request.followRedirects = true;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (token != _token) throw const _AbortCache();
      final type = response.headers['content-type']?.toLowerCase() ?? '';
      if (response.statusCode != 200 ||
          type.contains('text/') ||
          type.contains('json') ||
          type.contains('html')) {
        await response.stream.drain<void>();
        _cacheLog.warning(
          'AUDIO cache skipped ${song.id}: HTTP ${response.statusCode}',
        );
        return null;
      }
      sink = partial.openWrite();
      var total = 0;
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 25),
      )) {
        if (token != _token) throw const _AbortCache();
        total += chunk.length;
        if (total > _maxBytes) {
          _cacheLog.warning('AUDIO cache skipped ${song.id}: file too large');
          return null;
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (total < _minBytes) {
        _cacheLog.warning('AUDIO cache skipped ${song.id}: response too small');
        return null;
      }
      if (token != _token) throw const _AbortCache();
      if (await target.exists()) await target.delete();
      await partial.rename(target.path);
      committed = true;
      _entries[song.id] = _CacheEntry(
        songId: song.id,
        fileName: fileName,
        bytes: total,
      );
      await _writeManifest();
      _cacheLog.info('AUDIO cached ${song.id} (${song.title})');
      return target.path;
    } on _AbortCache {
      rethrow;
    } catch (error) {
      if (token != _token) throw const _AbortCache();
      _cacheLog.warning('AUDIO cache failed for ${song.id}: $error');
      return null;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      if (!committed) {
        try {
          if (await partial.exists()) await partial.delete();
        } catch (_) {}
      }
      client.close();
      if (identical(_client, client)) _client = null;
    }
  }

  Future<void> _evictUnpinned(Set<String> pinnedIds) async {
    final directory = _directory;
    if (directory == null) return;
    final removed = <String>[];
    for (final entry in _entries.values.toList()) {
      if (pinnedIds.contains(entry.songId)) continue;
      final file = File('${directory.path}/${entry.fileName}');
      if (await file.exists()) await file.delete();
      removed.add(entry.songId);
    }
    if (removed.isEmpty) return;
    for (final songId in removed) {
      _entries.remove(songId);
    }
    await _writeManifest();
  }

  Future<void> _writeManifest() async {
    final directory = _directory;
    if (directory == null) return;
    final manifest = File('${directory.path}/manifest.json');
    final temp = File('${directory.path}/manifest.json.tmp');
    await temp.writeAsString(
      jsonEncode({
        'version': 1,
        'entries': _entries.values.map((entry) => entry.toJson()).toList(),
      }),
    );
    if (await manifest.exists()) await manifest.delete();
    await temp.rename(manifest.path);
  }

  Future<int> cachedBytes() async {
    await ensureReady();
    final directory = _directory;
    if (directory == null || !await directory.exists()) return 0;
    var total = 0;
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    } catch (_) {}
    return total;
  }

  Future<void> clearAll() async {
    _token++;
    _abortClient();
    await ensureReady();
    _entries.clear();
    final directory = _directory;
    if (directory != null && await directory.exists()) {
      try {
        await for (final entity in directory.list(followLinks: false)) {
          if (entity is File) {
            await entity.delete();
          }
        }
      } catch (_) {}
    }
  }

  void _abortClient() {
    final client = _client;
    _client = null;
    client?.close();
  }

  String? _httpUrl(String? value) {
    final url = value?.trim() ?? '';
    if (url.startsWith('https://') || url.startsWith('http://')) return url;
    return null;
  }
}
