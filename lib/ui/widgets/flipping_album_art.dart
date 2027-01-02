import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

/// 3-Stage Apple Music–style 3D card-flip album artwork transition.
///
/// 1. Shrink (anticipation): `1.0 → 0.85` (150ms, easeInOut), shadow softens.
/// 2. 3D Flip & edge-on swap: `0° → ±90°` (180ms, easeIn) → swap image at
///    midpoint (keeps previous artwork visible until decoded, never flashing
///    the grey music-note placeholder!) → `∓90° → 0°` (200ms, easeOut).
/// 3. Spring Zoom Back: `0.85 → 1.0` (220ms, gentle natural settle), restores
///    full drop shadow.
///
/// Rapid Next/Previous skips cleanly cancel and reset any in-progress flip.
class FlippingAlbumArt extends StatefulWidget {
  const FlippingAlbumArt({
    super.key,
    required this.url,
    required this.trackId,
    required this.direction,
    required this.isPlaying,
    this.borderRadius = 18,
    this.elevation = 18,
    this.fullBleed = false,
  });

  final String url;
  final String trackId;

  /// `+1` for Next (forward spin), `-1` for Previous (reverse spin).
  final int direction;
  final bool isPlaying;
  final double borderRadius;
  final double elevation;
  final bool fullBleed;

  @override
  State<FlippingAlbumArt> createState() => _FlippingAlbumArtState();
}

