import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/pulse_theme.dart';

/// Crisp rounded square album artwork with subtle drop shadow and placeholder.
class AlbumArt extends StatelessWidget {
  const AlbumArt({
    super.key,
    required this.url,
    this.size,
    this.borderRadius = PulseTheme.radiusMedium,
    this.elevation = 0,
    this.isCircular = false,
  });

  final String url;
  final double? size;
  final double borderRadius;
  final double elevation;
  final bool isCircular;

  @override
  Widget build(BuildContext context) {
    final radius = isCircular
        ? BorderRadius.circular((size ?? 100) / 2)
        : BorderRadius.circular(borderRadius);

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = size != null ? (size! * dpr).round().clamp(96, 600) : null;

    final content = url.isEmpty
        ? _Placeholder(isCircular: isCircular)
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            memCacheWidth: cachePx,
            memCacheHeight: cachePx,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (_, _) => _Placeholder(isCircular: isCircular),
            errorWidget: (_, _, _) => _Placeholder(isCircular: isCircular),
          );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: elevation > 0
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: elevation * 2.2,
                  spreadRadius: elevation * 0.12,
                  offset: Offset(0, elevation * 0.9),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 1,
          child: content,
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.isCircular});
  final bool isCircular;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2B31), Color(0xFF19191D)],
        ),
      ),
      child: Center(
        child: Icon(
          isCircular ? Icons.person_rounded : Icons.music_note_rounded,
          color: PulseTheme.textTertiary.withValues(alpha: 0.7),
          size: 28,
        ),
      ),
    );
  }
}
