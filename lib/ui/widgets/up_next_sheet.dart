import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/audio_quality_settings.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import 'album_art.dart';

Future<void> showUpNextSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xF0151518),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => const _UpNextSheet(),
  );
}

class _UpNextSheet extends StatelessWidget {
  const _UpNextSheet();

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final queue = player.queue;
    final currentIndex = player.currentIndex;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Playing Next',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Hold and drag to reorder',
                          style: TextStyle(
                            color: PulseTheme.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Shuffle pill toggle
                  GestureDetector(
                    onTap: player.toggleShuffle,
                    child: AnimatedContainer(
                      duration: PulseTheme.fastDuration,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: player.shuffleEnabled
                            ? PulseTheme.accent.withValues(alpha: 0.24)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: player.shuffleEnabled
                              ? PulseTheme.accent
                              : Colors.white24,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.shuffle_rounded,
                            size: 16,
                            color: player.shuffleEnabled
                                ? PulseTheme.accentSoft
                                : Colors.white70,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Shuffle',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: player.shuffleEnabled
                                  ? Colors.white
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Infinite Autoplay pill toggle
                  GestureDetector(
                    onTap: () =>
                        player.setAutoplayEnabled(!player.autoplayEnabled),
                    child: AnimatedContainer(
                      duration: PulseTheme.fastDuration,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: player.autoplayEnabled
                            ? PulseTheme.accent.withValues(alpha: 0.24)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: player.autoplayEnabled
                              ? PulseTheme.accent
                              : Colors.white24,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.all_inclusive_rounded,
                            size: 16,
                            color: player.autoplayEnabled
                                ? PulseTheme.accentSoft
                                : Colors.white70,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Autoplay',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: player.autoplayEnabled
                                  ? Colors.white
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const _QueueTransitionsBar(),
            const Divider(height: 1),
            if (queue.isEmpty)
              const Expanded(
                child: Center(
                  child: Text(
                    'Your queue is empty',
                    style: TextStyle(color: PulseTheme.textSecondary),
                  ),
                ),
              )
            else
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: queue.length,
                  onReorderItem: player.reorderQueue,
                  proxyDecorator: (child, index, animation) {
                    return Material(
                      color: PulseTheme.surfaceHighlight,
                      borderRadius: BorderRadius.circular(14),
                      elevation: 10,
                      child: child,
                    );
                  },
                  itemBuilder: (context, index) {
                    final track = queue[index];
                    final isCurrent = index == currentIndex;
                    return Dismissible(
                      key: ValueKey('queue_${track.id}_$index'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        color: const Color(0xFFFF453A).withValues(alpha: 0.25),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          color: Color(0xFFFF453A),
                        ),
                      ),
                      onDismissed: (_) => player.removeFromQueue(index),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        leading: AlbumArt(
                          url: track.highResArtworkUrl,
                          size: 48,
                          borderRadius: 9,
                        ),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrent
                                ? PulseTheme.accent
                                : Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: PulseTheme.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isCurrent)
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: Icon(
                                  Icons.graphic_eq_rounded,
                                  color: PulseTheme.accent,
                                  size: 20,
                                ),
                              )
                            else if (player.preloadedTrackIds
                                .contains(track.id))
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: Tooltip(
                                  message: 'Ready in memory (instant skip)',
                                  child: Icon(
                                    Icons.bolt_rounded,
                                    color: Color(0xFF7CE8A6),
                                    size: 18,
                                  ),
                                ),
                              )
                            else if (player.preloadingTrackIds
                                .contains(track.id))
                              const Padding(
                                padding: EdgeInsets.only(right: 10),
                                child: SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: PulseTheme.accentSoft,
                                  ),
                                ),
                              ),
                            ReorderableDragStartListener(
                              index: index,
                              child: const Icon(
                                Icons.drag_handle_rounded,
                                color: Colors.white38,
                              ),
                            ),
                          ],
                        ),
                        onTap: () => player.jumpToQueueIndex(index),
                      ),
                    );
                  },
                ),
              ),
            if (player.isAutoplayLoading)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: PulseTheme.accentSoft,
                      ),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Finding similar songs…',
                      style: TextStyle(
                        color: PulseTheme.textSecondary,
                        fontSize: 12.5,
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
}

class _QueueTransitionsBar extends StatelessWidget {
  const _QueueTransitionsBar();

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final player = context.read<PlayerController>();
    final q = lib.qualitySettings;

    Future<void> update(AudioQualitySettings next) async {
      await lib.updateQualitySettings(next);
      player.updateQualitySettings(next);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: TransitionMode.values.map((mode) {
                final selected = q.transitionMode == mode;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(
                      mode.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : Colors.white70,
                      ),
                    ),
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    selectedColor: PulseTheme.accent.withValues(alpha: 0.42),
                    side: BorderSide(
                      color: selected ? PulseTheme.accent : Colors.white12,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => update(q.copyWith(transitionMode: mode)),
                  ),
                );
              }).toList(),
            ),
          ),
          if (q.transitionMode == TransitionMode.aiAutoMix)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  const Text(
                    'Mix:',
                    style: TextStyle(
                      color: PulseTheme.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ...AutoMixIntensity.values.map((intensity) {
                    final selected = q.autoMixIntensity == intensity;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onTap: () =>
                            update(q.copyWith(autoMixIntensity: intensity)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? Colors.white.withValues(alpha: 0.2)
                                : Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            intensity.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: selected ? Colors.white : Colors.white60,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