class _FlippingAlbumArtState extends State<FlippingAlbumArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  String _displayedUrl = '';
  String _displayedTrackId = '';
  String _pendingUrl = '';
  int _flipDir = 1;
  int _flipGen = 0;
  bool _swappedThisFlip = false;

  // Timeline weights totaling 750ms:
  // 0.00–0.20 (150ms): shrink 1.0 -> 0.85
  // 0.20–0.44 (180ms): rotateY 0 -> +90deg (or -90deg)
  // 0.44–0.706 (200ms): rotateY -90deg -> 0 (or +90deg -> 0)
  // 0.706–1.00 (220ms): spring settle 0.85 -> 1.0
  static const Duration _totalDuration = Duration(milliseconds: 750);
  static const double _tShrinkEnd = 150 / 750;
  static const double _tMidpoint = 330 / 750;
  static const double _tRotateEnd = 530 / 750;

  @override
  void initState() {
    super.initState();
    _displayedUrl = widget.url;
    _displayedTrackId = widget.trackId;
    _controller = AnimationController(vsync: this, duration: _totalDuration)
      ..addListener(_onTick);
  }

  @override
  void didUpdateWidget(covariant FlippingAlbumArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackId != _displayedTrackId ||
        (widget.url != _displayedUrl && widget.url != _pendingUrl)) {
      _startFlip(
        newTrackId: widget.trackId,
        newUrl: widget.url,
        direction: widget.direction >= 0 ? 1 : -1,
      );
    }
  }

  void _startFlip({
    required String newTrackId,
    required String newUrl,
    required int direction,
  }) {
    final gen = ++_flipGen;
    _flipDir = direction;
    _pendingUrl = newUrl;
    _displayedTrackId = newTrackId;
    _swappedThisFlip = false;

    // Preload new image silently — if it isn't ready yet, keep showing the
    // previous artwork rather than flashing a music-note placeholder!
    if (newUrl.isNotEmpty) {
      unawaited(_precacheAndSwapIfLate(newUrl, gen));
    }

    // Check reduced-motion accessibility setting.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _swappedThisFlip = true;
      if (newUrl.isNotEmpty) _displayedUrl = newUrl;
      _controller.value = 0;
      setState(() {});
      return;
    }

    _controller.stop();
    _controller.forward(from: 0.0);
  }

  Future<void> _precacheAndSwapIfLate(String url, int gen) async {
    try {
      await precacheImage(CachedNetworkImageProvider(url), context);
      if (!mounted || gen != _flipGen) return;
      if (_swappedThisFlip && _displayedUrl != url) {
        setState(() => _displayedUrl = url);
      }
    } catch (_) {}
  }

  void _onTick() {
    if (!_swappedThisFlip && _controller.value >= _tMidpoint) {
      _swappedThisFlip = true;
      if (_pendingUrl.isNotEmpty) {
        _displayedUrl = _pendingUrl;
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restingPlayScale =
        widget.fullBleed ? 1.0 : (widget.isPlaying ? 1.0 : 0.90);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        double scale = 1.0;
        double rotateY = 0.0;
        double shadowFactor = 1.0;

        if (_controller.isAnimating || t > 0) {
          if (widget.fullBleed) {
            // Keep full-bleed landscape poster strictly edge-to-edge (no hard shrunk edges!).
            final opacity = t < _tMidpoint
                ? 1.0 - (0.55 * Curves.easeIn.transform(t / _tMidpoint))
                : 0.45 + (0.55 * Curves.easeOut.transform((t - _tMidpoint) / (1.0 - _tMidpoint)));
            scale = t < _tMidpoint
                ? 1.0 + (0.03 * Curves.easeIn.transform(t / _tMidpoint))
                : 1.05 - (0.05 * Curves.easeOutCubic.transform((t - _tMidpoint) / (1.0 - _tMidpoint)));
            return ClipRect(
              child: Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: scale,
                  child: _buildImage(),
                ),
              ),
            );
          }
          if (t < _tShrinkEnd) {
            final p = Curves.easeInOut.transform(t / _tShrinkEnd);
            scale = 1.0 - (0.15 * p);
            shadowFactor = 1.0 - (0.55 * p);
          } else if (t < _tMidpoint) {
            final p = Curves.easeIn
                .transform((t - _tShrinkEnd) / (_tMidpoint - _tShrinkEnd));
            scale = 0.85;
            shadowFactor = 0.45;
            rotateY = _flipDir * (math.pi / 2) * p;
          } else if (t < _tRotateEnd) {
            final p = Curves.easeOut
                .transform((t - _tMidpoint) / (_tRotateEnd - _tMidpoint));
            scale = 0.85;
            shadowFactor = 0.45;
            rotateY = -_flipDir * (math.pi / 2) * (1.0 - p);
          } else {
            final raw = ((t - _tRotateEnd) / (1.0 - _tRotateEnd)).clamp(0.0, 1.0);
            // Gentle spring settle without excessive overshoot.
            final p = Curves.easeOutBack.transform(raw).clamp(0.0, 1.04);
            scale = 0.85 + (0.15 * p);
            shadowFactor = 0.45 + (0.55 * raw);
          }
        }

        final matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateY(rotateY);

        final elev = widget.fullBleed ? 0.0 : widget.elevation * shadowFactor;
        final radius = BorderRadius.circular(widget.fullBleed ? 0 : widget.borderRadius);

        return AnimatedScale(
          scale: restingPlayScale,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
          child: Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: Transform.scale(
              scale: scale,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: elev > 0.5
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.48 * shadowFactor),
                            blurRadius: elev * 2.2,
                            spreadRadius: elev * 0.12,
                            offset: Offset(0, elev * 0.9),
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: _buildImage(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildImage() {
    if (_displayedUrl.isEmpty) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2B2B31), Color(0xFF19191D)],
          ),
        ),
        child: Center(
          child: Icon(Icons.music_note_rounded, color: Colors.white38, size: 42),
        ),
      );
    }

    final img = CachedNetworkImage(
      imageUrl: _displayedUrl,
      fit: BoxFit.cover,
      alignment: Alignment.center,
      // Keep previous frame visible cleanly while loading — zero grey icon flash!
      useOldImageOnUrlChange: true,
      fadeInDuration: const Duration(milliseconds: 120),
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => const ColoredBox(color: Color(0xFF18181C)),
      errorWidget: (_, _, _) => const ColoredBox(color: Color(0xFF18181C)),
    );

    if (widget.fullBleed) return img;
    return AspectRatio(aspectRatio: 1, child: img);
  }
}
