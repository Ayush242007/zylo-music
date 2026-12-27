enum AudioQuality {
  normal('normal', 'Data Saver', 'Lower bitrate audio stream'),
  high('high', 'High Quality', 'Best available official audio');

  const AudioQuality(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;

  static AudioQuality fromKey(String? value) {
    if (value == 'normal' || value == 'data_saver') {
      return AudioQuality.normal;
    }
    return AudioQuality.high;
  }
}

class AppSettings {
  const AppSettings({
    this.audioQuality = AudioQuality.high,
    this.smartAutoplay = true,
    this.crossfadeEnabled = true,
    this.crossfadeDurationSeconds = 6,
    this.seamlessManualSkip = true,
    this.preloadNextSongs = true,
  });

  final AudioQuality audioQuality;
  final bool smartAutoplay;
  final bool crossfadeEnabled;
  final int crossfadeDurationSeconds;
  final bool seamlessManualSkip;
  final bool preloadNextSongs;

  Duration get effectiveCrossfadeDuration => crossfadeEnabled
      ? Duration(seconds: crossfadeDurationSeconds.clamp(1, 12))
      : Duration.zero;

  AppSettings copyWith({
    AudioQuality? audioQuality,
    bool? smartAutoplay,
    bool? crossfadeEnabled,
    int? crossfadeDurationSeconds,
    bool? seamlessManualSkip,
    bool? preloadNextSongs,
  }) {
    return AppSettings(
      audioQuality: audioQuality ?? this.audioQuality,
      smartAutoplay: smartAutoplay ?? this.smartAutoplay,
      crossfadeEnabled: crossfadeEnabled ?? this.crossfadeEnabled,
      crossfadeDurationSeconds:
          crossfadeDurationSeconds ?? this.crossfadeDurationSeconds,
      seamlessManualSkip: seamlessManualSkip ?? this.seamlessManualSkip,
      preloadNextSongs: preloadNextSongs ?? this.preloadNextSongs,
    );
  }
}
