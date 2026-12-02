import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../data/fallback_music_quotes.dart';
import '../models/music_quote.dart';
import 'app_storage.dart';

class MusicQuoteService {
  static final MusicQuoteService _instance = MusicQuoteService._();
  factory MusicQuoteService() => _instance;
  MusicQuoteService._();

  static const _cacheKey = 'loopin_music_quotes_cache';
  static const _fetchedAtKey = 'loopin_music_quotes_fetched_at';
  static const _refreshInterval = Duration(hours: 24);
  static const _musicKeywords = [
    'music',
    'song',
    'sing',
    'melody',
    'rhythm',
    'harmony',
    'sound',
    'tune',
    'instrument',
    'note',
    'dance',
    'voice',
  ];

  final _storage = AppStorage();
  List<MusicQuote>? _memoryCache;

  /// Returns an immediate quote from memory/fallback without waiting on network.
  MusicQuote fallbackQuote() {
    final pool = (_memoryCache != null && _memoryCache!.isNotEmpty)
        ? _memoryCache!
        : FallbackMusicQuotes.quotes;
    final daySeed = DateTime.now().day + DateTime.now().month * 31;
    return pool[daySeed % pool.length];
  }

  Future<List<MusicQuote>> availableQuotes() async {
    if (_memoryCache != null && _memoryCache!.isNotEmpty) {
      return _memoryCache!;
    }
    final cached = await _readCachedQuotes();
    if (cached.isNotEmpty) {
      _memoryCache = cached;
      return cached;
    }
    return FallbackMusicQuotes.quotes;
  }

  Future<MusicQuote> loadQuote() async {
    final cached = await _readCachedQuotes();
    if (cached.isNotEmpty) {
      _memoryCache = cached;
    }

    final shouldRefresh = await _shouldRefreshCache();
    if (shouldRefresh) {
      final fetched = await _fetchFromZenQuotes();
      if (fetched.isNotEmpty) {
        _memoryCache = fetched;
        await _saveCache(fetched);
      }
    }

    final pool = (_memoryCache != null && _memoryCache!.isNotEmpty)
        ? _memoryCache!
        : FallbackMusicQuotes.quotes;
    return pool[Random().nextInt(pool.length)];
  }

  Future<bool> _shouldRefreshCache() async {
    try {
      final raw = await _storage.read(key: _fetchedAtKey);
      if (raw == null || raw.isEmpty) return true;
      final fetchedAt = DateTime.tryParse(raw);
      if (fetchedAt == null) return true;
      return DateTime.now().difference(fetchedAt) >= _refreshInterval;
    } catch (_) {
      return true;
    }
  }

  Future<List<MusicQuote>> _readCachedQuotes() async {
    try {
      final raw = await _storage.read(key: _cacheKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => MusicQuote.fromJson(Map<String, dynamic>.from(item)))
          .where(_isValidMusicQuote)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveCache(List<MusicQuote> quotes) async {
    try {
      await _storage.write(
        key: _cacheKey,
        value: jsonEncode(quotes.map((q) => q.toJson()).toList()),
      );
      await _storage.write(
        key: _fetchedAtKey,
        value: DateTime.now().toIso8601String(),
      );
    } catch (_) {}
  }

  Future<List<MusicQuote>> _fetchFromZenQuotes() async {
    try {
      final uri = Uri.https('zenquotes.io', '/api/quotes/', {'keyword': 'music'});
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => MusicQuote.fromJson(Map<String, dynamic>.from(item)))
          .where(_isValidMusicQuote)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  bool _isValidMusicQuote(MusicQuote item) {
    final text = item.quote.trim();
    if (text.length < 12 || text.length > 220) return false;
    final lower = text.toLowerCase();
    if (lower.contains('zenquotes.io') || lower.contains('too many requests')) {
      return false;
    }
    return _musicKeywords.any(lower.contains);
  }
}
