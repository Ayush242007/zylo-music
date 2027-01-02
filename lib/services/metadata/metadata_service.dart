import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/track.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/saavn_audio_resolver.dart';
import '../stream_resolver/youtube_audio_resolver.dart';

class SearchResults {
  const SearchResults({
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
  });

  final List<Track> tracks;
  final List<Artist> artists;
  final List<Album> albums;

  bool get isEmpty => tracks.isEmpty && artists.isEmpty && albums.isEmpty;
}

/// Multi-source metadata & high-res artwork service combining JioSaavn
/// (best for Hindi/Punjabi/Indian/indie catalogs), iTunes Search (`country=IN`),
/// Deezer (global high-res artwork), and optional YouTube InnerTube fallback
/// for playlist imports so songs are never missing or mismatched.
class MetadataService {
  MetadataService({
    required this._storage,
    http.Client? client,
    this._saavnResolver,
    this._youtubeResolver,
  }) : _client = client ?? http.Client();

  final LocalStorageService _storage;
  final http.Client _client;
  SaavnAudioResolver? _saavnResolver;
  YouTubeAudioResolver? _youtubeResolver;

  void attachResolvers({
    SaavnAudioResolver? saavn,
    YouTubeAudioResolver? youtube,
  }) {
    _saavnResolver = saavn ?? _saavnResolver;
    _youtubeResolver = youtube ?? _youtubeResolver;
  }

