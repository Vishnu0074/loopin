import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/library_bloc.dart';

import '../services/device_storage_service.dart';
import '../services/local_music_store.dart';
import 'downloaded_songs_page.dart';
import '../theme/app_theme.dart';

class ManageStoragePage extends StatefulWidget {
  const ManageStoragePage({super.key});

  @override
  State<ManageStoragePage> createState() => _ManageStoragePageState();
}

class _ManageStoragePageState extends State<ManageStoragePage> {
  final _store = LocalMusicStore();
  final _deviceStorage = DeviceStorageService();
  Map<String, int> _localBytes = const {};
  int _downloadBytes = 0;
  int _downloadCount = 0;
  bool _loading = true;
  bool _busy = false;

  int get _metadataTotal =>
      _localBytes.values.fold<int>(0, (total, value) => total + value);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final local = await _store.storageBreakdown();
      final downloads = await _deviceStorage.downloadUsage();
      if (!mounted) return;
      setState(() {
        _localBytes = local;
        _downloadBytes = (downloads['bytes'] as num?)?.toInt() ?? 0;
        _downloadCount = (downloads['count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) _showMessage('Could not read storage usage: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _runBackup({required bool restore}) async {
    if (_busy) return;
    if (restore) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore Loopin backup?'),
          content: const Text(
            'The selected backup will replace the local likes, playlists, listening history, homepage cache and listening statistics on this device.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Choose backup'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    setState(() => _busy = true);
    try {
      final completed = restore
          ? await _deviceStorage.importBackup()
          : await _deviceStorage.exportBackup();
      if (!mounted) return;
      if (!completed) {
        _showMessage('Backup operation cancelled.');
        return;
      }
      if (restore) {
        try {
          context.read<LibraryBloc>().add(const LibraryRefreshed());
        } catch (_) {}
      }
      _showMessage(
        restore
            ? 'Backup restored. Your local library has been updated.'
            : 'Backup saved to the location you selected.',
      );
      await _load();
    } catch (error) {
      _showMessage('Backup operation failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear cached homepage data?'),
        content: const Text(
          'This removes cached language, artist and featured sections. Your liked songs, playlists and listening history will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear cache'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _store.clearHomepageCache();
    await _load();
    if (mounted) _showMessage('Homepage cache cleared.');
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear listening history?'),
        content: const Text(
          'This removes the 40-song recent history. Your listening statistics and playlists will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _store.clearListeningHistory();
    await _load();
    if (mounted) _showMessage('Listening history cleared.');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(title: const Text('Manage storage')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.divider),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Loopin storage',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _formatBytes(_metadataTotal + _downloadBytes),
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Estimated metadata size + shared audio downloads',
                            style: TextStyle(color: palette.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _section(palette, 'LOCAL LIBRARY'),
                    _card(
                      palette,
                      children: [
                        _storageTile(palette, Icons.star_outline_rounded,
                            'Liked songs', _localBytes['liked_songs'] ?? 0,
                            subtitle: 'Song details and artwork references'),
                        _divider(palette),
                        _storageTile(palette, Icons.queue_music_rounded,
                            'Playlists', _localBytes['playlists'] ?? 0,
                            subtitle: 'Playlist details and saved track lists'),
                        _divider(palette),
                        _storageTile(palette, Icons.history_rounded,
                            'Listening history', _localBytes['listening_history'] ?? 0,
                            subtitle: 'Up to 40 recently played tracks'),
                        _divider(palette),
                        _storageTile(palette, Icons.insights_rounded,
                            'Listening statistics', _localBytes['listening_stats'] ?? 0,
                            subtitle: 'Listening time, plays and streaks'),
                        _divider(palette),
                        _storageTile(palette, Icons.cached_rounded,
                            'Homepage cache', _localBytes['homepage_cache'] ?? 0,
                            subtitle: 'Featured, language and artist sections'),
                        _divider(palette),
                        _storageTile(palette, Icons.download_for_offline_outlined,
                            'Audio downloads', _downloadBytes,
                            subtitle: '$_downloadCount files in Music/Loopin'),
                        ListTile(
                          contentPadding: const EdgeInsets.only(left: 16, right: 12),
                          title: const Text('Open downloaded tracks'),
                          subtitle: const Text('Play saved audio without an internet connection'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const DownloadedSongsPage(),
                            ),
                          ).then((_) => _load()),
                        ),
                        _divider(palette),
                        ListTile(
                          leading: Icon(Icons.settings_applications_outlined, color: palette.text),
                          title: Text('Other app data', style: TextStyle(color: palette.text)),
                          subtitle: Text(
                            'Theme and playback preferences are stored separately',
                            style: TextStyle(color: palette.muted, fontSize: 12),
                          ),
                          trailing: Text('Not measured', style: TextStyle(color: palette.muted, fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _section(palette, 'BACKUP & RECOVERY'),
                    _card(
                      palette,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.backup_outlined),
                          title: const Text('Export local backup'),
                          subtitle: const Text('Save likes, playlists and listening data to a file'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : () => _runBackup(restore: false),
                        ),
                        _divider(palette),
                        ListTile(
                          leading: const Icon(Icons.restore_rounded),
                          title: const Text('Restore from backup'),
                          subtitle: const Text('Recover your library after reinstalling Loopin'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : () => _runBackup(restore: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _section(palette, 'CLEANUP'),
                    _card(
                      palette,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.cleaning_services_outlined),
                          title: const Text('Clear homepage cache'),
                          subtitle: const Text('Removes cached discovery sections only'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : _clearCache,
                        ),
                        _divider(palette),
                        ListTile(
                          leading: const Icon(Icons.history_toggle_off_rounded),
                          title: const Text('Clear listening history'),
                          subtitle: const Text('Removes recent history, not listening statistics'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : _clearHistory,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Library sizes are calculated from stored metadata. Audio downloads are saved in the shared Music/Loopin folder and remain on the device after Loopin is uninstalled. Backups are saved only when you choose a destination; keep a copy somewhere safe.',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _section(dynamic palette, String title) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(
          title,
          style: TextStyle(
            color: palette.muted,
            fontSize: 11,
            letterSpacing: 1.3,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  Widget _card(dynamic palette, {required List<Widget> children}) => Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );

  Widget _divider(dynamic palette) =>
      Divider(height: 1, indent: 64, color: palette.divider);

  Widget _storageTile(
    dynamic palette,
    IconData icon,
    String title,
    int bytes, {
    required String subtitle,
  }) =>
      ListTile(
        leading: Icon(icon, color: palette.text),
        title: Text(title, style: TextStyle(color: palette.text)),
        subtitle: Text(subtitle, style: TextStyle(color: palette.muted, fontSize: 12)),
        trailing: Text(
          _formatBytes(bytes),
          style: TextStyle(color: palette.text, fontWeight: FontWeight.w700),
        ),
      );
}
