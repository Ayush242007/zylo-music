import '../../models/lyric_line.dart';

/// Parses LRC-formatted time-synced lyrics cleanly.
class LrcParser {
  LrcParser._();

  static final RegExp _timeTagRegex =
      RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
  static final RegExp _offsetRegex = RegExp(r'^\[offset:\s*(-?\d+)\s*\]$');

  static List<LyricLine> parse(String rawLrc) {
    if (rawLrc.trim().isEmpty) return const [];

    var offsetMs = 0;
    final parsed = <LyricLine>[];

    for (final rawLine in rawLrc.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final offsetMatch = _offsetRegex.firstMatch(line);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1) ?? '0') ?? 0;
        continue;
      }

      final matches = _timeTagRegex.allMatches(line).toList();
      if (matches.isEmpty) continue;

      final text = line.replaceAll(_timeTagRegex, '').trim();
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
        final fractionStr = match.group(3) ?? '0';
        final fractionMs = switch (fractionStr.length) {
          1 => (int.tryParse(fractionStr) ?? 0) * 100,
          2 => (int.tryParse(fractionStr) ?? 0) * 10,
          3 => int.tryParse(fractionStr) ?? 0,
          _ => 0,
        };

        final totalMs =
            (minutes * 60 * 1000) + (seconds * 1000) + fractionMs - offsetMs;
        final clampedMs = totalMs < 0 ? 0 : totalMs;

        // Keep empty lines only as quiet instrumental breathing markers? Skip blank noise.
        if (text.isNotEmpty) {
          parsed.add(LyricLine(
            timestamp: Duration(milliseconds: clampedMs),
            text: text,
          ));
        }
      }
    }

    parsed.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return parsed;
  }

  /// Binary search returning the index of the active lyric line at [position].
  /// Returns -1 if playback is before the first timestamped line.
  static int findActiveIndex(List<LyricLine> lines, Duration position) {
    if (lines.isEmpty) return -1;
    var low = 0;
    var high = lines.length - 1;
    var result = -1;

    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timestamp <= position) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }
}
