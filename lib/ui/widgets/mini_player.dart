import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/track.dart';
import '../../state/player_controller.dart';
import 'album_art.dart';

/// Translucent floating mini-player capsule above the bottom tab bar.
/// Shows clean track title, artist, artwork, and buffering spinner only —
/// no quality pills, stream labels, or raw backend error text.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.onExpand,
  });

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();

    final accentColor = context.select<PlayerController, Color>(
      (p) => p.ambientColors.first,
    );
    final isLoading = context.select<PlayerController, bool>((p) => p.isLoading);
    final errorMessage =
        context.select<PlayerController, String?>((p) => p.errorMessage);
    final isPlaying = context.select<PlayerController, bool>((p) => p.isPlaying);
    final player = context.read<PlayerController>();
    final isIOS = Platform.isIOS || Platform.isMacOS;
    final blurSigma = isIOS ? 26.0 : 8.0;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onExpand();
      },
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -180) {
          HapticFeedback.lightImpact();
          onExpand();
        }
      },
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -280) {
          HapticFeedback.mediumImpact();
          player.skipNext();
        } else if (vx > 280) {
          HapticFeedback.mediumImpact();
          player.skipPrevious();
        }
      },
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(isIOS ? 22 : 20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  accentColor.withValues(alpha: isIOS ? 0.28 : 0.24),
                  isIOS ? const Color(0xBF1C1C22) : const Color(0xDC1C1C20),
                ),
                borderRadius: BorderRadius.circular(isIOS ? 22 : 20),
                border: Border.all(
                  color: isIOS
                      ? Colors.white.withValues(alpha: 0.22)
                      : PulseTheme.glassBorder,
                  width: isIOS ? 0.65 : 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.40),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        AlbumArt(
                          url: track.highResArtworkUrl,
                          size: 46,
                          borderRadius: 10,
                          elevation: 4,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                errorMessage != null && !isLoading
                                    ? 'Tap to retry • ${track.artist}'
                                    : track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: errorMessage != null && !isLoading
                                      ? const Color(0xFFFF8A80)
                                      : Colors.white.withValues(alpha: 0.68),
                                  fontSize: 12.2,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isLoading)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: isIOS
                                ? const CupertinoActivityIndicator(
                                    color: Colors.white,
                                    radius: 10,
                                  )
                                : const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                          )
                        else
                          IconButton(
                            icon: Icon(
                              isIOS
                                  ? (isPlaying
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill)
                                  : (isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded),
                              size: isIOS ? 24 : 30,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              player.togglePlayPause();
                            },
                          ),
                        IconButton(
                          icon: Icon(
                            isIOS
                                ? CupertinoIcons.forward_fill
                                : Icons.fast_forward_rounded,
                            size: isIOS ? 22 : 26,
                            color: Colors.white,
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            player.skipNext();
                          },
                        ),
                      ],
                    ),
                  ),
                  const Positioned(
                    left: 14,
                    right: 14,
                    bottom: 0,
                    child: _MiniProgressBar(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Isolated 2px progress hairline so only this widget repaints on position ticks.
class _MiniProgressBar extends StatelessWidget {
  const _MiniProgressBar();

  @override
  Widget build(BuildContext context) {
    final progress = context.select<PlayerController, double>((p) {
      final totalMs = p.duration.inMilliseconds;
      if (totalMs <= 0) return 0.0;
      return (p.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    });

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: progress,
          minHeight: 2,
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          valueColor: const AlwaysStoppedAnimation<Color>(
            PulseTheme.accentSoft,
          ),
        ),
      ),
    );
  }
}
