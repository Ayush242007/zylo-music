class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    this.syncedLines = const [],
    this.plainLyrics = '',
    this.isInstrumental = false,
    this.source = 'lrclib',
  });

  final List<LyricLine> syncedLines;
  final String plainLyrics;
  final bool isInstrumental;
  final String source;

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasPlain => plainLyrics.trim().isNotEmpty;
  bool get isEmpty => !isInstrumental && !hasSynced && !hasPlain;
}
