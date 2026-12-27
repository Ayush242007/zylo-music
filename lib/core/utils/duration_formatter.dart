/// Duration and text normalization helpers.
String formatDuration(Duration? duration) {
  if (duration == null || duration.isNegative) return '0:00';
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final minStr = minutes.toString().padLeft(2, '0');
    return '$hours:$minStr:$secStr';
  }
  return '$minutes:$secStr';
}

String formatRemainingDuration(Duration position, Duration? total) {
  if (total == null || total <= Duration.zero) return '-0:00';
  final remaining = total - position;
  if (remaining.isNegative) return '-0:00';
  return '-${formatDuration(remaining)}';
}

/// Normalizes text for matching/deduplication across APIs.
String normalizeKey(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'\(feat\.?[^)]*\)'), '')
      .replaceAll(RegExp(r'\[feat\.?[^\]]*\]'), '')
      .replaceAll(RegExp(r'feat\.?.*$'), '')
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
