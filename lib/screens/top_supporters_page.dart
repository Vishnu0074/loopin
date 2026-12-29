import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../services/app_storage.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';

class SupporterEntry {
  final int? position;
  final String name;
  final String badge;
  final String note;

  const SupporterEntry({
    this.position,
    required this.name,
    this.badge = '',
    this.note = '',
  });

  factory SupporterEntry.fromJson(Map<String, dynamic> json) {
    final rawPos = json['position'] ?? json['rank'];
    final pos = rawPos is num
        ? rawPos.toInt()
        : int.tryParse(rawPos?.toString().trim() ?? '');
    return SupporterEntry(
      position: pos,
      name: json['name']?.toString().trim() ?? '',
      badge: json['badge']?.toString().trim() ?? '',
      note: json['note']?.toString().trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    if (position != null) 'position': position,
    'name': name,
    if (badge.isNotEmpty) 'badge': badge,
    if (note.isNotEmpty) 'note': note,
  };
}

class TopSupportersPage extends StatefulWidget {
  const TopSupportersPage({super.key});

  @override
  State<TopSupportersPage> createState() => _TopSupportersPageState();
}

class _TopSupportersPageState extends State<TopSupportersPage> {
  static const _contributorsUrl = String.fromEnvironment(
    'LOOPIN_CONTRIBUTORS_URL',
    defaultValue:
        'https://raw.githubusercontent.com/Vishnu0074/loopin/main/services/contributors/contributors.json',
  );
  static const _cacheKey = 'loopin_top_supporters_v1';
  final _storage = AppStorage();

  List<SupporterEntry> _supporters = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = _supporters.isEmpty;
        _error = null;
      });
    }
    try {
      final cachedRaw = await _storage.read(key: _cacheKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty && _supporters.isEmpty) {
        final parsed = _parseList(jsonDecode(cachedRaw));
        if (mounted && parsed.isNotEmpty) {
          setState(() {
            _supporters = parsed;
            _loading = false;
          });
        }
      }
    } catch (_) {}

    if (_supporters.isEmpty) {
      try {
        final assetRaw = await rootBundle.loadString(
          'services/contributors/contributors.json',
        );
        final parsed = _parseList(jsonDecode(assetRaw));
        if (mounted && parsed.isNotEmpty) {
          setState(() {
            _supporters = parsed;
            _loading = false;
          });
        }
      } catch (_) {}
    }

    try {
      final response = await http
          .get(Uri.parse(_contributorsUrl))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final parsed = _parseList(jsonDecode(response.body));
        await _storage.write(
          key: _cacheKey,
          value: jsonEncode(parsed.map((e) => e.toJson()).toList()),
        );
        if (!mounted) return;
        setState(() {
          _supporters = parsed;
          _loading = false;
          _error = null;
        });
        return;
      }
      throw Exception('HTTP ${response.statusCode}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_supporters.isEmpty) _error = 'Could not load supporters right now.';
      });
    }
  }

  List<SupporterEntry> _parseList(dynamic decoded) {
    final rawList = decoded is Map
        ? (decoded['supporters'] ?? decoded['contributors'] ?? const []) as List
        : (decoded is List ? decoded : const []);
    final items = rawList
        .whereType<Map>()
        .map((e) => SupporterEntry.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.name.isNotEmpty)
        .toList();
    items.sort((a, b) {
      final pa = a.position ?? 1 << 30;
      final pb = b.position ?? 1 << 30;
      return pa.compareTo(pb);
    });
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: const Text(
          'Top supporters',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: _loading && _supporters.isEmpty
              ? Center(
                  child: CircularProgressIndicator(color: palette.accent),
                )
              : RefreshIndicator(
                  color: palette.accent,
                  onRefresh: _load,
                  child: _supporters.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(32),
                          children: [
                            const SizedBox(height: 80),
                            Icon(
                              Icons.favorite_outline_rounded,
                              size: 48,
                              color: palette.accent,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _error ?? 'No supporters listed yet.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                          itemCount: _supporters.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) =>
                              _supporterCard(palette, _supporters[index], index),
                        ),
                ),
        ),
      ),
    );
  }

  Widget _supporterCard(
    AppPalette palette,
    SupporterEntry item,
    int index,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: palette.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: palette.divider),
    ),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            '#${item.position ?? (index + 1)}',
            style: TextStyle(
              color: palette.accent,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (item.badge.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: palette.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        item.badge,
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (item.note.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  item.note,
                  style: TextStyle(color: palette.muted, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
