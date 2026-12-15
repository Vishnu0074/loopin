import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/song.dart';

/// Resolves a matching JioSaavn recording when the primary YouTube stream
/// provider cannot supply a playable URL.
///
/// This uses the documented saavn.bycomsolutions.com API host. It is an
/// unofficial provider; returned media URLs are short-lived and are never
/// persisted by this service.
class JioSaavnService {
  JioSaavnService({
    http.Client? client,
    Uri? baseUri,
  })  : _client = client ?? _sharedClient,
        _baseUri = baseUri ?? Uri.parse('https://saavn.bycomsolutions.com');

  static final http.Client _sharedClient = http.Client();

  final http.Client _client;
  final Uri _baseUri;

  static const Duration _requestTimeout = Duration(seconds: 8);
  static const int _searchLimit = 10;
  static const Duration _providerDnsCooldown = Duration(seconds: 45);
  DateTime? _providerUnavailableUntil;

  bool get isProviderCoolingDown {
    final until = _providerUnavailableUntil;
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    _providerUnavailableUntil = null;
    return false;
  }

  Future<String?> resolveStream(Song target) async {
    final unavailableUntil = _providerUnavailableUntil;
    if (unavailableUntil != null) {
      if (DateTime.now().isBefore(unavailableUntil)) return null;
      _providerUnavailableUntil = null;
    }

    try {
      return await _resolveStream(target);
    } catch (error) {
      final message = error.toString().toLowerCase();
      if (message.contains('failed host lookup') ||
          message.contains('socketexception') ||
          error is TimeoutException) {
        _providerUnavailableUntil =
            DateTime.now().add(_providerDnsCooldown);
      }
      rethrow;
    }
  }

  Future<String?> _resolveStream(Song target) async {
    final title = target.title.trim();
    final artist = target.artist.trim();
    if (title.isEmpty || artist.isEmpty) return null;

    final query = '$title $artist'.trim();
    final searchUri = _baseUri.resolve('/api/search/songs').replace(
      queryParameters: {
        'query': query,
        'limit': _searchLimit.toString(),
      },
    );

    final response = await _client
        .get(
          searchUri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'Loopin/1.0.0',
          },
        )
        .timeout(_requestTimeout);

