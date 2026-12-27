import 'dart:math';

import '../../core/constants/app_constants.dart';
import '../../models/track.dart';
import '../metadata/metadata_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

/// 100% free, zero-API-key recommendation engine for "Top Picks For You"
/// and Infinite Autoplay.
///
/// Combines:
/// 1. Deezer public `artist/{id}/related` + top tracks (no key needed)
/// 2. Saavn / YouTube related tracks (great for Bollywood, Punjabi & indie)
/// 3. Local SQLite listening history weighting (play count + recency)
class RecommendationsService {
  RecommendationsService({
    required this._metadata,
    required this._streamResolver,
    required this._storage,
  });

  final MetadataService _metadata;
  final AudioSourceResolver _streamResolver;
  final LocalStorageService _storage;
  final Random _rng = Random();

  Future<List<Track>> getAutoplayNext({
    required Track seed,
    required Set<String> excludeIds,
    required Set<String> excludeCanonicalKeys,
    int limit = 8,
  }) async {
    // Query Deezer related + Saavn/YouTube related in parallel (zero API keys).
    final results = await Future.wait([
      _metadata.getDeezerRelatedTracks(seed, limit: limit + 4),
      _streamResolver.getRelatedTracks(seed, limit: limit + 2),
    ]);

    final candidates = <Track>[...results[0], ...results[1]];

    if (candidates.length < 4) {
      final charts = await _metadata.getTrendingCharts(limit: limit + 4);
      candidates.addAll(charts);
    }

    // Weight slightly toward listening history familiarity while keeping variety.
    final topArtists = await _storage.getTopArtists(limit: 8);
    final topArtistSet = topArtists.map((a) => a.toLowerCase()).toSet();

    final seenIds = <String>{...excludeIds, seed.id};
    final seenKeys = <String>{...excludeCanonicalKeys, seed.canonicalKey};
    final filtered = <Track>[];

    for (final track in candidates) {
      if (seenIds.contains(track.id) || seenKeys.contains(track.canonicalKey)) {
        continue;
      }
      seenIds.add(track.id);
      seenKeys.add(track.canonicalKey);
      filtered.add(track);
    }

    filtered.sort((a, b) {
      final aBoost = topArtistSet.contains(a.artist.toLowerCase()) ? 1 : 0;
      final bBoost = topArtistSet.contains(b.artist.toLowerCase()) ? 1 : 0;
      if (aBoost != bBoost) return bBoost.compareTo(aBoost);
      return _rng.nextInt(3) - 1;
    });

    return filtered.take(limit).toList();
  }

  /// Builds "Top Picks For You" seeded from recently played artists/tracks.
  Future<List<Track>> getTopPicksForYou({int limit = 16}) async {
    final recent = await _storage.getRecentlyPlayed(limit: 12);
    if (recent.isEmpty) {
      return _metadata.getTrendingCharts(limit: limit);
    }

    final topArtists = await _storage.getTopArtists(limit: 3);
    final picks = <Track>[];
    final seenKeys = recent.map((t) => t.canonicalKey).toSet();

    final futures = <Future<List<Track>>>[
      _metadata.getDeezerRelatedTracks(recent.first, limit: limit),
      if (topArtists.isNotEmpty)
        _metadata.searchTracks(topArtists.first, limit: 8),
    ];

    final lists = await Future.wait(futures);
    for (final list in lists) {
      for (final track in list) {
        if (seenKeys.add(track.canonicalKey)) picks.add(track);
      }
    }

    if (picks.length < 6) {
      final charts = await _metadata.getTrendingCharts(limit: limit);
      for (final track in charts) {
        if (seenKeys.add(track.canonicalKey)) picks.add(track);
      }
    }

    return picks.take(limit).toList();
  }

  /// Tracks for a curated Mood/Genre preset using Deezer/iTunes public search.
  Future<List<Track>> getMoodTracks(MoodPreset preset, {int limit = 16}) {
    return _metadata.searchTracks(preset.query, limit: limit);
  }
}
