import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/album_art.dart';
import '../widgets/track_tile.dart';
import 'playlist_import_export_screen.dart';

class PlaylistDetailScreen extends StatelessWidget {
  const PlaylistDetailScreen._({
    required this.isLiked,
    this.playlistId,
  });

  const PlaylistDetailScreen.liked()
      : this._(isLiked: true, playlistId: null);

  const PlaylistDetailScreen.custom({required String playlistId})
      : this._(isLiked: false, playlistId: playlistId);

  final bool isLiked;
  final String? playlistId;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final player = context.read<PlayerController>();

    UserPlaylist? customPlaylist;
    if (!isLiked && playlistId != null) {
      final matches = lib.playlists.where((p) => p.id == playlistId);
      if (matches.isNotEmpty) customPlaylist = matches.first;
    }

    if (!isLiked && customPlaylist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Playlist not found')),
      );
    }

    final title = isLiked ? 'Liked Songs' : customPlaylist!.name;
    final tracks = isLiked ? lib.likedSongs : customPlaylist!.tracks;
    final coverUrl =
        tracks.isNotEmpty ? tracks.first.highResArtworkUrl : '';

    return Scaffold(
      appBar: AppBar(
        title: const SizedBox.shrink(),
        actions: [
          IconButton(
            tooltip: 'Import / Export Playlists',
            icon: const Icon(Icons.import_export_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlaylistImportExportScreen(),
                ),
              );
            },
          ),
          if (!isLiked && customPlaylist != null)
            PopupMenuButton<String>(
              color: PulseTheme.surfaceElevated,
              onSelected: (value) async {
                final playlist = customPlaylist;
                if (playlist == null) return;
                if (value == 'rename') {
                  final next = await showCreatePlaylistDialog(
                    context,
                    title: 'Rename Playlist',
                    actionLabel: 'Save',
                    initialValue: playlist.name,
                  );
                  if (next != null && next.trim().isNotEmpty) {
                    await lib.renamePlaylist(playlist.id, next);
                  }
                } else if (value == 'delete') {
                  await lib.deletePlaylist(playlist.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Rename Playlist')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete Playlist',
                    style: TextStyle(color: Color(0xFFFF453A)),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          // Header artwork + Play / Shuffle buttons
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
            child: Column(
              children: [
                if (isLiked && coverUrl.isEmpty)
                  Container(
                    width: 184,
                    height: 184,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [PulseTheme.accent, Color(0xFF9C19E0)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      size: 72,
                      color: Colors.white,
                    ),
                  )
                else
                  AlbumArt(
                    url: coverUrl,
                    size: 184,
                    borderRadius: 18,
                    elevation: 14,
                  ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${tracks.length} songs${!isLiked ? ' • Hold & drag to reorder' : ''}',
                  style: const TextStyle(color: PulseTheme.textSecondary),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PulseTheme.surfaceElevated,
                          foregroundColor: PulseTheme.accent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: tracks.isEmpty
                            ? null
                            : () => player.playQueue(tracks),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text(
                          'Play',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PulseTheme.surfaceElevated,
                          foregroundColor: PulseTheme.accent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: tracks.isEmpty
                            ? null
                            : () {
                                final shuffled = List<Track>.from(tracks)
                                  ..shuffle();
                                player.playQueue(shuffled);
                              },
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text(
                          'Shuffle',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: tracks.isEmpty
                ? Center(
                    child: Text(
                      isLiked
                          ? 'Tap the heart on any song to save it here.'
                          : 'Add songs from Search or Now Playing.',
                      style: const TextStyle(color: PulseTheme.textSecondary),
                    ),
                  )
                : isLiked
                    ? ListView.builder(
                        padding: const EdgeInsets.only(bottom: 120),
                        itemCount: tracks.length,
                        itemBuilder: (context, index) {
                          final track = tracks[index];
                          return TrackTile(
                            track: track,
                            onTap: () => player.playQueue(
                              tracks,
                              initialIndex: index,
                            ),
                            onRemove: () => lib.toggleLike(track),
                            removeLabel: 'Remove from Liked Songs',
                          );
                        },
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.only(bottom: 120),
                        itemCount: tracks.length,
                        onReorderItem: (oldIndex, newIndex) => lib
                            .reorderPlaylistTracks(
                              customPlaylist!.id,
                              oldIndex,
                              newIndex,
                            ),
                        proxyDecorator: (child, index, animation) {
                          return Material(
                            color: PulseTheme.surfaceHighlight,
                            borderRadius: BorderRadius.circular(12),
                            child: child,
                          );
                        },
                        itemBuilder: (context, index) {
                          final track = tracks[index];
                          return TrackTile(
                            key: ValueKey('pl_${customPlaylist!.id}_${track.id}'),
                            track: track,
                            onTap: () => player.playQueue(
                              tracks,
                              initialIndex: index,
                            ),
                            onRemove: () => lib.removeTrackFromPlaylist(
                              customPlaylist!.id,
                              track.id,
                            ),
                            removeLabel: 'Remove from Playlist',
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
