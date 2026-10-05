import 'dart:convert';
import 'dart:io';

import '../models/song.dart';

class MonochromeApi {
  static const _baseUrl = 'https://tracks.monochrome.st';

  Future<List<Song>> search(String query) async {
    final uri = Uri.parse(_baseUrl).replace(
      path: '/search/tracks',
      queryParameters: {'q': query},
    );

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 15));

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Monochrome API returned HTTP ${response.statusCode}',
          uri: uri,
        );
      }

      final body = await response.transform(const Utf8Decoder()).join();
      final decoded = jsonDecode(body);
      final records = _records(decoded);

      final songs = records
          .map(_songFromRecord)
          .whereType<Song>()
          .where(_isPlayable)
          .toList(growable: false);

      final seen = <String>{};
      return songs.where((song) => seen.add(song.id)).toList(growable: false);
    } finally {
      client.close(force: true);
    }
  }

  List<Map<String, dynamic>> _records(dynamic value) {
    if (value is List) {
      return value.whereType<Map>().map(_map).toList();
    }

    if (value is Map) {
      for (final key in const ['tracks', 'results', 'data', 'items', 'songs']) {
        final child = value[key];
        if (child is List) {
          return child.whereType<Map>().map(_map).toList();
        }
        if (child is Map) {
          final nested = _records(child);
          if (nested.isNotEmpty) return nested;
        }
      }
    }

    return const [];
  }

  Map<String, dynamic> _map(Map value) => Map<String, dynamic>.from(value);

  Song? _songFromRecord(Map<String, dynamic> item) {
    final nestedTrack = _asMap(item['track']);
    final nested = <String, dynamic>{
      ...?nestedTrack,
      ...item,
    };

    final id = _string(nested, const [
      'id', 'trackId', 'track_id', 'tidalId', 'tidal_id'
    ]);
    final title = _string(nested, const [
      'title', 'name', 'trackName', 'track_name'
    ]);
    final artist = _artist(nested);
    final album = _album(nested);
    final imageUrl = _string(nested, const [
      'imageUrl',
      'image_url',
      'coverUrl',
      'cover_url',
      'artworkUrl',
      'artwork_url',
      'cover',
      'image',
      'thumbnail',
      'artwork',
    ]);
    final mediaUrl = _string(nested, const [
      'streamUrl',
      'stream_url',
      'audioUrl',
      'audio_url',
      'mediaUrl',
      'media_url',
      'downloadUrl',
      'download_url',
      'url',
      'sourceUrl',
      'source_url',
      'playbackUrl',
      'playback_url',
      'stream',
      'audio',
    ]);

    if (title.isEmpty || mediaUrl.isEmpty) return null;

    return Song(
      id: id.isEmpty ? '$title-$artist-$mediaUrl' : id,
      title: title,
      artist: artist.isEmpty ? 'Unknown Artist' : artist,
      album: album.isEmpty ? 'Loopin' : album,
      imageUrl: imageUrl,
      mediaUrl: mediaUrl,
    );
  }

  bool _isPlayable(Song song) {
    final uri = Uri.tryParse(song.mediaUrl);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  String _artist(Map<String, dynamic> item) {
    final direct = _string(
      item,
      const ['artist', 'artistName', 'artist_name', 'artists', 'artistNames', 'artist_names'],
    );
    if (direct.isNotEmpty) return direct;

    final artists = item['artists'] ?? item['artistNames'] ?? item['artist_names'];
    if (artists is List && artists.isNotEmpty) {
      return artists.map((artist) {
        if (artist is Map) {
          return (artist['name'] ?? artist['title'] ?? '').toString();
        }
        return artist.toString();
      }).where((value) => value.isNotEmpty).join(', ');
    }

    if (artists is Map) {
      return (artists['name'] ?? artists['title'] ?? '').toString();
    }

    return '';
  }

  String _album(Map<String, dynamic> item) {
    final direct = _string(
      item,
      const ['album', 'albumName', 'album_name', 'collectionName'],
    );
    if (direct.isNotEmpty) return direct;

    final album = item['album'];
    if (album is Map) {
      return (album['name'] ?? album['title'] ?? '').toString();
    }

    return '';
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  String _string(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final value = item[key];
      if (value == null) continue;

      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }

      if (value is Map) {
        final nested = Map<String, dynamic>.from(value);
        for (final nestedKey in const ['url', 'href', 'src', 'value']) {
          final nestedValue = nested[nestedKey];
          if (nestedValue is String && nestedValue.trim().isNotEmpty) {
            return nestedValue.trim();
          }
        }
      }
    }
    return '';
  }
}
