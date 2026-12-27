import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';

/// A resolved playable audio stream.
class ResolvedAudioStream {
  ResolvedAudioStream({
    required this.uri,
    required this.videoId,
    required this.bitrateKbps,
    required this.codec,
    required this.resolvedAt,
    this.headers = const {},
    this.expiresAt,
    this.sourceLabel = 'auto',
    this.mimeType,
    this.isOffline = false,
  });

  final Uri uri;
  final String videoId;
  final int bitrateKbps;
  final String codec;
  final DateTime resolvedAt;
  final Map<String, String> headers;
  final DateTime? expiresAt;
  final String sourceLabel;
  final String? mimeType;
  final bool isOffline;

  ResolvedAudioStream copyWith({
    bool? isOffline,
    Uri? uri,
    Map<String, String>? headers,
  }) {
    return ResolvedAudioStream(
      uri: uri ?? this.uri,
      videoId: videoId,
      bitrateKbps: bitrateKbps,
      codec: codec,
      resolvedAt: resolvedAt,
      headers: headers ?? this.headers,
      expiresAt: expiresAt,
      sourceLabel: sourceLabel,
      mimeType: mimeType,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  bool get isExpired {
    if (isOffline) return false;
    final now = DateTime.now();
    if (expiresAt != null) {
      return now.isAfter(expiresAt!.subtract(const Duration(minutes: 3)));
    }
    return now.difference(resolvedAt) > const Duration(minutes: 45);
  }
}

/// Abstract audio resolution layer (always operates silently in Auto mode).
abstract class AudioSourceResolver {
  Future<ResolvedAudioStream> resolveStream(
    Track track, {
    required AudioQuality quality,
    QualityTier? qualityTier,
    bool forceRefresh = false,
    int attempt = 0,
  });

  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10});

  void invalidate(String trackId);

  void clearCache();

  void dispose();
}
