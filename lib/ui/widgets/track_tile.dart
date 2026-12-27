import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../core/utils/duration_formatter.dart';
import '../../models/track.dart';
import '../../services/offline/offline_vault_service.dart';
import '../../services/stream_resolver/audio_source_resolver.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import 'add_to_playlist_sheet.dart';
import 'album_art.dart';

/// Clean dark track list row with artwork, active highlight, duration, and actions sheet.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.trailing,
    this.showArtwork = true,
    this.indexNumber,
    this.onRemove,
    this.removeLabel = 'Remove',
  });

  final Track track;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showArtwork;
  final int? indexNumber;
  final VoidCallback? onRemove;
  final String removeLabel;

  @override
  Widget build(BuildContext context) {
    final activeTrackId =
        context.select<PlayerController, String?>((p) => p.currentTrack?.id);
    final isOffline = context.select<OfflineVaultService, bool>(
      (v) => v.isDownloaded(track.id),
    );
    final isCurrent = activeTrackId == track.id;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            if (indexNumber != null)
              SizedBox(
                width: 28,
                child: Text(
                  '$indexNumber',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isCurrent
                        ? PulseTheme.accent
                        : PulseTheme.textTertiary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (showArtwork) ...[
              AlbumArt(
                url: track.highResArtworkUrl,
                size: 52,
                borderRadius: 9,
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent
                          ? PulseTheme.accent
                          : PulseTheme.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (track.explicit) ...[
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: PulseTheme.textTertiary.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Text(
                            'E',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: PulseTheme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          track.album.isNotEmpty
                              ? '${track.artist} • ${track.album}'
                              : track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: PulseTheme.textSecondary,
                            fontSize: 13,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else ...[
              _CompactDownloadButton(track: track, isOffline: isOffline),
              if (track.duration > Duration.zero)
                Padding(
                  padding: const EdgeInsets.only(left: 2, right: 2),
                  child: Text(
                    formatDuration(track.duration),
                    style: const TextStyle(
                      color: PulseTheme.textTertiary,
                      fontSize: 12,
                    ),
                  ),
                ),
              IconButton(
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: PulseTheme.textSecondary,
                  size: 22,
                ),
                onPressed: () => _showTrackOptions(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showTrackOptions(BuildContext context) {
    final lib = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    final liked = lib.isLiked(track.id);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: PulseTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              leading: AlbumArt(
                url: track.highResArtworkUrl,
                size: 48,
                borderRadius: 8,
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: liked ? PulseTheme.accent : Colors.white,
              ),
              title: Text(liked ? 'Remove from Liked Songs' : 'Like Song'),
              onTap: () {
                lib.toggleLike(track);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_play_rounded),
              title: const Text('Play Next'),
              onTap: () {
                player.enqueueNext(track);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Queued "${track.title}" next')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('Add to Queue'),
              onTap: () {
                player.enqueueEnd(track);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Added "${track.title}" to queue')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Add to Playlist…'),
              onTap: () {
                Navigator.pop(ctx);
                showAddToPlaylistSheet(context, track);
              },
            ),
            Builder(
              builder: (_) {
                final vault = context.read<OfflineVaultService>();
                final resolver = context.read<AudioSourceResolver>();
                final downloaded = vault.isDownloaded(track.id);
                final downloading = vault.isDownloading(track.id);
                return ListTile(
                  leading: Icon(
                    downloaded
                        ? Icons.lock_rounded
                        : (downloading
                            ? Icons.downloading_rounded
                            : Icons.download_for_offline_outlined),
                    color: downloaded ? const Color(0xFF7CE8A6) : Colors.white,
                  ),
                  title: Text(
                    downloaded
                        ? 'Remove Encrypted Download'
                        : (downloading
                            ? 'Cancel Download'
                            : 'Download Encrypted'),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (downloaded) {
                      vault.deleteDownload(track.id);
                    } else if (downloading) {
                      vault.cancelDownload(track.id);
                    } else {
                      vault.downloadTrack(
                        track,
                        resolver: resolver,
                        qualitySettings: lib.qualitySettings,
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Encrypting "${track.title}" into Offline Vault…',
                          ),
                        ),
                      );
                    }
                  },
                );
              },
            ),
            if (onRemove != null)
              ListTile(
                leading: const Icon(
                  Icons.remove_circle_outline_rounded,
                  color: Color(0xFFFF453A),
                ),
                title: Text(
                  removeLabel,
                  style: const TextStyle(color: Color(0xFFFF453A)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  onRemove!();
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _CompactDownloadButton extends StatelessWidget {
  const _CompactDownloadButton({
    required this.track,
    required this.isOffline,
  });

  final Track track;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final task = context.select<OfflineVaultService, DownloadTaskState?>(
      (v) {
        for (final t in v.activeTasks) {
          if (t.track.id == track.id) return t;
        }
        return null;
      },
    );

    if (task != null && task.status != 'failed') {
      return IconButton(
        tooltip: 'Cancel download',
        visualDensity: VisualDensity.compact,
        icon: SizedBox(
          width: 17,
          height: 17,
          child: CircularProgressIndicator(
            value: task.progress > 0 ? task.progress : null,
            strokeWidth: 2,
            color: PulseTheme.accentSoft,
            backgroundColor: Colors.white24,
          ),
        ),
        onPressed: () =>
            context.read<OfflineVaultService>().cancelDownload(track.id),
      );
    }

    return IconButton(
      tooltip: isOffline ? 'Stored in Offline Vault' : 'Download encrypted',
      visualDensity: VisualDensity.compact,
      icon: Icon(
        isOffline ? Icons.lock_rounded : Icons.download_for_offline_outlined,
        size: isOffline ? 16 : 19,
        color: isOffline ? const Color(0xFF7CE8A6) : PulseTheme.textTertiary,
      ),
      onPressed: () {
        final vault = context.read<OfflineVaultService>();
        final resolver = context.read<AudioSourceResolver>();
        final lib = context.read<LibraryController>();
        if (isOffline) {
          vault.deleteDownload(track.id);
        } else {
          vault.downloadTrack(
            track,
            resolver: resolver,
            qualitySettings: lib.qualitySettings,
          );
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Downloading "${track.title}" into Offline Vault…'),
            ),
          );
        }
      },
    );
  }
}