    if (response.statusCode != 200) {
      throw StateError(
        'JioSaavn search returned HTTP ${response.statusCode}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    final results = _extractResults(decoded);
    if (results.isEmpty) return null;

    final match = _bestMatch(target, results);
    if (match == null) return null;

    var streamUrl = _extractStreamUrl(match);
    if (streamUrl != null) return streamUrl;

    final id = match['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;

    final detailsUri = _baseUri.resolve(
      '/api/songs/${Uri.encodeComponent(id)}',
    );
    final detailsResponse = await _client
        .get(
          detailsUri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'Loopin/1.0.0',
          },
        )
        .timeout(_requestTimeout);

    if (detailsResponse.statusCode != 200) return null;
    final detailsDecoded = jsonDecode(detailsResponse.body);
    if (detailsDecoded is! Map) return null;
    final detailSong = _extractSong(detailsDecoded);
    if (detailSong == null) return null;

    streamUrl = _extractStreamUrl(detailSong);
    return streamUrl;
  }

  List<Map<String, dynamic>> _extractResults(Map decoded) {
    dynamic data = decoded['data'];
    if (data is Map) data = data['results'];
    if (data is! List && decoded['results'] is List) {
      data = decoded['results'];
    }
    if (data is! List) return const [];

    return data
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Map<String, dynamic>? _extractSong(Map decoded) {
    dynamic data = decoded['data'];
    if (data is List && data.isNotEmpty && data.first is Map) {
      data = data.first;
    }
    if (data is Map && data['results'] is List) {
      final results = data['results'] as List;
      if (results.isNotEmpty && results.first is Map) {
        data = results.first;
      }
    }
    if (data is Map && data['song'] is Map) data = data['song'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return null;
  }

  Map<String, dynamic>? _bestMatch(
    Song target,
    List<Map<String, dynamic>> candidates,
  ) {
    final targetTitle = _normalize(target.title);
    final targetArtists = _artistNames(target.artist);
    if (targetTitle.isEmpty || targetArtists.isEmpty) return null;

    Map<String, dynamic>? best;
    var bestScore = 0;

    for (final candidate in candidates) {
      final candidateTitle = _normalize(
        candidate['name']?.toString() ??
            candidate['title']?.toString() ??
            '',
      );
      if (candidateTitle.isEmpty) continue;

      final candidateArtists = _artistNamesFromResult(candidate);
      if (candidateArtists.isEmpty) continue;

      final artistMatch = targetArtists.any(
        (targetArtist) => candidateArtists.any(
          (candidateArtist) =>
              targetArtist == candidateArtist ||
              (targetArtist.length >= 4 &&
                  candidateArtist.contains(targetArtist)) ||
              (candidateArtist.length >= 4 &&
                  targetArtist.contains(candidateArtist)),
        ),
      );
      if (!artistMatch) continue;

      final titleScore = _titleScore(targetTitle, candidateTitle);
      if (titleScore == 0) continue;

      final targetDuration = target.durationSeconds;
      final candidateDuration = _durationSeconds(candidate['duration']);
      var durationScore = 0;
      if (targetDuration != null && candidateDuration != null) {
        final difference = (targetDuration - candidateDuration).abs();
        final tolerance = (targetDuration * 0.06).round().clamp(8, 15);
        if (difference > tolerance) continue;
        durationScore = difference <= 3 ? 25 : 15;
      } else {
        durationScore = 5;
      }

      var score = titleScore + durationScore + 30;
      final targetIsrc = (target.isrc ?? '').trim().toLowerCase();
      final candidateIsrc = (
        candidate['isrc'] ??
        (candidate['more_info'] is Map
            ? (candidate['more_info'] as Map)['isrc']
            : null)
      )
          ?.toString()
          .trim()
          .toLowerCase();
      if (targetIsrc.isNotEmpty &&
          candidateIsrc != null &&
          candidateIsrc == targetIsrc) {
        score += 100;
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    // Require a strong title match, a matching credited artist and a
    // compatible duration whenever both providers supply one.
    return bestScore >= 75 ? best : null;
  }

  int _titleScore(String target, String candidate) {
    if (target == candidate) return 60;
    if (target.length >= 4 &&
        candidate.length >= 4 &&
        (target.contains(candidate) || candidate.contains(target))) {
      final shorter = target.length < candidate.length
          ? target.length
          : candidate.length;
      final longer = target.length > candidate.length
          ? target.length
          : candidate.length;
      if (shorter / longer >= 0.8) return 45;
    }

    final targetWords = target.split(' ').where((word) => word.isNotEmpty).toSet();
    final candidateWords =
        candidate.split(' ').where((word) => word.isNotEmpty).toSet();
    if (targetWords.isEmpty || candidateWords.isEmpty) return 0;
    final overlap = targetWords.intersection(candidateWords).length;
    final ratio = overlap / targetWords.length;
    return ratio >= 0.85 ? 45 : 0;
  }

  Set<String> _artistNamesFromResult(Map<String, dynamic> result) {
    final names = <String>[];
    final artists = result['artists'];
    if (artists is Map && artists['primary'] is List) {
      for (final artist in artists['primary'] as List) {
        if (artist is Map) {
          names.add(artist['name']?.toString() ?? '');
        }
      }
    }

    for (final key in ['primary_artists', 'featured_artists']) {
      final values = result[key];
      if (values is List) {
        for (final artist in values) {
          if (artist is Map) {
            names.add(artist['name']?.toString() ?? '');
          } else if (artist is String) {
            names.add(artist);
          }
        }
      }
    }

    if (names.isEmpty) {
      names.add(
        result['artist']?.toString() ??
            result['music']?.toString() ??
            result['subtitle']?.toString() ??
            '',
      );
    }
    return _artistNames(names.join(' | '));
  }

  Set<String> _artistNames(String value) {
    final separated = value.replaceAll(
      RegExp(r'\b(feat\.?|featuring|with|and)\b', caseSensitive: false),
      '|',
    );
    return separated
        .split(RegExp(r'[,|/&+]'))
        .map(_normalize)
        .where((name) => name.length > 1)
        .toSet();
  }

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  int? _durationSeconds(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  String? _extractStreamUrl(Map<String, dynamic> song) {
    final raw = song['downloadUrl'] ??
        song['download_url'] ??
        song['download_url_list'];
    final candidates = <Map<String, dynamic>>[];

    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          candidates.add(Map<String, dynamic>.from(item));
        } else if (item is String) {
          candidates.add({'url': item, 'quality': '0'});
        }
      }
    } else if (raw is String) {
      candidates.add({'url': raw, 'quality': '0'});
    }

    candidates.sort((a, b) => _qualityValue(b).compareTo(_qualityValue(a)));
    for (final item in candidates) {
      final url = item['url']?.toString().trim() ?? '';
      final uri = Uri.tryParse(url);
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty) {
        return url;
      }
    }

    for (final key in ['mediaUrl', 'media_url', 'streamUrl', 'stream_url']) {
      final url = song[key]?.toString().trim() ?? '';
      final uri = Uri.tryParse(url);
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty) {
        return url;
      }
    }
    return null;
  }

  int _qualityValue(Map<String, dynamic> item) {
    final quality = item['quality']?.toString() ?? '';
    final match = RegExp(r'(\d{2,3})\s*kbps', caseSensitive: false)
        .firstMatch(quality);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }
}
