import 'package:audio_service/audio_service.dart';

import '../core/utils/duration_formatter.dart';

/// Core immutable track metadata model used across Pulse.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    this.artworkUrl = '',
    this.duration = Duration.zero,
    this.artistId,
    this.albumId,
    this.isrc,
    this.source = 'deezer',
    this.youtubeVideoId,
    this.explicit = false,
    this.playedAt,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String artworkUrl;
  final Duration duration;
  final String? artistId;
  final String? albumId;
  final String? isrc;
  final String source;
  final String? youtubeVideoId;
  final bool explicit;
  final DateTime? playedAt;

  /// Canonical matching key for deduplication across APIs.
  String get canonicalKey => '${normalizeKey(artist)}::${normalizeKey(title)}';

  String get highResArtworkUrl {
    if (artworkUrl.isEmpty) return '';
    // Upgrade common Deezer/iTunes sizes to crisp 1000px square art when possible.
    if (artworkUrl.contains('mzstatic.com')) {
      return artworkUrl.replaceAll(
        RegExp(r'\d+x\d+bb\.(jpg|png|webp)'),
        '1000x1000bb.jpg',
      );
    }
    if (artworkUrl.contains('dzcdn.net')) {
      return artworkUrl
          .replaceAll('250x250', '1000x1000')
          .replaceAll('500x500', '1000x1000');
    }
    return artworkUrl;
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      title: title,
      artist: artist,
      album: album.isEmpty ? 'Zylo' : album,
      duration: duration > Duration.zero ? duration : null,
      artUri: highResArtworkUrl.isNotEmpty ? Uri.tryParse(highResArtworkUrl) : null,
      extras: {
        'source': source,
        'artistId': artistId,
        'albumId': albumId,
        'isrc': isrc,
        'youtubeVideoId': youtubeVideoId,
        'explicit': explicit,
      },
    );
  }

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
    String? artistId,
    String? albumId,
    String? isrc,
    String? source,
    String? youtubeVideoId,
    bool? explicit,
    DateTime? playedAt,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      duration: duration ?? this.duration,
      artistId: artistId ?? this.artistId,
      albumId: albumId ?? this.albumId,
      isrc: isrc ?? this.isrc,
      source: source ?? this.source,
      youtubeVideoId: youtubeVideoId ?? this.youtubeVideoId,
      explicit: explicit ?? this.explicit,
      playedAt: playedAt ?? this.playedAt,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'artwork_url': artworkUrl,
      'duration_ms': duration.inMilliseconds,
      'artist_id': artistId,
      'album_id': albumId,
      'source': source,
      'youtube_video_id': youtubeVideoId,
      'explicit': explicit ? 1 : 0,
    };
  }

  factory Track.fromDbMap(Map<String, Object?> map, {DateTime? playedAt}) {
    return Track(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'Unknown Track').toString(),
      artist: (map['artist'] ?? 'Unknown Artist').toString(),
      album: (map['album'] ?? '').toString(),
      artworkUrl: (map['artwork_url'] ?? '').toString(),
      duration: Duration(milliseconds: (map['duration_ms'] as int?) ?? 0),
      artistId: map['artist_id']?.toString(),
      albumId: map['album_id']?.toString(),
      isrc: map['isrc']?.toString(),
      source: (map['source'] ?? 'deezer').toString(),
      youtubeVideoId: map['youtube_video_id']?.toString(),
      explicit: ((map['explicit'] as int?) ?? 0) == 1,
      playedAt: playedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'artworkUrl': artworkUrl,
        'durationMs': duration.inMilliseconds,
        'artistId': artistId,
        'albumId': albumId,
        'isrc': isrc,
        'source': source,
        'youtubeVideoId': youtubeVideoId,
        'explicit': explicit,
      };

  factory Track.fromJson(Map<String, dynamic> json) {
    return Track(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Unknown Track').toString(),
      artist: (json['artist'] ?? 'Unknown Artist').toString(),
      album: (json['album'] ?? '').toString(),
      artworkUrl: (json['artworkUrl'] ?? '').toString(),
      duration: Duration(milliseconds: (json['durationMs'] as int?) ?? 0),
      artistId: json['artistId']?.toString(),
      albumId: json['albumId']?.toString(),
      isrc: json['isrc']?.toString(),
      source: (json['source'] ?? 'deezer').toString(),
      youtubeVideoId: json['youtubeVideoId']?.toString(),
      explicit: (json['explicit'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
