/// Two-tier audio quality settings (Settings only; never exposed on Now Playing).
enum QualityTier {
  highQuality(
    'high_quality',
    'High Quality',
    'Best available official audio (Opus / high-bitrate AAC)',
    1,
  ),
  dataSaver(
    'data_saver',
    'Data Saver',
    'Lower bitrate audio-only stream to save mobile data',
    0,
  );

  const QualityTier(this.key, this.label, this.subtitle, this.rank);

  final String key;
  final String label;
  final String subtitle;
  final int rank;

  /// Migrates any previously saved lossless/hi_res_lossless value cleanly to [highQuality].
  static QualityTier fromKey(
    String? value, {
    QualityTier fallback = QualityTier.highQuality,
  }) {
    if (value == 'data_saver' || value == 'normal') {
      return QualityTier.dataSaver;
    }
    if (value == 'high_quality' ||
        value == 'high' ||
        value == 'lossless' ||
        value == 'hi_res_lossless') {
      return QualityTier.highQuality;
    }
    return fallback;
  }

  /// Caps this tier to [cap] if the admin enforced a quality limit.
  QualityTier clampTo(QualityTier? cap) {
    if (cap == null) return this;
    return rank > cap.rank ? cap : this;
  }
}

/// Playback transition style between consecutive tracks.
enum TransitionMode {
  off('off', 'Off', 'Standard track switch'),
  gapless('gapless', 'Gapless', 'Zero-gap transition with pre-buffering'),
  simpleCrossfade(
    'simple_crossfade',
    'Simple Crossfade',
    'Fixed equal-power overlap',
  ),
  aiAutoMix(
    'ai_automix',
    'AI AutoMix',
    'Tempo, energy, loudness & EQ-aware blending',
  );

  const TransitionMode(this.key, this.label, this.subtitle);

  final String key;
  final String label;
  final String subtitle;

  static TransitionMode fromKey(String? value) {
    return TransitionMode.values.firstWhere(
      (m) => m.key == value,
      orElse: () => TransitionMode.aiAutoMix,
    );
  }
}

enum AutoMixIntensity {
  subtle('subtle', 'Subtle', 0.6),
  balanced('balanced', 'Balanced', 1.0),
  djBlend('dj_blend', 'DJ Blend', 1.35);

  const AutoMixIntensity(this.key, this.label, this.durationMultiplier);

  final String key;
  final String label;
  final double durationMultiplier;

  static AutoMixIntensity fromKey(String? value) {
    return AutoMixIntensity.values.firstWhere(
      (i) => i.key == value,
      orElse: () => AutoMixIntensity.balanced,
    );
  }
}

/// Sound quality, transition, and download settings (source mode locked to Auto silently).
class AudioQualitySettings {
  const AudioQualitySettings({
    this.streamingQuality = QualityTier.highQuality,
    this.transitionMode = TransitionMode.aiAutoMix,
    this.crossfadeDurationSeconds = 6,
    this.autoMixIntensity = AutoMixIntensity.balanced,
    this.beatSyncEnabled = true,
    this.eqHandoffEnabled = true,
    this.wifiOnlyDownloads = true,
    this.serverQualityCap,
  });

  final QualityTier streamingQuality;
  final TransitionMode transitionMode;
  final int crossfadeDurationSeconds;
  final AutoMixIntensity autoMixIntensity;
  final bool beatSyncEnabled;
  final bool eqHandoffEnabled;
  final bool wifiOnlyDownloads;
  final QualityTier? serverQualityCap;

  QualityTier effectiveStreamingQuality({required bool onWifi}) =>
      streamingQuality.clampTo(serverQualityCap);

  QualityTier get effectiveDownloadQuality =>
      streamingQuality.clampTo(serverQualityCap);

  AudioQualitySettings copyWith({
    QualityTier? streamingQuality,
    TransitionMode? transitionMode,
    int? crossfadeDurationSeconds,
    AutoMixIntensity? autoMixIntensity,
    bool? beatSyncEnabled,
    bool? eqHandoffEnabled,
    bool? wifiOnlyDownloads,
    QualityTier? serverQualityCap,
    bool clearServerQualityCap = false,
  }) {
    return AudioQualitySettings(
      streamingQuality: streamingQuality ?? this.streamingQuality,
      transitionMode: transitionMode ?? this.transitionMode,
      crossfadeDurationSeconds:
          crossfadeDurationSeconds ?? this.crossfadeDurationSeconds,
      autoMixIntensity: autoMixIntensity ?? this.autoMixIntensity,
      beatSyncEnabled: beatSyncEnabled ?? this.beatSyncEnabled,
      eqHandoffEnabled: eqHandoffEnabled ?? this.eqHandoffEnabled,
      wifiOnlyDownloads: wifiOnlyDownloads ?? this.wifiOnlyDownloads,
      serverQualityCap: clearServerQualityCap
          ? null
          : (serverQualityCap ?? this.serverQualityCap),
    );
  }

  Map<String, dynamic> toJson() => {
        'streamingQuality': streamingQuality.key,
        'transitionMode': transitionMode.key,
        'crossfadeDurationSeconds': crossfadeDurationSeconds,
        'autoMixIntensity': autoMixIntensity.key,
        'beatSyncEnabled': beatSyncEnabled,
        'eqHandoffEnabled': eqHandoffEnabled,
        'wifiOnlyDownloads': wifiOnlyDownloads,
        'serverQualityCap': serverQualityCap?.key,
      };

  factory AudioQualitySettings.fromJson(Map<String, dynamic> json) {
    // Migrate legacy wifiQuality/mobileQuality/lossless keys cleanly.
    final rawQuality = (json['streamingQuality'] ??
            json['wifiQuality'] ??
            json['mobileQuality'])
        ?.toString();
    final capKey = json['serverQualityCap']?.toString();
    return AudioQualitySettings(
      streamingQuality: QualityTier.fromKey(rawQuality),
      transitionMode: TransitionMode.fromKey(json['transitionMode']?.toString()),
      crossfadeDurationSeconds:
          ((json['crossfadeDurationSeconds'] as int?) ?? 6).clamp(1, 12),
      autoMixIntensity:
          AutoMixIntensity.fromKey(json['autoMixIntensity']?.toString()),
      beatSyncEnabled: (json['beatSyncEnabled'] as bool?) ?? true,
      eqHandoffEnabled: (json['eqHandoffEnabled'] as bool?) ?? true,
      wifiOnlyDownloads: (json['wifiOnlyDownloads'] as bool?) ?? true,
      serverQualityCap: capKey != null && capKey.isNotEmpty
          ? QualityTier.fromKey(capKey)
          : null,
    );
  }
}
