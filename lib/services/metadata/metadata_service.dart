import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/track.dart';
import '../storage/local_storage_service.dart';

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

/// Primary metadata & high-res artwork service backed by Deezer's public API
/// (no key required) with automatic iTunes Search API fallback.
class MetadataService {
  MetadataService({
    required this._storage,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final LocalStorageService _storage;
  final http.Client _client;

  Future<SearchResults> searchAll(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    final cacheKey = 'search_all:${trimmed.toLowerCase()}:$limit';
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

    // Query Deezer tracks, artists, and albums in parallel.
    final results = await Future.wait([
      _searchDeezerTracks(trimmed, limit: limit),
      _searchDeezerArtists(trimmed, limit: 8),
      _searchDeezerAlbums(trimmed, limit: 10),
    ]);

    var tracks = results[0] as List<Track>;
    var artists = results[1] as List<Artist>;
    var albums = results[2] as List<Album>;

    // Fall back to iTunes Search API if Deezer returned nothing or failed.
    if (tracks.isEmpty) {
      final itunes = await _searchItunes(trimmed, limit: limit);
      tracks = itunes.tracks;
      if (albums.isEmpty) albums = itunes.albums;
      if (artists.isEmpty) artists = itunes.artists;
    }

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

    final cacheKey = 'search_tracks:${trimmed.toLowerCase()}:$limit';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is List) {
      return cached
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
    }

    var tracks = await _searchDeezerTracks(trimmed, limit: limit);
    if (tracks.isEmpty) {
      tracks = (await _searchItunes(trimmed, limit: limit)).tracks;
    }
    if (tracks.isNotEmpty) {
      await _storage.setJsonCache(
        cacheKey,
        tracks.map((t) => t.toJson()).toList(),
        AppConstants.metadataCacheTtl,
      );
    }
    return tracks;
  }

  Future<List<Track>> getTrendingCharts({int limit = 20}) async {
    final cacheKey = 'charts_tracks:$limit';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is List) {
      return cached
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
    }

    try {
      final uri = Uri.parse('${AppConstants.deezerBaseUrl}/chart/0/tracks?limit=$limit');
      final response = await _client.get(uri).timeout(const Duration(seconds: 10));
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
            const Duration(hours: 6),
          );
          return tracks;
        }
      }
    } catch (_) {
      // Fall through to iTunes fallback search.
    }

    return searchTracks('top hits global', limit: limit);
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

  /// Free no-key Deezer artist-related tracks for discovery and autoplay.
  Future<List<Track>> getDeezerRelatedTracks(Track seed, {int limit = 12}) async {
    try {
      String? artistId = seed.artistId;
      if (artistId == null || artistId.isEmpty) {
        final artists = await _searchDeezerArtists(seed.artist, limit: 1);
        if (artists.isNotEmpty) artistId = artists.first.id;
      }
      if (artistId == null || artistId.isEmpty) return const [];

      final relatedUri = Uri.parse(
        '${AppConstants.deezerBaseUrl}/artist/$artistId/related?limit=6',
      );
      final resp = await _client.get(relatedUri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final relatedArtists = (json['data'] as List?) ?? const [];

      final collected = <Track>[];
      final topFutures = relatedArtists
          .whereType<Map<String, dynamic>>()
          .take(4)
          .map((a) async {
        final id = a['id']?.toString() ?? '';
        if (id.isEmpty) return const <Track>[];
        try {
          final uri = Uri.parse('${AppConstants.deezerBaseUrl}/artist/$id/top?limit=4');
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
      for (final list in lists) {
        collected.addAll(list);
      }
      return collected.take(limit).toList();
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
        '${AppConstants.itunesBaseUrl}/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&limit=$limit',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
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
