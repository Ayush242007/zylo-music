import 'package:material_ui/material_ui.dart';

/// Mood/genre chip preset for Home and Discover tabs.
class MoodPreset {
  const MoodPreset({
    required this.id,
    required this.label,
    required this.query,
    required this.subtitle,
    required this.gradient,
    required this.icon,
  });

  final String id;
  final String label;
  final String query;
  final String subtitle;
  final List<Color> gradient;
  final IconData icon;
}

class AppConstants {
  AppConstants._();

  static const String appName = 'Zylo';
  static const String appVersion = '1.2.1';
  static const String creatorSignature = 'ayushtarani';
  static const String githubRepo = 'Ayush242007/zylo-music';
  static const String lrclibUserAgent =
      'ZyloPersonalPlayer/1.0 (by ayushtarani)';
  static const String audioStreamUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const String deezerBaseUrl = 'https://api.deezer.com';
  static const String itunesBaseUrl = 'https://itunes.apple.com';
  static const String lrclibBaseUrl = 'https://lrclib.net/api';

  // SharedPreferences keys
  static const String prefAudioQuality = 'zylo_audio_quality';
  static const String prefSmartAutoplay = 'zylo_smart_autoplay';
  static const String prefCrossfadeEnabled = 'zylo_crossfade_enabled';
  static const String prefCrossfadeDurationSeconds =
      'zylo_crossfade_duration_seconds';
  static const String prefSeamlessManualSkip = 'zylo_seamless_manual_skip';
  static const String prefQualitySettingsJson = 'zylo_quality_settings_json';
  static const String prefMonitoringConsentAccepted =
      'zylo_monitoring_consent_accepted';
  static const String prefPreloadNextSongs = 'zylo_preload_next_songs';
  static const String prefSkippedUpdateVersion = 'zylo_skipped_update_version';
  static const String prefTasteProfileJson = 'zylo_taste_profile_v1';
  static const String prefShuffleEnabled = 'zylo_shuffle_enabled';

  // Cache TTLs
  static const Duration metadataCacheTtl = Duration(hours: 24);
  static const Duration lyricsCacheTtl = Duration(days: 14);
  static const Duration streamUrlCacheTtl = Duration(minutes: 45);

  // Playback behavior
  static const int maxStreamResolveRetries = 1;
  static const int autoplayPrefetchThreshold = 6;
  static const int preloadUpcomingCount = 2;
  static const int preloadMaxCacheBytes = 48 * 1024 * 1024;

  // Curated mood/genre presets
  static const List<MoodPreset> moodPresets = [
    MoodPreset(
      id: 'bollywood_chill',
      label: 'Bollywood Chill',
      query: 'bollywood chill acoustic',
      subtitle: 'Soft Hindi melodies & late-evening acoustic vibes',
      gradient: [Color(0xFF7B2FF7), Color(0xFFF107A3)],
      icon: Icons.nightlight_round,
    ),
    MoodPreset(
      id: 'lofi',
      label: 'Lo-Fi',
      query: 'lofi chill beats',
      subtitle: 'Warm dusty beats for deep focus & unwinding',
      gradient: [Color(0xFF1A2980), Color(0xFF26D0CE)],
      icon: Icons.headphones_rounded,
    ),
    MoodPreset(
      id: 'workout',
      label: 'Workout',
      query: 'workout gym hits',
      subtitle: 'High-energy anthems to keep your pace sharp',
      gradient: [Color(0xFFFF416C), Color(0xFFFF4B2B)],
      icon: Icons.bolt_rounded,
    ),
    MoodPreset(
      id: 'indie',
      label: 'Indie',
      query: 'indie alternative hits',
      subtitle: 'Fresh guitars, honest vocals & dreamy synths',
      gradient: [Color(0xFF11998E), Color(0xFF38EF7D)],
      icon: Icons.graphic_eq_rounded,
    ),
    MoodPreset(
      id: 'late_night_drive',
      label: 'Late Night Drive',
      query: 'late night drive synthwave',
      subtitle: 'Neon basslines & atmospheric highway grooves',
      gradient: [Color(0xFF0F2027), Color(0xFF2C5364)],
      icon: Icons.directions_car_rounded,
    ),
    MoodPreset(
      id: 'punjabi_hits',
      label: 'Punjabi Hits',
      query: 'punjabi top hits',
      subtitle: 'Chart-topping Punjabi hooks & infectious beats',
      gradient: [Color(0xFFF7971E), Color(0xFFFFD200)],
      icon: Icons.local_fire_department_rounded,
    ),
  ];
}
