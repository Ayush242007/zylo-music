import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../audio/pulse_audio_handler.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';
import '../../core/utils/duration_formatter.dart';
import '../../models/lyric_line.dart';
import '../../models/track.dart';
import '../../services/offline/offline_vault_service.dart';
import '../../services/stream_resolver/audio_source_resolver.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/album_art.dart';
import '../widgets/ambient_mesh_background.dart';
import '../widgets/flipping_album_art.dart';
import '../widgets/synced_lyrics_view.dart';
import '../widgets/up_next_sheet.dart';

/// Full-screen Apple Music–style Now Playing sheet.
/// Uses fine-grained `context.select` slices so artwork, background, and buttons
/// never rebuild on position timer ticks.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuart,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );
  }

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  bool _showLyrics = false;
  bool _manualLandscape = false;
  double _dismissDragOffset = 0;
  int _flipDirection = 1;
  String? _lastTrackId;
  int _lastQueueIndex = -1;

  void _syncTrackDirectionAndPreload(BuildContext context, PlayerController player, Track track) {
    final idx = player.currentIndex;
    if (track.id != _lastTrackId) {
      if (_lastQueueIndex >= 0 && idx != _lastQueueIndex) {
        _flipDirection = idx < _lastQueueIndex ? -1 : 1;
      }
      _lastTrackId = track.id;
      _lastQueueIndex = idx;
      // Preload adjacent cover art silently so flipping never flashes a placeholder.
      final q = player.queue;
      for (final neighbor in [idx + 1, idx - 1, idx + 2]) {
        if (neighbor >= 0 && neighbor < q.length) {
          final url = q[neighbor].highResArtworkUrl;
          if (url.isNotEmpty) {
            precacheImage(CachedNetworkImageProvider(url), context);
          }
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (!Platform.isMacOS) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  @override
  void dispose() {
    if (!Platform.isMacOS) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    }
    super.dispose();
  }

  void _toggleLandscapeMode() {
    HapticFeedback.selectionClick();
    final next = !_manualLandscape;
    setState(() => _manualLandscape = next);
    if (!Platform.isMacOS) {
      SystemChrome.setPreferredOrientations(
        next
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [
                DeviceOrientation.portraitUp,
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerController, Track?>((p) => p.currentTrack);
    final ambientColors =
        context.select<PlayerController, List<Color>>((p) => p.ambientColors);
    final isPlaying = context.select<PlayerController, bool>((p) => p.isPlaying);
    final isLoading = context.select<PlayerController, bool>((p) => p.isLoading);
    final shuffleEnabled =
        context.select<PlayerController, bool>((p) => p.shuffleEnabled);
    final repeatMode =
        context.select<PlayerController, RepeatModeOption>((p) => p.repeatMode);
    final autoplayEnabled =
        context.select<PlayerController, bool>((p) => p.autoplayEnabled);
    final errorMessage =
        context.select<PlayerController, String?>((p) => p.errorMessage);
    final player = context.read<PlayerController>();
    final lib = context.read<LibraryController>();

    if (track == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ),
      );
    }

    final isLiked = context.select<LibraryController, bool>(
      (l) => l.isLiked(track.id),
    );
    _syncTrackDirectionAndPreload(context, player, track);

    final isIOS = Platform.isIOS || Platform.isMacOS;
    final size = MediaQuery.sizeOf(context);
    final isLandscapeLayout = size.width > size.height * 1.06;
    final dragCornerRadius =
        isIOS ? (_dismissDragOffset / 260.0).clamp(0.0, 1.0) * 36.0 : 0.0;

    return GestureDetector(
      onVerticalDragUpdate: (details) {
        if (!_showLyrics && details.delta.dy > 0) {
          setState(() {
            _dismissDragOffset =
                (_dismissDragOffset + details.delta.dy).clamp(0.0, 260.0);
          });
        }
      },
      onVerticalDragEnd: (details) {
        if (_dismissDragOffset > 95 || (details.primaryVelocity ?? 0) > 650) {
          HapticFeedback.lightImpact();
          Navigator.pop(context);
        } else {
          setState(() => _dismissDragOffset = 0);
        }
      },
      child: Transform.translate(
        offset: Offset(0, _dismissDragOffset),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(dragCornerRadius),
          ),
          child: Scaffold(
          backgroundColor: Colors.black,
          body: AmbientMeshBackground(
            colors: ambientColors,
            isAnimating: isPlaying && !_showLyrics,
            child: isLandscapeLayout
                ? _buildLandscapeBody(
                    context: context,
                    track: track,
                    isLiked: isLiked,
                    isPlaying: isPlaying,
                    isLoading: isLoading,
                    shuffleEnabled: shuffleEnabled,
                    repeatMode: repeatMode,
                    autoplayEnabled: autoplayEnabled,
                    errorMessage: errorMessage,
                    player: player,
                    lib: lib,
                    isIOS: isIOS,
                  )
                : SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: 32,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              width: 40,
                              height: 4.5,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 0,
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Landscape Mode',
                              onPressed: _toggleLandscapeMode,
                              icon: Icon(
                                isIOS
                                    ? CupertinoIcons.rectangle_on_rectangle_angled
                                    : Icons.screen_rotation_rounded,
                                size: 19,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (_showLyrics)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 14, 14, 8),
                      child: Row(
                        children: [
                          AlbumArt(
                            url: track.highResArtworkUrl,
                            size: 46,
                            borderRadius: 9,
                            elevation: 6,
                          ),
                          const SizedBox(width: 12),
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
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => lib.toggleLike(track),
                            icon: Icon(
                              isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isLiked
                                  ? PulseTheme.accentSoft
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),

                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: _showLyrics
                          ? const _LyricsPanel(key: ValueKey('lyrics-panel'))
                          : Center(
                              key: const ValueKey('art-panel'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 30,
                                  vertical: 18,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 360,
                                    maxHeight: 360,
                                  ),
                                  child: FlippingAlbumArt(
                                    url: track.highResArtworkUrl,
                                    trackId: track.id,
                                    direction: _flipDirection,
                                    isPlaying: isPlaying,
                                    borderRadius: 18,
                                    elevation: 18,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),

                  if (!_showLyrics)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Row(
                        children: [
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 240),
                              transitionBuilder: (child, anim) => FadeTransition(
                                opacity: anim,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.14),
                                    end: Offset.zero,
                                  ).animate(CurvedAnimation(
                                    parent: anim,
                                    curve: Curves.easeOutCubic,
                                  )),
                                  child: child,
                                ),
                              ),
                              child: Column(
                                key: ValueKey('meta-${track.id}'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      fontSize: 17,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.mediumImpact();
                              lib.toggleLike(track);
                            },
                            icon: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              transitionBuilder: (child, anim) =>
                                  ScaleTransition(scale: anim, child: child),
                              child: Icon(
                                isLiked
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                key: ValueKey(isLiked),
                                color: isLiked
                                    ? PulseTheme.accentSoft
                                    : Colors.white.withValues(alpha: 0.8),
                                size: 26,
                              ),
                            ),
                          ),
                          _NowPlayingDownloadButton(track: track),
                          IconButton(
                            onPressed: () =>
                                showAddToPlaylistSheet(context, track),
                            icon: Icon(
                              Icons.playlist_add_rounded,
                              color: Colors.white.withValues(alpha: 0.8),
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 6, 28, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                errorMessage,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: player.play,
                              child: const Text(
                                'Retry',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Isolated scrubber widget so only slider+timers rebuild on tick.
                  const _PlaybackScrubber(),

                  const SizedBox(height: 12),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          iconSize: 24,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            player.toggleShuffle();
                          },
                          icon: Icon(
                            isIOS
                                ? CupertinoIcons.shuffle
                                : Icons.shuffle_rounded,
                            color: shuffleEnabled
                                ? PulseTheme.accentSoft
                                : Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                        IconButton(
                          iconSize: isIOS ? 36 : 44,
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            player.skipPrevious();
                          },
                          icon: Icon(
                            isIOS
                                ? CupertinoIcons.backward_fill
                                : Icons.fast_rewind_rounded,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(
                          width: 72,
                          height: 72,
                          child: isLoading
                              ? Center(
                                  child: isIOS
                                      ? const CupertinoActivityIndicator(
                                          color: Colors.white,
                                          radius: 16,
                                        )
                                      : const SizedBox(
                                          width: 34,
                                          height: 34,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 3,
                                          ),
                                        ),
                                )
                              : IconButton(
                                  iconSize: isIOS ? 54 : 64,
                                  padding: EdgeInsets.zero,
                                  onPressed: () {
                                    HapticFeedback.lightImpact();
                                    player.togglePlayPause();
                                  },
                                  icon: Icon(
                                    isIOS
                                        ? (isPlaying
                                            ? CupertinoIcons.pause_fill
                                            : CupertinoIcons.play_fill)
                                        : (isPlaying
                                            ? Icons.pause_circle_filled_rounded
                                            : Icons.play_circle_filled_rounded),
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                        IconButton(
                          iconSize: isIOS ? 36 : 44,
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            player.skipNext();
                          },
                          icon: Icon(
                            isIOS
                                ? CupertinoIcons.forward_fill
                                : Icons.fast_forward_rounded,
                            color: Colors.white,
                          ),
                        ),
                        IconButton(
                          iconSize: 24,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            player.cycleRepeatMode();
                          },
                          icon: Icon(
                            isIOS
                                ? (repeatMode == RepeatModeOption.one
                                    ? CupertinoIcons.repeat_1
                                    : CupertinoIcons.repeat)
                                : (repeatMode == RepeatModeOption.one
                                    ? Icons.repeat_one_rounded
                                    : Icons.repeat_rounded),
                            color: repeatMode != RepeatModeOption.off
                                ? PulseTheme.accentSoft
                                : Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 28, 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _ToggleIconPill(
                          icon: isIOS
                              ? CupertinoIcons.quote_bubble_fill
                              : Icons.lyrics_rounded,
                          active: _showLyrics,
                          tooltip: 'Synced Lyrics',
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showLyrics = !_showLyrics);
                          },
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isIOS
                                  ? CupertinoIcons.headphones
                                  : Icons.headphones_rounded,
                              size: 16,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              Platform.isMacOS
                                  ? 'MacBook'
                                  : (Platform.isIOS ? 'iPhone' : 'This Device'),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _ToggleIconPill(
                              icon: isIOS
                                  ? CupertinoIcons.infinite
                                  : Icons.all_inclusive_rounded,
                              active: autoplayEnabled,
                              tooltip: 'Infinite Autoplay',
                              onTap: () {
                                HapticFeedback.selectionClick();
                                player.setAutoplayEnabled(!autoplayEnabled);
                              },
                            ),
                            const SizedBox(width: 10),
                            _ToggleIconPill(
                              icon: isIOS
                                  ? CupertinoIcons.list_bullet
                                  : Icons.queue_music_rounded,
                              active: false,
                              tooltip: 'Playing Next',
                              onTap: () {
                                HapticFeedback.lightImpact();
                                showUpNextSheet(context);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${AppConstants.appName} • by ${AppConstants.creatorSignature}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.28),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
  Widget _buildLandscapeBody({
    required BuildContext context,
    required Track track,
    required bool isLiked,
    required bool isPlaying,
    required bool isLoading,
    required bool shuffleEnabled,
    required RepeatModeOption repeatMode,
    required bool autoplayEnabled,
    required String? errorMessage,
    required PlayerController player,
    required LibraryController lib,
    required bool isIOS,
  }) {
    final media = MediaQuery.of(context);
    final rightPad = media.padding.right > 0 ? media.padding.right : 24.0;
    final topPad = media.padding.top > 0 ? media.padding.top : 10.0;
    final bottomPad = media.padding.bottom > 0 ? media.padding.bottom : 14.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final artWidth = w * 0.48;

        return Stack(
          fit: StackFit.expand,
          children: [
            // Full-bleed left-side album artwork softly feathered into the right ambient mesh.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: artWidth,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Colors.white,
                    Colors.white,
                    Color(0x88FFFFFF),
                    Colors.transparent,
                  ],
                  stops: [0.0, 0.54, 0.80, 1.0],
                ).createShader(rect),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 280),
                  opacity: _showLyrics ? 0.42 : 1.0,
                  child: FlippingAlbumArt(
                    url: track.highResArtworkUrl,
                    trackId: track.id,
                    direction: _flipDirection,
                    isPlaying: isPlaying,
                    fullBleed: true,
                    borderRadius: 0,
                    elevation: 0,
                  ),
                ),
              ),
            ),

            // Soft right-side frosted tint so white controls pop sharply over bright artwork.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.05),
                        Colors.black.withValues(alpha: 0.28),
                        Colors.black.withValues(alpha: 0.44),
                      ],
                      stops: const [0.0, 0.34, 0.52, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            // Right-side controls column — strictly right of the feathered poster.
            Positioned(
              left: w * 0.48,
              right: rightPad,
              top: topPad + 16,
              bottom: bottomPad + 6,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_showLyrics) ...[
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          child: const _LyricsPanel(
                            key: ValueKey('landscape-lyrics-panel'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ] else ...[
                      const Spacer(flex: 2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.45,
                                    shadows: [
                                      Shadow(
                                        color: Color(0x55000000),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.78),
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: -0.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: Colors.white.withValues(alpha: 0.14),
                            shape: const CircleBorder(),
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'More Options',
                              onPressed: () => _showLandscapeMoreSheet(
                                context: context,
                                track: track,
                                isLiked: isLiked,
                                shuffleEnabled: shuffleEnabled,
                                repeatMode: repeatMode,
                                autoplayEnabled: autoplayEnabled,
                                player: player,
                                lib: lib,
                                isIOS: isIOS,
                              ),
                              icon: Icon(
                                isIOS
                                    ? CupertinoIcons.ellipsis
                                    : Icons.more_horiz_rounded,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  errorMessage,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFFD180),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: player.play,
                                child: const Text(
                                  'Retry',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 6),
                      const _PlaybackScrubber(),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: isIOS ? 32 : 38,
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              player.skipPrevious();
                            },
                            icon: Icon(
                              isIOS
                                  ? CupertinoIcons.backward_fill
                                  : Icons.fast_rewind_rounded,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 24),
                          SizedBox(
                            width: 64,
                            height: 64,
                            child: isLoading
                                ? Center(
                                    child: isIOS
                                        ? const CupertinoActivityIndicator(
                                            color: Colors.white,
                                            radius: 15,
                                          )
                                        : const SizedBox(
                                            width: 30,
                                            height: 30,
                                            child: CircularProgressIndicator(
                                              color: Colors.white,
                                              strokeWidth: 3,
                                            ),
                                          ),
                                  )
                                : IconButton(
                                    iconSize: isIOS ? 46 : 56,
                                    padding: EdgeInsets.zero,
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      player.togglePlayPause();
                                    },
                                    icon: Icon(
                                      isIOS
                                          ? (isPlaying
                                              ? CupertinoIcons.pause_fill
                                              : CupertinoIcons.play_fill)
                                          : (isPlaying
                                              ? Icons.pause_circle_filled_rounded
                                              : Icons.play_circle_filled_rounded),
                                      color: Colors.white,
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 24),
                          IconButton(
                            iconSize: isIOS ? 32 : 38,
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              player.skipNext();
                            },
                            icon: Icon(
                              isIOS
                                  ? CupertinoIcons.forward_fill
                                  : Icons.fast_forward_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(flex: 1),
                    ],

                    // Bottom evenly-spaced Apple Music icon bar: Lyrics · Output · Queue
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _ToggleIconPill(
                            icon: isIOS
                                ? CupertinoIcons.quote_bubble_fill
                                : Icons.lyrics_rounded,
                            active: _showLyrics,
                            tooltip: 'Synced Lyrics',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _showLyrics = !_showLyrics);
                            },
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isIOS
                                    ? CupertinoIcons.headphones
                                    : Icons.headphones_rounded,
                                size: 17,
                                color: Colors.white.withValues(alpha: 0.70),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                Platform.isMacOS
                                    ? 'MacBook'
                                    : (Platform.isIOS ? 'iPhone' : 'This Device'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.70),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          _ToggleIconPill(
                            icon: isIOS
                                ? CupertinoIcons.list_bullet
                                : Icons.queue_music_rounded,
                            active: false,
                            tooltip: 'Playing Next',
                            onTap: () {
                              HapticFeedback.lightImpact();
                              showUpNextSheet(context);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Top centered grab handle & subtle rotate-back button.
            Positioned(
              top: topPad + 4,
              left: 0,
              right: rightPad,
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: Center(
                      child: GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 46,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.42),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Portrait Mode',
                      onPressed: _toggleLandscapeMode,
                      icon: Icon(
                        isIOS
                            ? CupertinoIcons.rectangle_on_rectangle
                            : Icons.screen_rotation_rounded,
                        size: 18,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _showLandscapeMoreSheet({
    required BuildContext context,
    required Track track,
    required bool isLiked,
    required bool shuffleEnabled,
    required RepeatModeOption repeatMode,
    required bool autoplayEnabled,
    required PlayerController player,
    required LibraryController lib,
    required bool isIOS,
  }) {
    HapticFeedback.lightImpact();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C20),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Wrap(
            children: [
              ListTile(
                leading: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked ? PulseTheme.accentSoft : Colors.white,
                ),
                title: Text(
                  isLiked ? 'Remove from Liked Songs' : 'Like Song',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  lib.toggleLike(track);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.playlist_add_rounded,
                  color: Colors.white,
                ),
                title: const Text(
                  'Add to Playlist',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  showAddToPlaylistSheet(context, track);
                },
              ),
              ListTile(
                leading: Icon(
                  isIOS ? CupertinoIcons.shuffle : Icons.shuffle_rounded,
                  color: shuffleEnabled ? PulseTheme.accentSoft : Colors.white,
                ),
                title: Text(
                  shuffleEnabled ? 'Shuffle: On' : 'Shuffle: Off',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  player.toggleShuffle();
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: Icon(
                  repeatMode == RepeatModeOption.one
                      ? (isIOS ? CupertinoIcons.repeat_1 : Icons.repeat_one_rounded)
                      : (isIOS ? CupertinoIcons.repeat : Icons.repeat_rounded),
                  color: repeatMode != RepeatModeOption.off
                      ? PulseTheme.accentSoft
                      : Colors.white,
                ),
                title: Text(
                  'Repeat: ${repeatMode.name}',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  player.cycleRepeatMode();
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: Icon(
                  isIOS ? CupertinoIcons.infinite : Icons.all_inclusive_rounded,
                  color: autoplayEnabled ? PulseTheme.accentSoft : Colors.white,
                ),
                title: Text(
                  autoplayEnabled ? 'Infinite Autoplay: On' : 'Infinite Autoplay: Off',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  player.setAutoplayEnabled(!autoplayEnabled);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LyricsPanel extends StatelessWidget {
  const _LyricsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final lyrics = context.select<PlayerController, LyricsResult>((p) => p.lyrics);
    final position = context.select<PlayerController, Duration>((p) => p.position);
    final isLoading =
        context.select<PlayerController, bool>((p) => p.isLyricsLoading);
    final player = context.read<PlayerController>();

    return SyncedLyricsView(
      lyrics: lyrics,
      position: position,
      isLoading: isLoading,
      onSeek: player.seek,
      onRetry: player.retryLyrics,
    );
  }
}

class _PlaybackScrubber extends StatefulWidget {
  const _PlaybackScrubber();

  @override
  State<_PlaybackScrubber> createState() => _PlaybackScrubberState();
}

class _PlaybackScrubberState extends State<_PlaybackScrubber> {
  double? _dragSeekValue;

  @override
  Widget build(BuildContext context) {
    final position =
        context.select<PlayerController, Duration>((p) => p.position);
    final totalDuration =
        context.select<PlayerController, Duration>((p) => p.duration);
    final isCrossfading =
        context.select<PlayerController, bool>((p) => p.isCrossfading);
    final mixingIntoTitle =
        context.select<PlayerController, String?>((p) => p.mixingIntoTitle);
    final player = context.read<PlayerController>();

    final totalMs = totalDuration.inMilliseconds;
    final currentMs = _dragSeekValue != null
        ? (_dragSeekValue! * totalMs).round()
        : position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    final displayPosition = Duration(milliseconds: currentMs);
    final sliderValue = totalMs > 0
        ? (_dragSeekValue ?? (currentMs / totalMs).clamp(0.0, 1.0))
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: sliderValue,
              onChanged: totalMs > 0
                  ? (v) => setState(() => _dragSeekValue = v)
                  : null,
              onChangeEnd: totalMs > 0
                  ? (v) {
                      player.seek(
                        Duration(milliseconds: (v * totalMs).round()),
                      );
                      setState(() => _dragSeekValue = null);
                    }
                  : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatDuration(displayPosition),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (isCrossfading)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: PulseTheme.accent.withValues(alpha: 0.34),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: PulseTheme.accentSoft.withValues(alpha: 0.72),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.graphic_eq_rounded,
                              size: 11,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                mixingIntoTitle != null &&
                                        mixingIntoTitle.isNotEmpty
                                    ? 'Mixing into $mixingIntoTitle…'
                                    : 'Mixing…',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Text(
                  formatRemainingDuration(displayPosition, totalDuration),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleIconPill extends StatelessWidget {
  const _ToggleIconPill({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: PulseTheme.fastDuration,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: active
                ? Colors.white.withValues(alpha: 0.24)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            icon,
            size: 21,
            color: active
                ? Colors.white
                : Colors.white.withValues(alpha: 0.68),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingDownloadButton extends StatelessWidget {
  const _NowPlayingDownloadButton({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final isDownloaded = context.select<OfflineVaultService, bool>(
      (v) => v.isDownloaded(track.id),
    );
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
        onPressed: () =>
            context.read<OfflineVaultService>().cancelDownload(track.id),
        icon: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            value: task.progress > 0 ? task.progress : null,
            strokeWidth: 2.2,
            color: PulseTheme.accentSoft,
            backgroundColor: Colors.white24,
          ),
        ),
      );
    }

    return IconButton(
      tooltip: isDownloaded ? 'Remove encrypted download' : 'Download encrypted',
      onPressed: () {
        final vault = context.read<OfflineVaultService>();
        final resolver = context.read<AudioSourceResolver>();
        final lib = context.read<LibraryController>();
        if (isDownloaded) {
          vault.deleteDownload(track.id);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Removed "${track.title}" from Offline Vault')),
          );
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
      icon: Icon(
        isDownloaded
            ? Icons.lock_rounded
            : Icons.download_for_offline_outlined,
        color: isDownloaded
            ? const Color(0xFF7CE8A6)
            : Colors.white.withValues(alpha: 0.8),
        size: 25,
      ),
    );
  }
}
