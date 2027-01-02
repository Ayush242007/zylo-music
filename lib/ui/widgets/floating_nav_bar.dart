import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/pulse_theme.dart';

class NavTabItem {
  const NavTabItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.iosIcon,
    required this.iosActiveIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final IconData iosIcon;
  final IconData iosActiveIcon;
}

/// Floating frosted-glass bottom navigation capsule matching Apple Music,
/// featuring an elastic "stretch-slide-snap" liquid pill indicator and a
/// lively zoom-tilt + ring-burst pop animation on the Search tab.
class FloatingNavBar extends StatefulWidget {
  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<NavTabItem> items = [
    NavTabItem(
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      iosIcon: CupertinoIcons.house,
      iosActiveIcon: CupertinoIcons.house_fill,
    ),
    NavTabItem(
      label: 'Discover',
      icon: Icons.explore_outlined,
      activeIcon: Icons.explore_rounded,
      iosIcon: CupertinoIcons.square_grid_2x2,
      iosActiveIcon: CupertinoIcons.square_grid_2x2_fill,
    ),
    NavTabItem(
      label: 'Library',
      icon: Icons.library_music_outlined,
      activeIcon: Icons.library_music_rounded,
      iosIcon: CupertinoIcons.music_albums,
      iosActiveIcon: CupertinoIcons.music_albums_fill,
    ),
    NavTabItem(
      label: 'Search',
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      iosIcon: CupertinoIcons.search,
      iosActiveIcon: CupertinoIcons.search,
    ),
  ];

  @override
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<FloatingNavBar>
    with TickerProviderStateMixin {
  late final AnimationController _pillCtrl;
  late final AnimationController _searchPopCtrl;

  double _fromIndex = 0;
  double _toIndex = 0;

  @override
  void initState() {
    super.initState();
    _fromIndex = widget.currentIndex.toDouble();
    _toIndex = widget.currentIndex.toDouble();
    _pillCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..value = 1.0;
    _searchPopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
  }

  @override
  void didUpdateWidget(covariant FloatingNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      // Retarget smoothly from the live visual midpoint on rapid taps.
      final currentVisual = _lerpValue(_pillCtrl.value);
      _fromIndex = currentVisual;
      _toIndex = widget.currentIndex.toDouble();
      _pillCtrl.forward(from: 0.0);
      if (widget.currentIndex == 3) {
        _searchPopCtrl.forward(from: 0.0);
      }
    }
  }

  double _lerpValue(double t) {
    final p = Curves.easeOutCubic.transform(t.clamp(0.0, 1.0));
    return _fromIndex + (_toIndex - _fromIndex) * p;
  }

