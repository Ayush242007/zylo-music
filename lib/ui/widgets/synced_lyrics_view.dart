import 'package:material_ui/material_ui.dart';

import '../../core/theme/pulse_theme.dart';
import '../../core/utils/lrc_parser.dart';
import '../../models/lyric_line.dart';

/// Full-screen flowing Apple Music–style time-synced lyrics view.
/// - Active line scales up, brightens in bold white, and auto-scrolls to center
/// - Inactive lines stay softly blurred and dimmed
/// - Tapping any line seeks playback straight to that timestamp
/// - Supports plain lyrics fallback and an Instrumental indicator
class SyncedLyricsView extends StatefulWidget {
  const SyncedLyricsView({
    super.key,
    required this.lyrics,
    required this.position,
    required this.isLoading,
    required this.onSeek,
    required this.onRetry,
  });

  final LyricsResult lyrics;
  final Duration position;
  final bool isLoading;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onRetry;

  @override
  State<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends State<SyncedLyricsView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastActiveIndex = -1;
  bool _userScrolling = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToActive(int activeIndex) {
    if (activeIndex < 0 || _userScrolling) return;
    final key = _lineKeys[activeIndex];
    final ctx = key?.currentContext;
    if (ctx == null) return;

    Scrollable.ensureVisible(
      ctx,
      alignment: 0.36,
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.2),
            SizedBox(height: 16),
            Text(
              'Fetching synced lyrics…',
              style: TextStyle(color: Colors.white70, fontSize: 15),
            ),
          ],
        ),
      );
    }

    if (widget.lyrics.isInstrumental) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.music_note_rounded,
                size: 46,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Instrumental',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Enjoy the soundscape.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 15,
              ),
            ),
          ],
        ),
      );
    }

    if (widget.lyrics.hasSynced) {
      final lines = widget.lyrics.syncedLines;
      final activeIndex = LrcParser.findActiveIndex(lines, widget.position);
      if (activeIndex != _lastActiveIndex) {
        _lastActiveIndex = activeIndex;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToActive(activeIndex);
        });
      }

      return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification &&
              notification.dragDetails != null) {
            _userScrolling = true;
          } else if (notification is ScrollEndNotification && _userScrolling) {
            Future.delayed(const Duration(seconds: 3), () {
              if (mounted) _userScrolling = false;
            });
          }
          return false;
        },
        child: ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0.0, 0.12, 0.88, 1.0],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: ListView.builder(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 120),
            itemCount: lines.length,
            itemBuilder: (context, index) {
              final line = lines[index];
              final isActive = index == activeIndex;
              final distance = activeIndex < 0 ? 3 : (index - activeIndex).abs();
              final opacity = isActive
                  ? 1.0
                  : (index < activeIndex ? 0.28 : (distance == 1 ? 0.50 : 0.30));

              final key = _lineKeys.putIfAbsent(index, GlobalKey.new);

              return GestureDetector(
                key: key,
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _userScrolling = false;
                  widget.onSeek(line.timestamp);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: AnimatedScale(
                    scale: isActive ? 1.04 : 0.98,
                    alignment: Alignment.centerLeft,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: opacity),
                        fontSize: isActive ? 29 : 24,
                        fontWeight:
                            isActive ? FontWeight.w800 : FontWeight.w700,
                        letterSpacing: -0.6,
                        height: 1.24,
                      ),
                      child: Text(line.text),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    if (widget.lyrics.hasPlain) {
      return ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.0, 0.08, 0.92, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(bottom: 18),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Lyrics (Unsynced)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                widget.lyrics.plainLyrics,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.48,
                  letterSpacing: -0.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lyrics_outlined,
            size: 46,
            color: Colors.white.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 14),
          Text(
            'Lyrics aren\'t available for this track yet.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 14),
          TextButton.icon(
            onPressed: widget.onRetry,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            label: const Text(
              'Try again',
              style: TextStyle(color: Colors.white),
            ),
            style: TextButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(PulseTheme.radiusCapsule),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
