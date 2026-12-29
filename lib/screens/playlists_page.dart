import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/library_bloc.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/playlist_service.dart';
import '../services/monochrome_api.dart';
import '../services/audio_service.dart';
import '../services/song_download_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';
import '../widgets/loopin_snackbar.dart';
import '../widgets/custom_bottom_sheet.dart';
import '../widgets/song_queue_menu.dart';

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({super.key});
  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  final _downloads = SongDownloadService();
  OfflineMusicLibrary _offline = const OfflineMusicLibrary(
    loopinDownloads: [],
    otherAudioFiles: [],
    hasAudioPermission: false,
  );
  bool _loadingOffline = true;

  @override
  void initState() {
    super.initState();
    context.read<LibraryBloc>().add(const LibraryRefreshed());
    unawaited(_loadOffline());
  }

  Future<void> _load() async {
    context.read<LibraryBloc>().add(const LibraryRefreshed());
    await _loadOffline();
  }

  Future<void> _loadOffline() async {
    try {
      final result = await _downloads.loadOfflineMusic();
      if (!mounted) return;
      setState(() {
        _offline = result;
        _loadingOffline = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOffline = false);
    }
  }

  Future<void> _playOffline(
    List<Song> songs, {
    required bool shuffle,
    bool checkPermission = false,
  }) async {
    var tracks = songs;
    if (checkPermission && !_offline.hasAudioPermission) {
      try {
        final granted = await _downloads.requestAudioPermission();
        await _loadOffline();
        if (!granted || !mounted) {
          if (mounted) {
            LoopinSnackBar.show(
              context,
              'Allow audio access to scan other audio files on this device.',
            );
          }
          return;
        }
        tracks = _offline.otherAudioFiles;
      } catch (error) {
        if (mounted) {
          LoopinSnackBar.show(context, error.toString());
        }
        return;
      }
    }
    if (tracks.isEmpty) {
      if (mounted) {
        LoopinSnackBar.show(context, 'No offline tracks found in this group.');
      }
      return;
    }
    final queue = List<Song>.from(tracks);
    if (shuffle) queue.shuffle();
    try {
      await GlobalAudioService().playPool(queue);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
      );
    } catch (error) {
      if (mounted) {
        LoopinSnackBar.show(context, error.toString());
      }
    }
  }

  Future<void> _openPlaylist(Playlist playlist) async {
    final libraryBloc = context.read<LibraryBloc>();
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: libraryBloc,
          child: PlaylistDetailPage(playlist: playlist),
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _create() async {
    String playlistName = '';
    final result = await showCustomBottomSheet<String>(
      context: context,
      barrierLabel: 'Dismiss create playlist modal',
      contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      avoidKeyboard: true,
      builder: (dialogContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.queue_music_rounded,
                  size: 36,
                  color: AppColors.accent,
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Create playlist',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create it, then open the playlist to add songs.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),
            TextField(
              autofocus: true,
              maxLength: 120,
              onChanged: (value) => playlistName = value,
              decoration: const InputDecoration(
                labelText: 'Playlist name',
                hintText: 'e.g. Late Night Malayalam',
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(playlistName.trim()),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Create playlist',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                minimumSize: const Size(0, 38),
              ),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    if (result == null || result.isEmpty) return;
    if (mounted) {
      context.read<LibraryBloc>().add(PlaylistCreated(result));
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<LibraryBloc, LibraryState>(
      listenWhen: (previous, current) =>
          (previous.createdPlaylist != current.createdPlaylist &&
              current.createdPlaylist != null) ||
          (previous.error != current.error && current.error != null),
      listener: (context, state) {
        if (state.error != null) {
          LoopinSnackBar.show(context, state.error!);
          return;
        }
        context.read<LibraryBloc>().add(const PlaylistCreationAcknowledged());
      },
      child: BlocBuilder<LibraryBloc, LibraryState>(
        builder: (context, libraryState) {
          final own = libraryState.playlists
              .where((p) => p.owner == null || p.isPublic == false)
              .toList();
          final loading =
              libraryState.loading && libraryState.playlists.isEmpty;
          return Scaffold(
            appBar: AppBar(
              title: const Text('Playlists'),
              actions: [
                IconButton(
                  onPressed: _create,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            body: loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isDesktop = constraints.maxWidth >= 900;
                        final columns = constraints.maxWidth >= 1250
                            ? 3
                            : (constraints.maxWidth >= 720 ? 2 : 1);
                        final padding = isDesktop ? 28.0 : 16.0;

                        return ListView(
                          padding: EdgeInsets.all(padding),
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Your playlists',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: _create,
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (own.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 28),
                                child: Center(
                                  child: Text('Create your first playlist'),
                                ),
                              )
                            else if (columns > 1)
                              _playlistGrid(own, columns, showOwner: false)
                            else
                              ...own.map(
                                (p) => _playlistTile(p, showOwner: false),
                              ),
                            const SizedBox(height: 28),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Offline music',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (_loadingOffline)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Refresh offline music',
                                    onPressed: _loadOffline,
                                    icon: const Icon(Icons.refresh_rounded),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _offlinePlaylistTile(
                              icon: Icons.download_done_rounded,
                              title: 'Play Loopin downloads',
                              subtitle:
                                  '${_offline.loopinDownloads.length} tracks',
                              songs: _offline.loopinDownloads,
                            ),
                            _offlinePlaylistTile(
                              icon: Icons.audio_file_rounded,
                              title: 'Play other audio files',
                              subtitle: _offline.hasAudioPermission
                                  ? '${_offline.otherAudioFiles.length} tracks'
                                  : 'Tap to allow audio access',
                              songs: _offline.otherAudioFiles,
                              checkPermission: true,
                            ),
                            _offlinePlaylistTile(
                              icon: Icons.library_music_rounded,
                              title: 'Play combined',
                              subtitle: '${_offline.combined.length} tracks',
                              songs: _offline.combined,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _offlinePlaylistTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Song> songs,
    bool checkPermission = false,
  }) => Card(
    color: AppColors.surface,
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: AppColors.accent),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: TextStyle(color: AppColors.muted)),
      trailing: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (value) {
          _playOffline(
            songs,
            shuffle: value == 'shuffled',
            checkPermission: checkPermission,
          );
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: 'sequential',
            child: Row(
              children: [
                Icon(Icons.play_arrow_rounded, size: 20),
                SizedBox(width: 10),
                Text('Play sequential'),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'shuffled',
            child: Row(
              children: [
                Icon(Icons.shuffle_rounded, size: 20),
                SizedBox(width: 10),
                Text('Play shuffled'),
              ],
            ),
          ),
        ],
      ),
      onTap: () => _openOfflineSongs(
        title: title.replaceFirst('Play ', ''),
        songs: songs,
        checkPermission: checkPermission,
      ),
    ),
  );

  Future<void> _openOfflineSongs({
    required String title,
    required List<Song> songs,
    bool checkPermission = false,
  }) async {
    var tracks = songs;
    if (checkPermission && !_offline.hasAudioPermission) {
      try {
        final granted = await _downloads.requestAudioPermission();
        await _loadOffline();
        if (!granted || !mounted) {
          if (mounted) {
            LoopinSnackBar.show(
              context,
              'Allow audio access to scan other audio files on this device.',
            );
          }
          return;
        }
        tracks = _offline.otherAudioFiles;
      } catch (error) {
        if (mounted) LoopinSnackBar.show(context, error.toString());
        return;
      }
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _OfflineMusicDetailPage(
          title: title[0].toUpperCase() + title.substring(1),
          songs: tracks,
        ),
      ),
    );
  }

  Widget _playlistGrid(
    List<Playlist> items,
    int columns, {
    required bool showOwner,
  }) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisExtent: 80,
        crossAxisSpacing: 14,
        mainAxisSpacing: 10,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) =>
          _playlistGridCard(items[i], showOwner: showOwner),
    );
  }

  Widget _playlistGridCard(Playlist p, {required bool showOwner}) {
    return Card(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () => _openPlaylist(p),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: AppColors.surfaceElevated,
                  image: p.imageUrl != null && p.imageUrl!.isNotEmpty
                      ? DecorationImage(
                          image: NetworkImage(p.imageUrl!),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: p.imageUrl == null || p.imageUrl!.isEmpty
                    ? Icon(
                        p.isPublic ? Icons.public : Icons.lock_outline,
                        color: AppColors.muted,
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      showOwner ? ' songs · ' : ' songs · ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playlistTile(Playlist p, {required bool showOwner}) => Card(
    color: AppColors.surface,
    child: ListTile(
      leading: CircleAvatar(
        backgroundImage: p.imageUrl != null && p.imageUrl!.isNotEmpty
            ? NetworkImage(p.imageUrl!)
            : null,
        child: p.imageUrl == null || p.imageUrl!.isEmpty
            ? Icon(p.isPublic ? Icons.public : Icons.lock_outline)
            : null,
      ),
      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(showOwner ? ' songs · ' : ' songs · '),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => _openPlaylist(p),
    ),
  );
}

class PlaylistDetailPage extends StatefulWidget {
  final Playlist playlist;
  final PlaylistService? api;
  const PlaylistDetailPage({super.key, required this.playlist, this.api});
  @override
  State<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
  late final _api = widget.api ?? PlaylistService();
  List<PlaylistSong> _songs = [];
  bool _loading = true;
  bool _canEdit = true;
  bool _isPublic = false;
  bool _updatingVisibility = false;

  @override
  void initState() {
    super.initState();
    _isPublic = widget.playlist.isPublic;
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.detail(widget.playlist.id);
      final rows = (d['songs'] as List? ?? const [])
          .whereType<Map>()
          .map((x) => PlaylistSong.fromJson(Map<String, dynamic>.from(x)))
          .toList();
      if (mounted) {
        setState(() {
          _songs = rows;
          _canEdit = d['can_edit'] != false;
          _isPublic = d['is_public'] == true;
        });
      }
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    if (!_canEdit) return;
    final libraryBloc = context.read<LibraryBloc>();
    final changed = await showCustomBottomSheet<bool>(
      context: context,
      barrierLabel: 'Dismiss add songs modal',
      contentPadding: EdgeInsets.zero,
      maxWidth: 680,
      avoidKeyboard: true,
      builder: (_) => BlocProvider.value(
        value: libraryBloc,
        child: _AddSongsSheet(playlistId: widget.playlist.id, api: _api),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    if (!_canEdit) return;
    if (newIndex > oldIndex) newIndex--;
    final x = _songs.removeAt(oldIndex);
    _songs.insert(newIndex, x);
    setState(() {});
    try {
      context.read<LibraryBloc>().add(
        PlaylistReordered(
          widget.playlist.id,
          _songs.map((x) => x.songId).toList(),
        ),
      );
    } catch (_) {
      _load();
    }
  }

  Future<void> _play() async {
    if (_songs.isEmpty) return;
    final audio = GlobalAudioService();
    final playlistQueue = _songs
        .map((song) => song.toSong())
        .toList(growable: false);
    try {
      // Preserve playlist order before AudioService appends recommendations.
      await audio.playSong(playlistQueue.first, context: playlistQueue);
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MusicPlayerPage(initialSong: playlistQueue.first),
          ),
        );
      }
    } catch (error) {
      if (mounted) LoopinSnackBar.show(context, error.toString());
    }
  }

  Future<void> _setPublic(bool isPublic) async {
    if (!_canEdit || _updatingVisibility || _isPublic == isPublic) return;
    final previous = _isPublic;
    setState(() {
      _isPublic = isPublic;
      _updatingVisibility = true;
    });
    try {
      await _api.setVisibility(widget.playlist.id, isPublic: isPublic);
      if (mounted) {
        LoopinSnackBar.show(
          context,
          isPublic ? 'Playlist published' : 'Playlist made private',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _isPublic = previous);
        LoopinSnackBar.show(context, error.toString());
      }
    } finally {
      if (mounted) setState(() => _updatingVisibility = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.playlist.name),
        actions: [
          if (_canEdit)
            IconButton(onPressed: _add, icon: const Icon(Icons.add_rounded)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${_songs.length} songs',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              FilledButton.icon(
                                onPressed: _play,
                                icon: const Icon(Icons.play_arrow),
                                label: const Text('Play'),
                              ),
                            ],
                          ),
                          if (_canEdit)
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              secondary: Icon(
                                _isPublic
                                    ? Icons.public_rounded
                                    : Icons.lock_outline_rounded,
                              ),
                              title: Text(
                                _isPublic
                                    ? 'Playlist is public'
                                    : 'Publish playlist',
                              ),
                              subtitle: Text(
                                _isPublic
                                    ? 'Anyone can find and play it.'
                                    : 'Make this playlist visible to everyone.',
                              ),
                              value: _isPublic,
                              onChanged: _updatingVisibility
                                  ? null
                                  : _setPublic,
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _isPublic
                                    ? 'Public playlist'
                                    : 'Private playlist',
                                style: TextStyle(color: AppColors.muted),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _songs.isEmpty
                          ? Center(
                              child: _canEdit
                                  ? OutlinedButton.icon(
                                      onPressed: _add,
                                      icon: const Icon(Icons.add),
                                      label: const Text('Add songs'),
                                    )
                                  : const Text(
                                      'This playlist has no songs yet',
                                    ),
                            )
                          : ReorderableListView.builder(
                              itemCount: _songs.length,
                              onReorderItem: _reorder,
                              itemBuilder: (c, i) {
                                final s = _songs[i];
                                return Card(
                                  key: ValueKey(s.id),
                                  color: AppColors.surface,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 4,
                                  ),
                                  child: ListTile(
                                    leading: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: (s.imageUrl != null &&
                                              s.imageUrl!.isNotEmpty)
                                          ? Image.network(
                                              s.imageUrl!,
                                              width: 46,
                                              height: 46,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  Container(
                                                    width: 46,
                                                    height: 46,
                                                    color: AppColors.background,
                                                    alignment: Alignment.center,
                                                    child: const Icon(
                                                      Icons.music_note_rounded,
                                                      size: 20,
                                                    ),
                                                  ),
                                            )
                                          : Container(
                                              width: 46,
                                              height: 46,
                                              color: AppColors.background,
                                              alignment: Alignment.center,
                                              child: const Icon(
                                                Icons.music_note_rounded,
                                                size: 20,
                                              ),
                                            ),
                                    ),
                                    title: Text(
                                      s.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      s.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: _canEdit
                                        ? Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: const Icon(
                                                  Icons.remove_circle_outline,
                                                ),
                                                onPressed: () async {
                                                  context
                                                      .read<LibraryBloc>()
                                                      .add(
                                                        PlaylistSongRemoved(
                                                          widget.playlist.id,
                                                          s.songId,
                                                        ),
                                                      );
                                                  setState(
                                                    () => _songs.removeWhere(
                                                      (item) =>
                                                          item.songId ==
                                                          s.songId,
                                                    ),
                                                  );
                                                },
                                              ),
                                              ReorderableDragStartListener(
                                                index: i,
                                                child: const Padding(
                                                  padding: EdgeInsets.only(
                                                    left: 4,
                                                  ),
                                                  child: Icon(
                                                    Icons.drag_handle_rounded,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : null,
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _AddSongsSheet extends StatefulWidget {
  final int playlistId;
  final PlaylistService api;
  const _AddSongsSheet({required this.playlistId, required this.api});

  @override
  State<_AddSongsSheet> createState() => _AddSongsSheetState();
}

class _AddSongsSheetState extends State<_AddSongsSheet> {
  final _search = TextEditingController();
  final _searchApi = MonochromeApi();
  final Set<String> _addedIds = {};
  Map<String, dynamic> _sources = {};
  List<Song> _results = [];
  bool _loadingSources = true;
  bool _loadingSearch = false;
  bool _searchActive = false;
  bool _changed = false;
  String _tab = 'Liked';
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  Future<void> _loadSources() async {
    try {
      final data = await widget.api.sources();
      if (mounted) setState(() => _sources = data);
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingSources = false);
    }
  }

  Song _song(Map row) => Song(
    id: row['song_id']?.toString() ?? '',
    title: row['title']?.toString() ?? '',
    artist: row['artist']?.toString() ?? 'Unknown Artist',
    album: row['album']?.toString(),
    imageUrl: row['image_url']?.toString() ?? '',
    mediaUrl: '',
  );

  Future<void> _searchSongs() async {
    final query = _search.text.trim();
    if (query.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final generation = ++_searchGeneration;
    setState(() {
      _searchActive = true;
      _loadingSearch = true;
      _results = [];
    });
    try {
      final songs = await _searchApi.search(query, pages: 2);
      if (mounted && generation == _searchGeneration) {
        setState(() => _results = songs);
      }
    } catch (e) {
      if (mounted && generation == _searchGeneration) {
        LoopinSnackBar.show(context, e.toString());
      }
    } finally {
      if (mounted && generation == _searchGeneration) {
        setState(() => _loadingSearch = false);
      }
    }
  }

  void _onSearchChanged(String _) {
    ++_searchGeneration;
    setState(() {
      _searchActive = false;
      _loadingSearch = false;
      _results = [];
    });
  }

  void _clearSearch() {
    _search.clear();
    _onSearchChanged('');
  }

  void _selectTab(String tab) {
    ++_searchGeneration;
    setState(() {
      _tab = tab;
      _searchActive = false;
      _loadingSearch = false;
      _results = [];
    });
  }

  Future<void> _add(Song song) async {
    if (song.id.isEmpty || _addedIds.contains(song.id)) return;
    setState(() => _addedIds.add(song.id));
    try {
      context.read<LibraryBloc>().add(
        PlaylistSongAdded(widget.playlistId, song),
      );
      _changed = true;
      if (mounted) LoopinSnackBar.show(context, 'Adding to playlist…');
    } catch (e) {
      if (mounted) {
        setState(() => _addedIds.remove(song.id));
        LoopinSnackBar.show(context, e.toString());
      }
    }
  }

  Widget _cover(Song song) {
    final imageUrl = song.imageUrl.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 56,
        height: 56,
        child: imageUrl.isEmpty
            ? _coverPlaceholder()
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _coverPlaceholder(),
              ),
      ),
    );
  }

  Widget _coverPlaceholder() => ColoredBox(
    color: AppColors.surfaceElevated,
    child: Icon(Icons.music_note_rounded, color: AppColors.muted),
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = _sources[_tab.toLowerCase()] as List? ?? const [];
    final sourceSongs = raw
        .whereType<Map>()
        .map(_song)
        .where((song) => song.id.isNotEmpty)
        .toList();
    final songs = _searchActive ? _results : sourceSongs;
    final availableHeight =
        (MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                24)
            .clamp(0.0, 720.0)
            .toDouble();

    return SizedBox(
      height: availableHeight * 0.88,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 0),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.muted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Add songs',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, _changed),
                      child: const Text('Done'),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Choose from your library or search music.',
                    style: TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
              onSubmitted: (_) => _searchSongs(),
              decoration: InputDecoration(
                hintText: 'Search music...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Row(
              children: [
                for (final tab in ['Liked', 'Recent'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(tab),
                      selected: !_searchActive && _tab == tab,
                      onSelected: (_) => _selectTab(tab),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loadingSources || _loadingSearch
                ? const Center(child: CircularProgressIndicator())
                : songs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _searchActive
                                ? Icons.search_off_rounded
                                : Icons.library_music_outlined,
                            size: 36,
                            color: AppColors.muted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _searchActive
                                ? 'No songs found'
                                : _tab == 'Liked'
                                ? 'No liked songs yet'
                                : 'No recent songs yet',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: songs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final song = songs[index];
                      final added = _addedIds.contains(song.id);
                      return Card(
                        key: ValueKey('add-song-${song.id}'),
                        color: AppColors.surface,
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          leading: _cover(song),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.muted),
                          ),
                          trailing: IconButton(
                            tooltip: added ? 'Added' : 'Add to playlist',
                            style: IconButton.styleFrom(
                              backgroundColor: added
                                  ? AppColors.accent.withValues(alpha: 0.14)
                                  : AppColors.surfaceElevated,
                              foregroundColor: added
                                  ? AppColors.accent
                                  : AppColors.text,
                            ),
                            icon: Icon(
                              added ? Icons.check_rounded : Icons.add_rounded,
                            ),
                            onPressed: added ? null : () => _add(song),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OfflineMusicDetailPage extends StatelessWidget {
  final String title;
  final List<Song> songs;

  const _OfflineMusicDetailPage({required this.title, required this.songs});

  Future<void> _play(
    BuildContext context, {
    int initialIndex = 0,
    bool shuffle = false,
  }) async {
    if (songs.isEmpty) return;
    final queue = List<Song>.from(songs);
    var start = initialIndex;
    if (shuffle) {
      queue.shuffle();
      start = 0;
    }
    try {
      await GlobalAudioService().playPool(queue, initialIndex: start);
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
      );
    } catch (error) {
      if (context.mounted) {
        LoopinSnackBar.show(context, error.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (songs.isNotEmpty) ...[
            IconButton(
              tooltip: 'Play sequential',
              onPressed: () => _play(context, initialIndex: 0),
              icon: const Icon(Icons.play_arrow_rounded),
            ),
            IconButton(
              tooltip: 'Play shuffled',
              onPressed: () => _play(context, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded),
            ),
          ],
        ],
      ),
      body: songs.isEmpty
          ? Center(
              child: Text(
                'No offline tracks found.',
                style: TextStyle(color: AppColors.muted),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final isDesktop = width >= 900;
                final columns = width >= 1350
                    ? 4
                    : (width >= 900 ? 3 : (width >= 560 ? 3 : 2));
                final horizontalPadding = isDesktop ? 32.0 : 16.0;

                return CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        12,
                        horizontalPadding,
                        28,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.78,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) =>
                              _offlineSongCard(context, songs[index], index),
                          childCount: songs.length,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _offlineSongCard(BuildContext context, Song song, int index) {
    final hasImage = song.imageUrl.trim().isNotEmpty;
    final artwork = hasImage
        ? Image.network(
            song.imageUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _artworkPlaceholder(),
          )
        : _artworkPlaceholder();

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _play(context, initialIndex: index),
        child: Stack(
          fit: StackFit.expand,
          children: [
            artwork,
            if (hasImage)
              ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black,
                  ],
                  stops: [0.0, 0.42, 0.78],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: artwork,
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.14),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.42),
                    Colors.black.withValues(alpha: 0.78),
                  ],
                  stops: const [0.0, 0.35, 0.68, 1.0],
                ),
              ),
            ),
            Positioned(top: 8, right: 8, child: SongQueueMenu(song: song)),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _artworkPlaceholder() => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.accent.withValues(alpha: 0.25),
          AppColors.surfaceElevated,
        ],
      ),
    ),
    alignment: Alignment.center,
    child: Icon(
      Icons.music_note_rounded,
      size: 42,
      color: AppColors.accent.withValues(alpha: 0.85),
    ),
  );
}
