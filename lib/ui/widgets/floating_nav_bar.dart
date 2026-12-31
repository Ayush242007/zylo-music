import 'dart:io';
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

/// Floating frosted-glass bottom navigation capsule matching Apple Music.
class FloatingNavBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isIOS = Platform.isIOS || Platform.isMacOS;
    final blurSigma = isIOS ? 28.0 : 8.0;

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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(items.length, (index) {
                final item = items[index];
                final selected = index == currentIndex;
                final iconData = isIOS
                    ? (selected ? item.iosActiveIcon : item.iosIcon)
                    : (selected ? item.activeIcon : item.icon);
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (index != currentIndex) {
                        HapticFeedback.selectionClick();
                      }
                      onTap(index);
                    },
                    child: AnimatedContainer(
                      duration: PulseTheme.fastDuration,
                      curve: PulseTheme.springCurve,
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.white.withValues(alpha: isIOS ? 0.14 : 0.11)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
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
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w500,
                              color: selected
                                  ? PulseTheme.accent
                                  : PulseTheme.textSecondary,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
