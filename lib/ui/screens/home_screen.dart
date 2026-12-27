import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_art.dart';
import '../widgets/section_carousel.dart';
import '../widgets/track_tile.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final player = context.read<PlayerController>();

    return RefreshIndicator(
      color: PulseTheme.accent,
      backgroundColor: PulseTheme.surfaceElevated,
      onRefresh: () async {
        await lib.refreshRecentlyPlayed();
        await lib.loadHomeFeeds();
      },
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 56, 16, 18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_greeting()} • ${AppConstants.appName}',
                          style: const TextStyle(
                            color: PulseTheme.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              'Home',
                              style: Theme.of(context).textTheme.displaySmall,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'by ${AppConstants.creatorSignature}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.30),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const CircleAvatar(
                      radius: 18,
                      backgroundColor: PulseTheme.surfaceElevated,
                      child: Icon(
                        Icons.settings_rounded,
                        size: 20,
                        color: PulseTheme.textPrimary,
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // Mood/Genre quick-pick chips
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: AppConstants.moodPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final preset = AppConstants.moodPresets[index];
                  final selected = lib.selectedMood.id == preset.id;
                  return ChoiceChip(
                    selected: selected,
                    onSelected: (_) => lib.selectMood(preset),
                    showCheckmark: false,
                    avatar: Icon(
                      preset.icon,
                      size: 16,
                      color: selected ? Colors.white : PulseTheme.textSecondary,
                    ),
                    label: Text(preset.label),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : PulseTheme.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                    backgroundColor: PulseTheme.surfaceElevated,
                    selectedColor: PulseTheme.accent,
                    side: BorderSide(
                      color: selected
                          ? PulseTheme.accent
                          : PulseTheme.glassBorder,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  );
                },
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 26)),

          // Jump Back In (compact 2-column grid of recently played tracks)
          if (lib.recentlyPlayed.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'Jump Back In',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid.builder(
                itemCount: lib.recentlyPlayed.take(6).length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 3.1,
                ),
                itemBuilder: (context, index) {
                  final track = lib.recentlyPlayed[index];
                  return _QuickPickCard(
                    track: track,
                    onTap: () => player.playQueue(
                      lib.recentlyPlayed,
                      initialIndex: index,
                    ),
                  );
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],

          // Loading indicator while initial feeds load
          if (lib.isHomeLoading && lib.trendingCharts.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(
                  child: CircularProgressIndicator(color: PulseTheme.accent),
                ),
              ),
            ),

          // Top Picks For You
          if (lib.topPicks.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionCarousel(
                title: 'Top Picks For You',
                subtitle: lib.recentlyPlayed.isNotEmpty
                    ? 'Seeded from your listening history'
                    : 'Fresh recommendations to get started',
                tracks: lib.topPicks,
                onTrackTap: (track, index) => player.playQueue(
                  lib.topPicks,
                  initialIndex: index,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 22)),
          ],

          // Selected Mood Carousel
          if (lib.isMoodLoading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: PulseTheme.accent,
                  ),
                ),
              ),
            )
          else if (lib.moodTracks.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionCarousel(
                title: lib.selectedMood.label,
                subtitle: lib.selectedMood.subtitle,
                tracks: lib.moodTracks,
                cardSize: 146,
                onTrackTap: (track, index) => player.playQueue(
                  lib.moodTracks,
                  initialIndex: index,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 22)),
          ],

          // Trending Charts list
          if (lib.trendingCharts.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Trending Charts',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    TextButton(
                      onPressed: () => player.playQueue(lib.trendingCharts),
                      child: const Text(
                        'Play All',
                        style: TextStyle(color: PulseTheme.accent),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: lib.trendingCharts.take(12).length,
              itemBuilder: (context, index) {
                final track = lib.trendingCharts[index];
                return TrackTile(
                  track: track,
                  indexNumber: index + 1,
                  onTap: () => player.playQueue(
                    lib.trendingCharts,
                    initialIndex: index,
                  ),
                );
              },
            ),
          ],

          // Clearance for floating mini-player + bottom tab bar
          const SliverToBoxAdapter(child: SizedBox(height: 170)),
        ],
      ),
    );
  }
}

class _QuickPickCard extends StatelessWidget {
  const _QuickPickCard({
    required this.track,
    required this.onTap,
  });

  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: PulseTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PulseTheme.hairline, width: 0.6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            AlbumArt(
              url: track.highResArtworkUrl,
              size: 56,
              borderRadius: 0,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
