import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';
import '../../services/offline/offline_vault_service.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/album_art.dart';
import '../widgets/track_tile.dart';
import 'downloads_screen.dart';
import 'playlist_detail_screen.dart';
import 'playlist_import_export_screen.dart';
import 'settings_screen.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final player = context.read<PlayerController>();

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 56, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Library',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                ),
                IconButton(
                  tooltip: 'New Playlist',
                  icon: const Icon(
                    Icons.add_rounded,
                    color: PulseTheme.accent,
                    size: 28,
                  ),
                  onPressed: () async {
                    final name = await showCreatePlaylistDialog(context);
                    if (name != null && name.trim().isNotEmpty) {
                      await lib.createPlaylist(name);
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(
                    Icons.settings_rounded,
                    color: PulseTheme.textPrimary,
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SettingsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        // Liked Songs row
        SliverToBoxAdapter(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            leading: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [PulseTheme.accent, Color(0xFF9C19E0)],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.favorite_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
            title: const Text(
              'Liked Songs',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${lib.likedSongs.length} songs',
              style: const TextStyle(color: PulseTheme.textSecondary),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: PulseTheme.textTertiary,
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlaylistDetailScreen.liked(),
                ),
              );
            },
          ),
        ),

        // Offline Encrypted Vault row
        SliverToBoxAdapter(
          child: Consumer<OfflineVaultService>(
            builder: (context, vault, _) {
              final count = vault.downloads.length;
              final mb = (vault.totalStorageBytes / (1024 * 1024))
                  .toStringAsFixed(1);
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                leading: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0FA968), Color(0xFF0B5C72)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                ),
                title: const Text(
                  'Offline Vault',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  count == 0
                      ? 'Encrypted in-app downloads'
                      : '$count tracks • $mb MB encrypted',
                  style: const TextStyle(color: PulseTheme.textSecondary),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DownloadsScreen(),
                    ),
                  );
                },
              );
            },
          ),
        ),

        // Playlists Import / Export row
        SliverToBoxAdapter(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            leading: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF3A7BD5), Color(0xFF6A11CB)],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.import_export_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
            title: const Text(
              'Import / Export Playlists',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Excel .xlsx, CSV, Apple Music XML, M3U8 & links',
              style: TextStyle(color: PulseTheme.textSecondary),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: PulseTheme.textTertiary,
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlaylistImportExportScreen(),
                ),
              );
            },
          ),
        ),

        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Divider(height: 1),
          ),
        ),

        // Playlists header
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Playlists',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                TextButton.icon(
                  onPressed: () async {
                    final name = await showCreatePlaylistDialog(context);
                    if (name != null && name.trim().isNotEmpty) {
                      await lib.createPlaylist(name);
                    }
                  },
                  icon: const Icon(
                    Icons.add_rounded,
                    size: 18,
                    color: PulseTheme.accent,
                  ),
                  label: const Text(
                    'Create',
                    style: TextStyle(color: PulseTheme.accent),
                  ),
                ),
              ],
            ),
          ),
        ),

        if (lib.playlists.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Text(
                'No custom playlists yet. Create one to organize your favorite tracks.',
                style: TextStyle(color: PulseTheme.textSecondary, fontSize: 14),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: lib.playlists.length,
            itemBuilder: (context, index) {
              final playlist = lib.playlists[index];
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                leading: AlbumArt(
                  url: playlist.coverArtUrl,
                  size: 54,
                  borderRadius: 11,
                ),
                title: Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${playlist.tracks.length} songs',
                  style: const TextStyle(color: PulseTheme.textSecondary),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PlaylistDetailScreen.custom(playlistId: playlist.id),
                    ),
                  );
                },
              );
            },
          ),

        // Recently Played section
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 8),
            child: Text(
              'Recently Played',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        ),

        if (lib.recentlyPlayed.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Text(
                'Songs you listen to will appear here automatically.',
                style: TextStyle(color: PulseTheme.textSecondary, fontSize: 14),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: lib.recentlyPlayed.take(20).length,
            itemBuilder: (context, index) {
              final track = lib.recentlyPlayed[index];
              return TrackTile(
                track: track,
                onTap: () => player.playQueue(
                  lib.recentlyPlayed,
                  initialIndex: index,
                ),
              );
            },
          ),

        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 28, 20, 170),
            child: Center(
              child: Text(
                '${AppConstants.appName} • signed by ${AppConstants.creatorSignature}',
                style: TextStyle(
                  color: PulseTheme.textTertiary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