  @override
  void dispose() {
    _pillCtrl.dispose();
    _searchPopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isIOS = Platform.isIOS || Platform.isMacOS;
    final blurSigma = isIOS ? 28.0 : 8.0;
    const count = 4;

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(PulseTheme.radiusCapsule),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              gradient: isIOS
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF2B2B32).withValues(alpha: 0.72),
                        const Color(0xFF151519).withValues(alpha: 0.78),
                      ],
                    )
                  : null,
              color: isIOS ? null : PulseTheme.glassFill,
              borderRadius: BorderRadius.circular(PulseTheme.radiusCapsule),
              border: Border.all(
                color: isIOS
                    ? Colors.white.withValues(alpha: 0.22)
                    : PulseTheme.glassBorder,
                width: isIOS ? 0.65 : 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final slotW = constraints.maxWidth / count;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Elastic "stretch-slide-snap" frosted glass pill
                    AnimatedBuilder(
                      animation: _pillCtrl,
                      builder: (context, _) {
                        final t = _pillCtrl.value;
                        final goingRight = _toIndex >= _fromIndex;
                        final leadP = Curves.easeOutQuart.transform(
                          (t / 0.56).clamp(0.0, 1.0),
                        );
                        final trailP = Curves.easeInOutCubic.transform(
                          ((t - 0.16) / 0.84).clamp(0.0, 1.0),
                        );

                        final startLeft = _fromIndex * slotW + 2;
                        final endLeft = _toIndex * slotW + 2;
                        final pillBaseW = slotW - 4;

                        double leftEdge;
                        double rightEdge;
                        if (goingRight) {
                          leftEdge = startLeft + (endLeft - startLeft) * trailP;
                          rightEdge = (startLeft + pillBaseW) +
                              ((endLeft + pillBaseW) - (startLeft + pillBaseW)) *
                                  leadP;
                        } else {
                          leftEdge = startLeft + (endLeft - startLeft) * leadP;
                          rightEdge = (startLeft + pillBaseW) +
                              ((endLeft + pillBaseW) - (startLeft + pillBaseW)) *
                                  trailP;
                        }

                        // Subtle elastic settle at the end of the snap.
                        final width = math.max(pillBaseW * 0.94, rightEdge - leftEdge);

                        return Positioned(
                          left: leftEdge,
                          top: 0,
                          bottom: 0,
                          width: width,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(alpha: isIOS ? 0.23 : 0.19),
                                  Colors.white.withValues(alpha: isIOS ? 0.10 : 0.08),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: isIOS ? 0.24 : 0.16),
                                width: 0.7,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: PulseTheme.accent.withValues(alpha: 0.16),
                                  blurRadius: 12,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),

                    // Foreground tab items
                    Row(
                      children: List.generate(FloatingNavBar.items.length, (index) {
                        final item = FloatingNavBar.items[index];
                        final selected = index == widget.currentIndex;
                        final isSearch = index == 3;
                        final iconData = isIOS
                            ? (selected ? item.iosActiveIcon : item.iosIcon)
                            : (selected ? item.activeIcon : item.icon);

                        return Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (isSearch) {
                                HapticFeedback.lightImpact();
                                _searchPopCtrl.forward(from: 0.0);
                              } else if (index != widget.currentIndex) {
                                HapticFeedback.selectionClick();
                              }
                              widget.onTap(index);
                            },
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // Crimson-white translucent ring burst on Search tap
                                if (isSearch)
                                  AnimatedBuilder(
                                    animation: _searchPopCtrl,
                                    builder: (context, _) {
                                      final v = _searchPopCtrl.value;
                                      if (v <= 0 || v >= 1) {
                                        return const SizedBox.shrink();
                                      }
                                      final ringScale = 0.45 + 1.45 * Curves.easeOutCubic.transform(v);
                                      final ringAlpha = (1.0 - v) * 0.72;
                                      return Transform.translate(
                                        offset: const Offset(0, -7),
                                        child: Transform.scale(
                                          scale: ringScale,
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: PulseTheme.accent
                                                    .withValues(alpha: ringAlpha),
                                                width: 2.0,
                                              ),
                                              color: PulseTheme.accent
                                                  .withValues(alpha: ringAlpha * 0.30),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),

                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (isSearch)
                                      AnimatedBuilder(
                                        animation: _searchPopCtrl,
                                        builder: (context, child) {
                                          final v = _searchPopCtrl.value;
                                          double scale = selected ? 1.08 : 1.0;
                                          double angle = 0.0;
                                          if (v > 0 && v < 1) {
                                            if (v < 0.38) {
                                              final p = Curves.easeOut.transform(v / 0.38);
                                              scale = 0.84 + 0.48 * p;
                                              angle = -0.28 * p;
                                            } else if (v < 0.72) {
                                              final p = Curves.easeInOut.transform((v - 0.38) / 0.34);
                                              scale = 1.32 - 0.36 * p;
                                              angle = -0.28 + 0.40 * p;
                                            } else {
                                              final p = Curves.easeOut.transform((v - 0.72) / 0.28);
                                              scale = 0.96 + 0.12 * p;
                                              angle = 0.12 * (1.0 - p);
                                            }
                                          }
                                          return Transform.rotate(
                                            angle: angle,
                                            child: Transform.scale(
                                              scale: scale,
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: Icon(
                                          iconData,
                                          size: isIOS ? 21 : 22,
                                          color: selected
                                              ? PulseTheme.accent
                                              : PulseTheme.textSecondary,
                                        ),
                                      )
                                    else
                                      AnimatedScale(
                                        scale: selected ? 1.08 : 1.0,
                                        duration: PulseTheme.fastDuration,
                                        curve: PulseTheme.springCurve,
                                        child: Icon(
                                          iconData,
                                          size: isIOS ? 21 : 22,
                                          color: selected
                                              ? PulseTheme.accent
                                              : PulseTheme.textSecondary,
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: selected
                                            ? PulseTheme.accent
                                            : PulseTheme.textSecondary,
                                        letterSpacing: -0.1,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
