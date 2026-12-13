import 'dart:convert';

import 'package:http/http.dart' as http;

class ArtistSearchResult {
  final String name;
  final String? subtitle;
  final String? imageUrl;

  const ArtistSearchResult({
    required this.name,
    this.subtitle,
    this.imageUrl,
  });
}

class ArtistSearchService {
  static const Duration _timeout = Duration(seconds: 6);

  /// Searches global music artists using public APIs (Deezer, with iTunes fallback).
  static Future<List<ArtistSearchResult>> searchArtists(
    String query, {
    int limit = 10,
  }) async {
    final clean = query.trim();
    if (clean.length < 2) return const [];

    final deezer = await _searchDeezer(clean, limit: limit);
    if (deezer.isNotEmpty) return deezer;

    return _searchItunes(clean, limit: limit);
  }

  static Future<List<ArtistSearchResult>> _searchDeezer(
    String query, {
    required int limit,
  }) async {
    try {
      final uri = Uri.https('api.deezer.com', '/search/artist', {
        'q': query,
        'limit': '$limit',
      });
      final response = await http.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final data = decoded['data'];
      if (data is! List) return const [];

      final seen = <String>{};
      final results = <ArtistSearchResult>[];
      for (final item in data) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString().trim();
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        final fans = (item['nb_fan'] as num?)?.toInt();
        final image = (item['picture_medium'] ?? item['picture'] ?? '')
            .toString()
            .trim();
        results.add(
          ArtistSearchResult(
            name: name,
            subtitle: fans != null && fans > 0 ? '${_formatCount(fans)} fans' : null,
            imageUrl: image.isEmpty ? null : image,
          ),
        );
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<ArtistSearchResult>> _searchItunes(
    String query, {
    required int limit,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'entity': 'musicArtist',
        'limit': '$limit',
      });
      final response = await http.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final items = decoded['results'];
      if (items is! List) return const [];

      final seen = <String>{};
      final results = <ArtistSearchResult>[];
      for (final item in items) {
        if (item is! Map) continue;
        final name = (item['artistName'] ?? '').toString().trim();
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        final genre = (item['primaryGenreName'] ?? '').toString().trim();
        results.add(
          ArtistSearchResult(
            name: name,
            subtitle: genre.isEmpty ? null : genre,
          ),
        );
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  static String _formatCount(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return '$value';
  }
}
