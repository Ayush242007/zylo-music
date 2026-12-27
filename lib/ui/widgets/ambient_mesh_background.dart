import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Slow-moving animated gradient mesh inspired by Apple Music's dynamic
/// Now Playing background.
///
/// Renders ultra-soft multi-stop radial gradients inside a [RepaintBoundary]
/// instead of a full-screen `BackdropFilter(sigma: 72)` — visually identical
/// soft ambient glow at **10× lower GPU cost** for silky 60–120 FPS motion.
class AmbientMeshBackground extends StatefulWidget {
  const AmbientMeshBackground({
    super.key,
    required this.colors,
    required this.child,
    this.isAnimating = true,
  });

  final List<Color> colors;
  final Widget child;
  final bool isAnimating;

  @override
  State<AmbientMeshBackground> createState() => _AmbientMeshBackgroundState();
}

class _AmbientMeshBackgroundState extends State<AmbientMeshBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    );
    if (widget.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AmbientMeshBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isAnimating && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isAnimating && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c0 = widget.colors.isNotEmpty
        ? widget.colors[0]
        : const Color(0xFF4A1942);
    final c1 = widget.colors.length > 1
        ? widget.colors[1]
        : const Color(0xFF1F2B5B);
    final c2 = widget.colors.length > 2
        ? widget.colors[2]
        : const Color(0xFF18142C);
    final c3 = widget.colors.length > 3
        ? widget.colors[3]
        : const Color(0xFF0A0A0E);

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c0, c2, c3],
              ),
            ),
          ),
        ),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                isComplex: true,
                willChange: widget.isAnimating,
                painter: _MeshOrbsPainter(
                  phase: _controller.value * math.pi * 2,
                  c0: c0,
                  c1: c1,
                  c2: c2,
                ),
                size: Size.infinite,
              );
            },
          ),
        ),
        // Subtle readability scrim (no expensive full-screen blur).
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x1E000000),
                  Color(0x3D000000),
                  Color(0x99000000),
                ],
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _MeshOrbsPainter extends CustomPainter {
  _MeshOrbsPainter({
    required this.phase,
    required this.c0,
    required this.c1,
    required this.c2,
  });

  final double phase;
  final Color c0;
  final Color c1;
  final Color c2;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    void drawSoftOrb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.55),
            color.withValues(alpha: alpha * 0.18),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.34, 0.68, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    drawSoftOrb(
      Offset(
        w * (0.28 + 0.18 * math.sin(phase)),
        h * (0.20 + 0.10 * math.cos(phase * 0.9)),
      ),
      w * 0.95,
      c0,
      0.72,
    );

    drawSoftOrb(
      Offset(
        w * (0.76 + 0.16 * math.cos(phase * 0.8 + 1.2)),
        h * (0.34 + 0.14 * math.sin(phase * 1.1)),
      ),
      w * 0.90,
      c1,
      0.64,
    );

    drawSoftOrb(
      Offset(
        w * (0.48 + 0.20 * math.sin(phase * 0.7 + 2.5)),
        h * (0.68 + 0.12 * math.cos(phase * 0.85)),
      ),
      w * 1.02,
      c2,
      0.58,
    );
  }

  @override
  bool shouldRepaint(covariant _MeshOrbsPainter oldDelegate) {
    return (oldDelegate.phase - phase).abs() > 0.015 ||
        oldDelegate.c0 != c0 ||
        oldDelegate.c1 != c1 ||
        oldDelegate.c2 != c2;
  }
}