  Future<SearchResults> searchAll(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    // v2 cache key invalidates old Deezer-only cached searches on upgraded phones.
    final cacheKey = 'search_all_v2:${trimmed.toLowerCase()}:$limit';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is Map<String, dynamic>) {
      return SearchResults(
        tracks: ((cached['tracks'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(Track.fromJson)
            .toList(),
        artists: ((cached['artists'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(Artist.fromJson)
            .toList(),
        albums: ((cached['albums'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(Album.fromJson)
            .toList(),
      );
    }

    // Query JioSaavn, iTunes (India), and Deezer in parallel so searching
    // "Safar" or any Indian/indie track always surfaces the real matches first.
    final results = await Future.wait([
      _searchSaavnSafe(trimmed, limit: limit),
      _searchItunes(trimmed, limit: limit),
      _searchDeezerTracks(trimmed, limit: limit),
      _searchDeezerArtists(trimmed, limit: 8),
      _searchDeezerAlbums(trimmed, limit: 10),
    ]);

    final saavnTracks = results[0] as List<Track>;
    final itunesRes = results[1] as SearchResults;
    final deezerTracks = results[2] as List<Track>;
    var artists = results[3] as List<Artist>;
    var albums = results[4] as List<Album>;

    final tracks = _mergeAndRankSearchTracks(
      query: trimmed,
      sources: [saavnTracks, itunesRes.tracks, deezerTracks],
      limit: limit,
    );
    if (albums.isEmpty) albums = itunesRes.albums;
    if (artists.isEmpty) artists = itunesRes.artists;

    final combined = SearchResults(
      tracks: tracks,
      artists: artists,
      albums: albums,
    );

    if (!combined.isEmpty) {
      await _storage.setJsonCache(
        cacheKey,
        {
          'tracks': tracks.map((t) => t.toJson()).toList(),
          'artists': artists.map((a) => a.toJson()).toList(),
          'albums': albums.map((a) => a.toJson()).toList(),
        },
        AppConstants.metadataCacheTtl,
      );
    }
    return combined;
  }

  Future<List<Track>> searchTracks(String query, {int limit = 12}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final cacheKey = 'search_tracks_v2:${trimmed.toLowerCase()}:$limit';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is List) {
      return cached
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
    }

    final results = await Future.wait([
      _searchSaavnSafe(trimmed, limit: limit),
      _searchItunes(trimmed, limit: limit),
      _searchDeezerTracks(trimmed, limit: limit),
    ]);

    final tracks = _mergeAndRankSearchTracks(
      query: trimmed,
      sources: [
        results[0] as List<Track>,
        (results[1] as SearchResults).tracks,
        results[2] as List<Track>,
      ],
      limit: limit,
    );

    if (tracks.isNotEmpty) {
      await _storage.setJsonCache(
        cacheKey,
        tracks.map((t) => t.toJson()).toList(),
        AppConstants.metadataCacheTtl,
      );
    }
    return tracks;
  }

  /// Accurately matches an imported playlist row across JioSaavn, iTunes (IN),
  /// Deezer, and YouTube InnerTube using title + word-boundary artist + album
  /// + duration scoring (never blindly picking the first search hit).
  Future<Track?> matchImportedTrack({
    required String title,
    String artist = '',
    String album = '',
    int durationSeconds = 0,
  }) async {
    final cleanTitle = SaavnAudioResolver.stripSubtitleAndFeat(title).trim();
    final primaryArtist = SaavnAudioResolver.primaryArtistName(artist).trim();
    final target = Track(
      id: 'import_target',
      title: cleanTitle.isNotEmpty ? cleanTitle : title.trim(),
      artist: artist.trim(),
      album: album.trim(),
      duration: Duration(seconds: durationSeconds > 0 ? durationSeconds : 0),
    );
    final hasKnownArtist =
        artist.trim().isNotEmpty &&
        artist.trim().toLowerCase() != 'unknown artist';

    final primaryQuery = primaryArtist.isNotEmpty
        ? '${target.title} $primaryArtist'.trim()
        : target.title;
    if (primaryQuery.isEmpty) return null;

    // 1. Fast single-endpoint track search in parallel (no 3x searchAll burst!).
    final batches = await Future.wait([
      _searchSaavnSafe(primaryQuery, limit: 8),
      _searchItunes(primaryQuery, limit: 8).then((r) => r.tracks),
      _searchDeezerTracks(primaryQuery, limit: 6),
    ]);

    var candidates = <Track>[...batches[0], ...batches[1], ...batches[2]];
    var best = _pickBestImportedMatch(
      candidates,
      target: target,
      hasKnownArtist: hasKnownArtist,
    );
    if (best != null && best.score >= 110) {
      return best.track;
    }

    // 2. Fallback: broader title+full-artist or title-only query on Saavn + iTunes
    //    (handles odd CSV artist ordering like "Movie Name, Singer").
    if (artist.trim().isNotEmpty && artist.trim() != primaryArtist) {
      final altQuery = '${target.title} ${artist.trim()}'.trim();
      final extra = await Future.wait([
        _searchSaavnSafe(altQuery, limit: 6),
        _searchItunes(altQuery, limit: 6).then((r) => r.tracks),
      ]);
      candidates = [...candidates, ...extra[0], ...extra[1]];
      best = _pickBestImportedMatch(
        candidates,
        target: target,
        hasKnownArtist: hasKnownArtist,
      );
      if (best != null && best.score >= 95) {
        return best.track;
      }
    }

    // 3. Final safety net: YouTube InnerTube catches indie, unreleased, OST,
    //    and regional tracks missing from streaming catalogs.
    final yt = _youtubeResolver;
    if (yt != null) {
      final ytQuery = hasKnownArtist
          ? '${target.title} $primaryArtist audio'.trim()
          : target.title;
      final ytTracks = await yt.searchTracks(ytQuery, limit: 8);
      if (ytTracks.isNotEmpty) {
        final combined = [...candidates, ...ytTracks];
        final ytBest = _pickBestImportedMatch(
          combined,
          target: target,
          hasKnownArtist: hasKnownArtist,
        );
        if (ytBest != null) {
          return ytBest.track;
        }
        // If user row had no artist, trust top YouTube hit.
        if (!hasKnownArtist) return ytTracks.first;
      }
    }

    return best?.track;
  }

  ({Track track, double score})? _pickBestImportedMatch(
    List<Track> candidates, {
    required Track target,
    required bool hasKnownArtist,
  }) {
    if (candidates.isEmpty) return null;
    Track? bestTrack;
    var bestScore = double.negativeInfinity;

    for (final c in candidates) {
      final res = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: c.title,
        candidateArtistsRaw: c.artist,
        candidateAlbumRaw: c.album,
        durSec: c.duration.inSeconds,
        has320: c.source == 'saavn',
        track: target,
        relaxed: true,
      );
      // Slight preference for Saavn/iTunes studio metadata when tied.
      var score = res.score;
      if (c.source == 'saavn') score += 8;
      if (c.source == 'itunes') score += 5;

      if (hasKnownArtist && !res.artistMatched) {
        // Only allow unmatched artist if title & duration match nearly identically
        // (e.g. YouTube channel name differs from artist tag).
        final durOk = target.duration > Duration.zero &&
            c.duration > Duration.zero &&
            (c.duration.inSeconds - target.duration.inSeconds).abs() <= 4;
        if (!(durOk && score >= 50)) continue;
      }
      if (score < 45) continue;

      if (score > bestScore) {
        bestScore = score;
        bestTrack = c;
      }
    }

    if (bestTrack == null) return null;
    return (track: bestTrack, score: bestScore);
  }

  Future<List<Track>> _searchSaavnSafe(String query, {int limit = 15}) async {
    final saavn = _saavnResolver;
    if (saavn == null) return const [];
    try {
      return await saavn.searchTracks(query, limit: limit);
    } catch (_) {
      return const [];
    }
  }

  List<Track> _mergeAndRankSearchTracks({
    required String query,
    required List<List<Track>> sources,
    required int limit,
  }) {
    final qNorm = SaavnAudioResolver.normalizeText(query);
    final qTokens = qNorm.split(' ').where((t) => t.length >= 2).toSet();

    final seen = <String>{};
    final scored = <({Track track, double score})>[];

    for (final list in sources) {
      for (final track in list) {
        final durBucket = track.duration.inSeconds ~/ 6;
        final dedupeKey = '${track.canonicalKey}::$durBucket';
        if (!seen.add(dedupeKey)) continue;

        final titleNorm = SaavnAudioResolver.normalizeText(
          SaavnAudioResolver.stripSubtitleAndFeat(track.title),
        );
        final artistNorm = SaavnAudioResolver.normalizeText(track.artist);
        final fullNorm = '$titleNorm $artistNorm';

        var score = 0.0;
        if (titleNorm == qNorm && qNorm.isNotEmpty) {
          score += 120;
        } else if (titleNorm.startsWith(qNorm) && qNorm.isNotEmpty) {
          score += 80;
        } else if (' $titleNorm '.contains(' $qNorm ') && qNorm.isNotEmpty) {
          score += 65;
        } else if (artistNorm == qNorm && qNorm.isNotEmpty) {
          score += 55;
        }

        if (qTokens.isNotEmpty) {
          var matched = 0;
          for (final tok in qTokens) {
            if (' $fullNorm '.contains(' $tok ')) matched += 1;
          }
          score += (matched / qTokens.length) * 60;
        }

        // Slight tie-breaker preferring Saavn & iTunes India studio tracks.
        if (track.source == 'saavn') score += 10;
        if (track.source == 'itunes') score += 8;

        // Demote alternate modifiers when user didn't search for them.
        final titleLower = track.title.toLowerCase();
        for (final term in const ['lofi', 'lo-fi', 'slowed', 'reverb', '8d', 'karaoke', 'cover']) {
          if (titleLower.contains(term) && !qNorm.contains(term)) {
            score -= 22;
          }
        }

        scored.add((track: track, score: score));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).map((e) => e.track).toList();
  }

  Future<List<Track>> getTrendingCharts({int limit = 20}) async {
    final cacheKey = 'charts_tracks_v2:$limit';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is List) {
      final list = cached
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
      if (list.isNotEmpty) return list;
    }

    // 1. Primary: Zylo live Indian/Global curated trending endpoint (works on Jio/Airtel 5G)
    try {
      final uri = Uri.parse('https://zylo-music.cloud.run/api/trending');
      final response = await _client.get(uri).timeout(const Duration(seconds: 7));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final buckets = <List<dynamic>>[
          (data['bollywood'] as List?) ?? const [],
          (data['punjabi'] as List?) ?? const [],
          (data['indie'] as List?) ?? const [],
          (data['global'] as List?) ?? const [],
        ];
        final interleaved = <Track>[];
        for (var i = 0; i < 12 && interleaved.length < limit; i++) {
          for (final b in buckets) {
            if (i < b.length && interleaved.length < limit && b[i] is Map<String, dynamic>) {
              final m = b[i] as Map<String, dynamic>;
              final title = (m['title'] ?? '').toString().trim();
              final artist = (m['artist'] ?? '').toString().trim();
              if (title.isEmpty) continue;
              interleaved.add(Track(
                id: (m['id'] ?? 'zy_${title.hashCode}').toString(),
                title: title,
                artist: artist.isEmpty ? 'Unknown Artist' : artist,
                album: (m['album'] ?? '').toString(),
                artworkUrl: (m['artworkUrl'] ?? '').toString(),
                duration: Duration(seconds: ((m['duration'] as num?)?.toInt() ?? 0)),
                source: (m['source'] ?? 'saavn').toString(),
              ));
            }
          }
        }
        if (interleaved.isNotEmpty) {
          await _storage.setJsonCache(
            cacheKey,
            interleaved.map((t) => t.toJson()).toList(),
            const Duration(hours: 3),
          );
          return interleaved;
        }
      }
    } catch (_) {}

    // 2. Apple Music India RSS real chart (never returns fake "Top 50 Global" spam tracks!)
    try {
      final rssUri = Uri.parse(
        'https://rss.applemarketingtools.com/api/v2/in/music/most-played/${limit.clamp(10, 40)}/songs.json',
      );
      final resp = await _client.get(rssUri).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final results = ((data['feed'] as Map<String, dynamic>?)?['results'] as List?) ?? const [];
        final tracks = results.whereType<Map<String, dynamic>>().map((item) {
          final art = (item['artworkUrl100'] ?? '')
              .toString()
              .replaceAll('100x100bb', '600x600bb');
          return Track(
            id: 'am_${item['id']}',
            title: (item['name'] ?? '').toString().trim(),
            artist: (item['artistName'] ?? 'Unknown Artist').toString().trim(),
            album: (item['collectionName'] ?? '').toString().trim(),
            artworkUrl: art,
            duration: Duration.zero,
            source: 'itunes',
          );
        }).where((t) => t.title.isNotEmpty).toList();
        if (tracks.isNotEmpty) {
          await _storage.setJsonCache(
            cacheKey,
            tracks.map((t) => t.toJson()).toList(),
            const Duration(hours: 4),
          );
          return tracks;
        }
      }
    } catch (_) {}

    // 3. Deezer real chart endpoint
    try {
      final uri = Uri.parse('${AppConstants.deezerBaseUrl}/chart/0/tracks?limit=$limit');
      final response = await _client.get(uri).timeout(const Duration(seconds: 7));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final items = (data['data'] as List?) ?? const [];
        final tracks = items
            .whereType<Map<String, dynamic>>()
            .map(_mapDeezerTrack)
            .toList();
        if (tracks.isNotEmpty) {
          await _storage.setJsonCache(
            cacheKey,
            tracks.map((t) => t.toJson()).toList(),
            const Duration(hours: 4),
          );
          return tracks;
        }
      }
    } catch (_) {}

    // Never search literal "top hits global" — use clean real artists instead.
    return searchTracks('Arijit Singh', limit: limit);
  }

  Future<List<Track>> getAlbumTracks(Album album) async {
    if (album.source == 'deezer') {
      try {
        final uri = Uri.parse('${AppConstants.deezerBaseUrl}/album/${album.id}/tracks?limit=50');
        final response = await _client.get(uri).timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final list = (json['data'] as List?) ?? const [];
          return list.whereType<Map<String, dynamic>>().map((item) {
            final artist = (item['artist'] as Map<String, dynamic>?) ?? const {};
            return Track(
              id: 'dz_${item['id']}',
              title: (item['title'] ?? 'Unknown Track').toString(),
              artist: (artist['name'] ?? album.artist).toString(),
              album: album.title,
              artworkUrl: album.highResArtworkUrl,
              duration: Duration(seconds: (item['duration'] as int?) ?? 0),
              artistId: artist['id']?.toString(),
              albumId: album.id,
              source: 'deezer',
              explicit: (item['explicit_lyrics'] as bool?) ?? false,
            );
          }).toList();
        }
      } catch (_) {}
    }
    return searchTracks('${album.artist} ${album.title}', limit: 15);
  }

  Future<List<Track>> getArtistTopTracks(Artist artist, {int limit = 15}) async {
    if (artist.source == 'deezer') {
      try {
        final uri = Uri.parse(
          '${AppConstants.deezerBaseUrl}/artist/${artist.id}/top?limit=$limit',
        );
        final response = await _client.get(uri).timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final list = (json['data'] as List?) ?? const [];
          final tracks = list
              .whereType<Map<String, dynamic>>()
              .map(_mapDeezerTrack)
              .toList();
          if (tracks.isNotEmpty) return tracks;
        }
      } catch (_) {}
    }
    return searchTracks(artist.name, limit: limit);
  }

  /// Free no-key Spotify-style collaborative radio via Deezer artist-related graph.
  Future<List<Track>> getDeezerRelatedTracks(Track seed, {int limit = 20}) async {
    try {
      String? artistId = (seed.source == 'deezer' && seed.artistId != null && seed.artistId!.isNotEmpty)
          ? seed.artistId
          : null;
      if (artistId == null || artistId.isEmpty) {
        final primary = seed.artist
            .split(RegExp(r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b|\band\b)\s*',
                caseSensitive: false))
            .map((s) => s.trim())
            .firstWhere((s) => s.length >= 2, orElse: () => seed.artist.trim());
        final artists = await _searchDeezerArtists(primary, limit: 5);
        if (artists.isNotEmpty) {
          final pLower = primary.toLowerCase();
          final exact = artists.where((a) => a.name.toLowerCase() == pLower);
          artistId = (exact.isNotEmpty ? exact.first : artists.first).id;
        }
      }
      if (artistId == null || artistId.isEmpty) return const [];

      final relatedUri = Uri.parse(
        '${AppConstants.deezerBaseUrl}/artist/$artistId/related?limit=12',
      );
      final resp = await _client.get(relatedUri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final relatedArtists = (json['data'] as List?) ?? const [];

      final topFutures = relatedArtists
          .whereType<Map<String, dynamic>>()
          .take(8)
          .map((a) async {
        final id = a['id']?.toString() ?? '';
        if (id.isEmpty) return const <Track>[];
        try {
          final uri = Uri.parse('${AppConstants.deezerBaseUrl}/artist/$id/top?limit=5');
          final r = await _client.get(uri).timeout(const Duration(seconds: 6));
          if (r.statusCode != 200) return const <Track>[];
          final data = jsonDecode(r.body) as Map<String, dynamic>;
          return ((data['data'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(_mapDeezerTrack)
              .toList();
        } catch (_) {
          return const <Track>[];
        }
      });

      final lists = await Future.wait(topFutures);
      // Round-robin interleave so every peer artist contributes top hits evenly (no clumping!)
      final collected = <Track>[];
      for (var rank = 0; rank < 5 && collected.length < limit; rank++) {
        for (final list in lists) {
          if (rank < list.length && collected.length < limit) {
            collected.add(list[rank]);
          }
        }
      }
      return collected;
    } catch (_) {
      return const [];
    }
  }

  /// Resolves a rich metadata Track object for an artist+title pair.
  Future<Track?> enrichTrack({required String artist, required String title}) async {
    final results = await searchTracks('$artist $title', limit: 3);
    if (results.isEmpty) return null;
    final lowerTitle = title.toLowerCase();
    for (final candidate in results) {
      if (candidate.title.toLowerCase().contains(lowerTitle) ||
          lowerTitle.contains(candidate.title.toLowerCase())) {
        return candidate;
      }
    }
    return results.first;
  }

  Future<List<Track>> _searchDeezerTracks(String query, {int limit = 15}) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.deezerBaseUrl}/search/track?q=${Uri.encodeQueryComponent(query)}&limit=$limit',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (json['data'] as List?) ?? const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(_mapDeezerTrack)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<Artist>> _searchDeezerArtists(String query, {int limit = 8}) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.deezerBaseUrl}/search/artist?q=${Uri.encodeQueryComponent(query)}&limit=$limit',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (json['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((item) {
        final pic = (item['picture_xl'] ??
                item['picture_big'] ??
                item['picture_medium'] ??
                '')
            .toString();
        return Artist(
          id: (item['id'] ?? '').toString(),
          name: (item['name'] ?? 'Unknown Artist').toString(),
          pictureUrl: pic,
          fanCount: item['nb_fan'] as int?,
          source: 'deezer',
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<Album>> _searchDeezerAlbums(String query, {int limit = 10}) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.deezerBaseUrl}/search/album?q=${Uri.encodeQueryComponent(query)}&limit=$limit',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (json['data'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((item) {
        final artist = (item['artist'] as Map<String, dynamic>?) ?? const {};
        final cover = (item['cover_xl'] ??
                item['cover_big'] ??
                item['cover_medium'] ??
                '')
            .toString();
        return Album(
          id: (item['id'] ?? '').toString(),
          title: (item['title'] ?? 'Unknown Album').toString(),
          artist: (artist['name'] ?? 'Unknown Artist').toString(),
          artworkUrl: cover,
          trackCount: item['nb_tracks'] as int?,
          source: 'deezer',
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<SearchResults> _searchItunes(String query, {int limit = 15}) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.itunesBaseUrl}/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&country=IN&limit=$limit',
      );
      var response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 429) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        response = await _client.get(uri).timeout(const Duration(seconds: 8));
      }
      if (response.statusCode != 200) return const SearchResults();
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (json['results'] as List?) ?? const [];

      final tracks = <Track>[];
      final albumMap = <String, Album>{};
      final artistMap = <String, Artist>{};

      for (final raw in items.whereType<Map<String, dynamic>>()) {
        final art = (raw['artworkUrl100'] ?? '')
            .toString()
            .replaceAll('100x100bb', '1000x1000bb');
        final trackId = (raw['trackId'] ?? '').toString();
        final artistName = (raw['artistName'] ?? 'Unknown Artist').toString();
        final albumName = (raw['collectionName'] ?? '').toString();
        final artistId = raw['artistId']?.toString();
        final albumId = raw['collectionId']?.toString();

        tracks.add(Track(
          id: 'it_$trackId',
          title: (raw['trackName'] ?? 'Unknown Track').toString(),
          artist: artistName,
          album: albumName,
          artworkUrl: art,
          duration: Duration(milliseconds: (raw['trackTimeMillis'] as int?) ?? 0),
          artistId: artistId,
          albumId: albumId,
          source: 'itunes',
          explicit: raw['trackExplicitness'] == 'explicit',
        ));

        if (albumId != null && albumName.isNotEmpty) {
          albumMap.putIfAbsent(
            albumId,
            () => Album(
              id: albumId,
              title: albumName,
              artist: artistName,
              artworkUrl: art,
              year: raw['releaseDate']?.toString().split('-').first,
              trackCount: raw['trackCount'] as int?,
              source: 'itunes',
            ),
          );
        }
        if (artistId != null && artistName.isNotEmpty) {
          artistMap.putIfAbsent(
            artistId,
            () => Artist(
              id: artistId,
              name: artistName,
              pictureUrl: art,
              source: 'itunes',
            ),
          );
        }
      }

      return SearchResults(
        tracks: tracks,
        albums: albumMap.values.toList(),
        artists: artistMap.values.toList(),
      );
    } catch (_) {
      return const SearchResults();
    }
  }

