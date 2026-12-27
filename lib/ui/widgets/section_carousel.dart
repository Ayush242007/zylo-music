import 'package:material_ui/material_ui.dart';

import '../../core/theme/pulse_theme.dart';
import '../../models/track.dart';
import 'album_art.dart';

/// Apple Music–style horizontal artwork carousel.
class SectionCarousel extends StatelessWidget {
  const SectionCarousel({
    super.key,
    required this.title,
    required this.tracks,
    required this.onTrackTap,
    this.subtitle,
    this.onTrackLongPress,
    this.cardSize = 156,
  });

  final String title;
  final String? subtitle;
  final List<Track> tracks;
  final void Function(Track track, int index) onTrackTap;
  final void Function(Track track)? onTrackLongPress;
  final double cardSize;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: PulseTheme.textSecondary,
                      ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: cardSize + 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return GestureDetector(
                onTap: () => onTrackTap(track, index),
                onLongPress: onTrackLongPress != null
                    ? () => onTrackLongPress!(track)
                    : null,
                child: SizedBox(
                  width: cardSize,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AlbumArt(
                        url: track.highResArtworkUrl,
                        size: cardSize,
                        borderRadius: PulseTheme.radiusMedium,
                        elevation: 6,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PulseTheme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PulseTheme.textSecondary,
                          fontSize: 12.5,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
