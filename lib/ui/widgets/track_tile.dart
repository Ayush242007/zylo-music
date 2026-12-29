import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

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
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _showTrackOptions(context);
      },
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
    final vault = context.read<OfflineVaultService>();
    final resolver = context.read<AudioSourceResolver>();
    final liked = lib.isLiked(track.id);
    final downloaded = vault.isDownloaded(track.id);
    final downloading = vault.isDownloading(track.id);

    final box = context.findRenderObject() as RenderBox?;
    final media = MediaQuery.of(context);
    final screenH = media.size.height;
    final screenW = media.size.width;
    Offset? anchorCenter;
    double? anchorTop;
    double? anchorBottom;
    if (box != null && box.hasSize && box.attached) {
      final origin = box.localToGlobal(Offset.zero);
      anchorTop = origin.dy;
      anchorBottom = origin.dy + box.size.height;
      anchorCenter = Offset(origin.dx + box.size.width / 2, origin.dy + box.size.height / 2);
    }

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss song actions',
      barrierColor: Colors.black.withValues(alpha: 0.48),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) {
        const cardEstH = 228.0;
        final safeTop = media.padding.top + 14;
        final safeBottom = media.padding.bottom + 18;
        final cardW = (screenW - 28).clamp(280.0, 360.0);

        double top = (screenH - cardEstH) / 2;
        var originAlign = Alignment.center;
        if (anchorTop != null && anchorBottom != null) {
          if (anchorTop - safeTop >= cardEstH + 10) {
            top = anchorTop - cardEstH - 10;
            originAlign = Alignment.bottomCenter;
          } else if (screenH - safeBottom - anchorBottom >= cardEstH + 10) {
            top = anchorBottom + 10;
            originAlign = Alignment.topCenter;
          } else {
            top = ((screenH - cardEstH) / 2).clamp(safeTop, screenH - safeBottom - cardEstH);
          }
        }
        final left = ((anchorCenter?.dx ?? screenW / 2) - cardW / 2)
            .clamp(14.0, screenW - cardW - 14.0);

        final actions = <_PopupAction>[
          _PopupAction(
            icon: Icons.play_arrow_rounded,
            label: 'Play Now',
            primary: true,
            onTap: () {
              Navigator.pop(ctx);
              player.playTrack(track);
            },
          ),
          _PopupAction(
            icon: Icons.playlist_play_rounded,
            label: 'Play Next',
            onTap: () {
              player.enqueueNext(track);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Playing "${track.title}" next')),
              );
            },
          ),
          _PopupAction(
            icon: Icons.queue_music_rounded,
            label: 'Queue',
            onTap: () {
              player.enqueueEnd(track);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Added "${track.title}" to queue')),
              );
            },
          ),
          _PopupAction(
            icon: Icons.playlist_add_rounded,
            label: 'Playlist',
            onTap: () {
              Navigator.pop(ctx);
              showAddToPlaylistSheet(context, track);
            },
          ),
          _PopupAction(
            icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            label: liked ? 'Liked' : 'Like',
            color: liked ? PulseTheme.accent : null,
            bgColor: liked ? PulseTheme.accent.withValues(alpha: 0.22) : null,
            onTap: () {
              lib.toggleLike(track);
              Navigator.pop(ctx);
            },
          ),
          _PopupAction(
            icon: Icons.ios_share_rounded,
            label: 'Share',
            onTap: () {
              Navigator.pop(ctx);
              SharePlus.instance.share(
                ShareParams(
                  text: 'Listen to "${track.title}" by ${track.artist} on Zylo',
                ),
              );
            },
          ),
          _PopupAction(
            icon: downloaded
                ? Icons.lock_rounded
                : (downloading
                    ? Icons.downloading_rounded
                    : Icons.download_for_offline_outlined),
            label: downloaded ? 'Saved' : (downloading ? 'Cancel' : 'Save'),
            color: downloaded ? const Color(0xFF7CE8A6) : null,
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
                    content: Text('Encrypting "${track.title}" into Offline Vault…'),
                  ),
                );
              }
            },
          ),
          if (onRemove != null)
            _PopupAction(
              icon: Icons.delete_outline_rounded,
              label: removeLabel.length > 9 ? 'Remove' : removeLabel,
              color: const Color(0xFFFF6B7A),
              bgColor: const Color(0xFFFF453A).withValues(alpha: 0.16),
              onTap: () {
                Navigator.pop(ctx);
                onRemove!();
              },
            ),
        ];

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: cardW,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xEB1C1C26),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.62),
                        blurRadius: 42,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          AlbumArt(
                            url: track.highResArtworkUrl,
                            size: 44,
                            borderRadius: 10,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: PulseTheme.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: Colors.white.withValues(alpha: 0.09)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 10,
                        alignment: WrapAlignment.start,
                        children: actions
                            .map(
                              (a) => SizedBox(
                                width: (cardW - 28 - 24) / 4,
                                child: InkWell(
                                  onTap: a.onTap,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 46,
                                          height: 46,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: a.primary
                                                ? PulseTheme.accent
                                                : (a.bgColor ??
                                                    Colors.white.withValues(alpha: 0.12)),
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.12),
                                            ),
                                          ),
                                          child: Icon(
                                            a.icon,
                                            size: 21,
                                            color: a.primary
                                                ? Colors.white
                                                : (a.color ?? Colors.white),
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          a.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: a.color ?? Colors.white.withValues(alpha: 0.88),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Pass origin alignment via transitionBuilder capture below
            IgnorePointer(child: Align(alignment: originAlign, child: const SizedBox.shrink())),
          ],
        );
      },
      transitionBuilder: (ctx, anim, secondary, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.72, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

class _PopupAction {
  const _PopupAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.color,
    this.bgColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final Color? color;
  final Color? bgColor;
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
