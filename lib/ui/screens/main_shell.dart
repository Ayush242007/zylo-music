import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/player_controller.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/mini_player.dart';
import 'discover_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'now_playing_screen.dart';
import 'search_screen.dart';

/// Root Apple Music–style navigation shell with 4 tabs, floating frosted-glass
/// bottom capsule nav bar, and floating mini-player capsule right above it.
///
/// Intercepts the Android system Back button via [PopScope] to move the task to
/// the background cleanly (`moveTaskToBack(true)`) so music keeps playing.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const MethodChannel _systemChannel = MethodChannel('zylo/system');
  int _currentIndex = 0;

  static const List<Widget> _tabs = [
    HomeScreen(),
    DiscoverScreen(),
    LibraryScreen(),
    SearchScreen(),
  ];

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkLastCrash());
    }
  }

  Future<void> _checkLastCrash() async {
    try {
      final log = await _systemChannel.invokeMethod<String>('getLastCrash');
      if (log == null || log.trim().isEmpty || !mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1C1C1E),
          title: const Text(
            'Last Crash Report',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          content: SingleChildScrollView(
            child: SelectableText(
              log.trim(),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await _systemChannel.invokeMethod<void>('clearLastCrash');
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Clear'),
            ),
            FilledButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: log.trim()));
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Crash log copied')),
                  );
                }
              },
              child: const Text('Copy Log'),
            ),
          ],
        ),
      );
    } catch (_) {}
  }

  Future<void> _minimizeToBackground() async {
    if (!Platform.isAndroid) return;
    try {
      await _systemChannel.invokeMethod<bool>('moveTaskToBack');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<PlayerController, bool>((p) => p.hasTrack);
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _minimizeToBackground();
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            IndexedStack(
              index: _currentIndex,
              children: _tabs,
            ),

            // Subtle bottom fade gradient behind floating glass chrome
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 150 + bottomInset,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.65),
                        Colors.black.withValues(alpha: 0.90),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Floating mini-player + frosted glass bottom tab bar
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomInset + 12,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    transitionBuilder: (child, animation) => SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.35),
                        end: Offset.zero,
                      ).animate(CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      )),
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: hasTrack
                        ? Padding(
                            key: const ValueKey('mini-player'),
                            padding: const EdgeInsets.only(bottom: 10),
                            child: MiniPlayer(
                              onExpand: () => NowPlayingScreen.show(context),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('mini-empty')),
                  ),
                  FloatingNavBar(
                    currentIndex: _currentIndex,
                    onTap: (index) => setState(() => _currentIndex = index),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
