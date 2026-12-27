import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

/// Lightweight, dependency-free dominant palette extractor using dart:ui.
/// Caches results in memory so album-art ambient backgrounds render smoothly.
class ColorExtractor {
  ColorExtractor._();

  static const List<Color> defaultPalette = [
    Color(0xFF4A1942),
    Color(0xFF1F2B5B),
    Color(0xFF18142C),
    Color(0xFF0A0A0E),
  ];

  static final Map<String, List<Color>> _cache = {};

  static List<Color>? getCached(String? url) {
    if (url == null || url.isEmpty) return null;
    return _cache[url];
  }

  static Future<List<Color>> extractFromUrl(String? url) async {
    if (url == null || url.isEmpty) return defaultPalette;
    final cached = _cache[url];
    if (cached != null) return cached;

    try {
      final provider = ResizeImage(
        CachedNetworkImageProvider(url),
        width: 48,
        height: 48,
      );
      final image = await _resolveImage(provider);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (byteData == null) return defaultPalette;

      final palette = _computePalette(byteData);
      if (_cache.length > 80) {
        _cache.remove(_cache.keys.first);
      }
      _cache[url] = palette;
      return palette;
    } catch (_) {
      return defaultPalette;
    }
  }

  static Future<ui.Image> _resolveImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(const ImageConfiguration());
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image.clone());
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(const Duration(seconds: 6));
  }

  static List<Color> _computePalette(ByteData bytes) {
    final data = bytes.buffer.asUint8List();
    // Bucket quantized hues weighted by saturation so vivid cover accents win.
    final buckets = <int, _ColorBucket>{};

    for (var i = 0; i + 3 < data.length; i += 4) {
      final a = data[i + 3];
      if (a < 180) continue;
      final r = data[i];
      final g = data[i + 1];
      final b = data[i + 2];

      final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
      if (hsl.lightness < 0.08 || hsl.lightness > 0.92) continue;

      final hueBucket = (hsl.hue / 24).floor();
      final weight = 0.25 + (hsl.saturation * 2.2) +
          (1.0 - (hsl.lightness - 0.45).abs() * 1.4).clamp(0.1, 1.0);

      final bucket = buckets.putIfAbsent(hueBucket, _ColorBucket.new);
      bucket.add(r, g, b, weight);
    }

    if (buckets.isEmpty) return defaultPalette;

    final sorted = buckets.values.toList()
      ..sort((a, b) => b.totalWeight.compareTo(a.totalWeight));

    Color tuneForAmbient(Color raw, double minSat, double targetLight) {
      final hsl = HSLColor.fromColor(raw);
      return hsl
          .withSaturation(math.max(minSat, math.min(0.85, hsl.saturation * 1.25)))
          .withLightness(targetLight.clamp(0.10, 0.42))
          .toColor();
    }

    final primary = tuneForAmbient(sorted[0].averageColor, 0.45, 0.34);
    final secondary = sorted.length > 1
        ? tuneForAmbient(sorted[1].averageColor, 0.38, 0.26)
        : HSLColor.fromColor(primary)
            .withHue((HSLColor.fromColor(primary).hue + 38) % 360)
            .withLightness(0.24)
            .toColor();
    final tertiary = sorted.length > 2
        ? tuneForAmbient(sorted[2].averageColor, 0.30, 0.18)
        : HSLColor.fromColor(primary)
            .withHue((HSLColor.fromColor(primary).hue - 32 + 360) % 360)
            .withLightness(0.17)
            .toColor();
    final deep = HSLColor.fromColor(primary)
        .withSaturation((HSLColor.fromColor(primary).saturation * 0.6).clamp(0.15, 0.5))
        .withLightness(0.08)
        .toColor();

    return [primary, secondary, tertiary, deep];
  }
}

class _ColorBucket {
  double rSum = 0;
  double gSum = 0;
  double bSum = 0;
  double totalWeight = 0;

  void add(int r, int g, int b, double weight) {
    rSum += r * weight;
    gSum += g * weight;
    bSum += b * weight;
    totalWeight += weight;
  }

  Color get averageColor {
    if (totalWeight == 0) return const Color(0xFF281C3E);
    return Color.fromARGB(
      255,
      (rSum / totalWeight).round().clamp(0, 255),
      (gSum / totalWeight).round().clamp(0, 255),
      (bSum / totalWeight).round().clamp(0, 255),
    );
  }
}
