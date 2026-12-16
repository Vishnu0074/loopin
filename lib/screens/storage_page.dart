import 'package:flutter/material.dart';

import '../services/local_data_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';

class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  final _localData = LocalDataService();
  StorageUsageSummary? _summary;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _loadUsage();
  }

  Future<void> _loadUsage() async {
    if (mounted) setState(() => _loading = true);
    try {
      final summary = await _localData.getStorageUsage();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmAndClear({
    required String title,
    required String message,
    required Future<void> Function() action,
    required String doneMessage,
  }) async {
    if (_clearing) return;
    final palette = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _clearing = true);
    try {
      await action();
      await _loadUsage();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(doneMessage)));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final summary = _summary;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: const Text(
          'Storage & local data',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh storage usage',
            onPressed: _loading || _clearing ? null : _loadUsage,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: _loading && summary == null
              ? Center(
                  child: CircularProgressIndicator(color: palette.accent),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                  children: [
                    _totalCard(palette, summary),
                    const SizedBox(height: 24),
                    _sectionLabel(palette, 'OCCUPIED SPACE'),
                    _card(
                      palette,
                      children: [
                        _storageRow(
                          palette,
                          icon: Icons.download_done_rounded,
                          title: 'Loopin downloads',
                          subtitle:
                              '${summary?.downloadedSongsCount ?? 0} downloaded songs',
                          bytes: summary?.downloadedSongsBytes ?? 0,
                          onClear:
                              _clearing ||
                                  (summary?.downloadedSongsBytes ?? 0) == 0
                              ? null
                              : () => _confirmAndClear(
                                  title: 'Clear Loopin downloads index?',
                                  message:
                                      'This clears the Loopin downloads list from app storage. Saved audio files in your Downloads folder remain on your device.',
                                  action: _localData.clearDownloadedSongsData,
                                  doneMessage:
                                      'Loopin downloads index cleared.',
                                ),
                        ),
                        _divider(palette),
                        _storageRow(
                          palette,
                          icon: Icons.music_note_rounded,
                          title: 'Audio playback cache',
                          subtitle: 'Offline cached song files',
                          bytes: summary?.audioCacheBytes ?? 0,
                          onClear:
                              _clearing || (summary?.audioCacheBytes ?? 0) == 0
                              ? null
                              : () => _confirmAndClear(
                                  title: 'Clear audio cache?',
                                  message:
                                      'This removes offline cached audio files. You can re-cache tracks by playing them again.',
                                  action: _localData.clearAudioCache,
                                  doneMessage: 'Audio playback cache cleared.',
                                ),
                        ),
                        _divider(palette),
                        _storageRow(
                          palette,
                          icon: Icons.favorite_border_rounded,
                          title: 'Liked songs & playlists',
                          subtitle:
                              '${summary?.likedCount ?? 0} liked · ${summary?.playlistCount ?? 0} playlists',
                          bytes: summary?.libraryBytes ?? 0,
                          onClear:
                              _clearing || (summary?.libraryBytes ?? 0) == 0
                              ? null
                              : () => _confirmAndClear(
                                  title: 'Clear liked songs & playlists?',
                                  message:
                                      'This deletes your locally saved liked songs and playlists.',
                                  action: _localData.clearLibraryData,
                                  doneMessage:
                                      'Local liked songs and playlists cleared.',
                                ),
                        ),
                        _divider(palette),
                        _storageRow(
                          palette,
                          icon: Icons.history_rounded,
                          title: 'Listening history',
                          subtitle:
                              '${summary?.historyCount ?? 0} / ${LocalDataService.maxHistoryItems} recent songs',
                          bytes: summary?.historyBytes ?? 0,
                          onClear:
                              _clearing || (summary?.historyBytes ?? 0) == 0
                              ? null
                              : () => _confirmAndClear(
                                  title: 'Clear listening history?',
                                  message:
                                      'This removes your locally stored 30-song listening history.',
                                  action: _localData.clearHistoryData,
                                  doneMessage: 'Listening history cleared.',
                                ),
                        ),
                        _divider(palette),
                        _storageRow(
                          palette,
                          icon: Icons.home_outlined,
                          title: 'Home & stats cache',
                          subtitle:
                              'Cached stats, preferences & search history',
                          bytes: summary?.homeAndStatsBytes ?? 0,
                          onClear:
                              _clearing ||
                                  (summary?.homeAndStatsBytes ?? 0) == 0
                              ? null
                              : () => _confirmAndClear(
                                  title: 'Clear home & stats cache?',
                                  message:
                                      'This clears cached homepage stats, preferences, and search history.',
                                  action: _localData.clearHomeAndStatsData,
                                  doneMessage: 'Home and stats cache cleared.',
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed:
                            _clearing || (summary?.totalBytes ?? 0) == 0
                            ? null
                            : () => _confirmAndClear(
                                title: 'Clear all local data?',
                                message:
                                    'This permanently clears cached audio, downloads index, liked songs, playlists, listening history, and homepage cache from this device.',
                                action: _localData.clearAllData,
                                doneMessage: 'All local storage data cleared.',
                              ),
                        icon: _clearing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.delete_sweep_rounded),
                        label: const Text(
                          'Clear all data',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _totalCard(AppPalette palette, StorageUsageSummary? summary) =>
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: palette.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.storage_rounded,
                color: palette.accent,
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total occupied space',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    LocalDataService.formatBytes(summary?.totalBytes ?? 0),
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _sectionLabel(AppPalette palette, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text,
      style: TextStyle(
        color: palette.accent,
        fontSize: 10.5,
        letterSpacing: 1.6,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _card(AppPalette palette, {required List<Widget> children}) =>
      Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );

  Widget _divider(AppPalette palette) => Divider(
    height: 1,
    thickness: 1,
    indent: 68,
    color: palette.divider,
  );

  Widget _storageRow(
    AppPalette palette, {
    required IconData icon,
    required String title,
    required String subtitle,
    required int bytes,
    required VoidCallback? onClear,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 19, color: palette.accent),
    ),
    title: Text(
      title,
      style: TextStyle(
        color: palette.text,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      subtitle,
      style: TextStyle(color: palette.muted, fontSize: 12),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          LocalDataService.formatBytes(bytes),
          style: TextStyle(
            color: palette.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: onClear,
          style: TextButton.styleFrom(
            foregroundColor: palette.accent,
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: const Text('Clear'),
        ),
      ],
    ),
  );
}