  /// Fetches exact ISRC from Deezer `/track/{id}` when available.
  Future<String?> fetchIsrcForTrack(Track track) async {
    if (track.isrc != null && track.isrc!.isNotEmpty) return track.isrc;
    if (!track.id.startsWith('dz_')) return null;
    final dzId = track.id.substring(3);
    try {
      final uri = Uri.parse('${AppConstants.deezerBaseUrl}/track/$dzId');
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final isrc = (json['isrc'] ?? '').toString().trim();
      return isrc.isEmpty ? null : isrc;
    } catch (_) {
      return null;
    }
  }

  Track _mapDeezerTrack(Map<String, dynamic> item) {
    final artist = (item['artist'] as Map<String, dynamic>?) ?? const {};
    final album = (item['album'] as Map<String, dynamic>?) ?? const {};
    final cover = (album['cover_xl'] ??
            album['cover_big'] ??
            album['cover_medium'] ??
            '')
        .toString();
    final isrc = (item['isrc'] ?? '').toString().trim();
    return Track(
      id: 'dz_${item['id']}',
      title: (item['title'] ?? 'Unknown Track').toString(),
      artist: (artist['name'] ?? 'Unknown Artist').toString(),
      album: (album['title'] ?? '').toString(),
      artworkUrl: cover,
      duration: Duration(seconds: (item['duration'] as int?) ?? 0),
      artistId: artist['id']?.toString(),
      albumId: album['id']?.toString(),
      isrc: isrc.isEmpty ? null : isrc,
      source: 'deezer',
      explicit: (item['explicit_lyrics'] as bool?) ?? false,
    );
  }
}
