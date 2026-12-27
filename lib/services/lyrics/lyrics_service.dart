import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../core/utils/lrc_parser.dart';
import '../../models/lyric_line.dart';
import '../../models/track.dart';
import '../storage/local_storage_service.dart';

/// Time-synced lyrics client powered by LRCLIB.
///
/// Always sends a custom User-Agent (`PulsePersonalPlayer/1.0 ...`).
/// Lookup flow:
/// 1. Check local SQLite cache
/// 2. GET /api/get?track_name=...&artist_name=...&album_name=...&duration=...
/// 3. Fallback GET /api/v2/search?q=... -> pick closest duration -> GET /api/get/{id}
class LyricsService {
  LyricsService({
    required this._storage,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final LocalStorageService _storage;
  final http.Client _client;

  static const Map<String, String> _headers = {
    'User-Agent': AppConstants.lrclibUserAgent,
    'Accept': 'application/json',
  };

  Future<LyricsResult> fetchLyrics(Track track) async {
    final cacheKey = 'lyrics:${track.canonicalKey}:${track.duration.inSeconds}';
    final cached = await _storage.getJsonCache(cacheKey);
    if (cached is Map<String, dynamic>) {
      return _parseRecord(cached);
    }

    // Primary exact endpoint: /api/get
    final exact = await _fetchExact(track);
    if (exact != null) {
      await _storage.setJsonCache(
        cacheKey,
        exact,
        AppConstants.lyricsCacheTtl,
      );
      return _parseRecord(exact);
    }

    // Fallback search endpoint: /api/v2/search -> /api/get/{id}
    final searched = await _searchAndFetchById(track);
    if (searched != null) {
      await _storage.setJsonCache(
        cacheKey,
        searched,
        AppConstants.lyricsCacheTtl,
      );
      return _parseRecord(searched);
    }

    return const LyricsResult();
  }

  Future<Map<String, dynamic>?> _fetchExact(Track track) async {
    final queryParams = <String, String>{
      'track_name': track.title,
      'artist_name': track.artist,
      if (track.album.isNotEmpty) 'album_name': track.album,
      if (track.duration > Duration.zero)
        'duration': track.duration.inSeconds.toString(),
    };

    try {
      final uri = Uri.parse('${AppConstants.lrclibBaseUrl}/get')
          .replace(queryParameters: queryParams);
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
    } catch (_) {
      // Fall through to search endpoint.
    }
    return null;
  }

  Future<Map<String, dynamic>?> _searchAndFetchById(Track track) async {
    try {
      final searchUri = Uri.parse('${AppConstants.lrclibBaseUrl}/v2/search')
          .replace(queryParameters: {
        'q': '${track.artist} ${track.title}',
      });
      var response = await _client
          .get(searchUri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      // Some LRCLIB deployments expose /api/search if /api/v2/search returns 404.
      if (response.statusCode == 404) {
        final legacyUri = Uri.parse('${AppConstants.lrclibBaseUrl}/search')
            .replace(queryParameters: {
          'track_name': track.title,
          'artist_name': track.artist,
        });
        response = await _client
            .get(legacyUri, headers: _headers)
            .timeout(const Duration(seconds: 10));
      }

      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! List || decoded.isEmpty) return null;

      final candidates = decoded.whereType<Map<String, dynamic>>().toList();
      if (candidates.isEmpty) return null;

      final targetSec = track.duration.inSeconds;
      candidates.sort((a, b) {
        final aHasSynced = (a['syncedLyrics']?.toString().isNotEmpty ?? false) ? 1 : 0;
        final bHasSynced = (b['syncedLyrics']?.toString().isNotEmpty ?? false) ? 1 : 0;
        if (aHasSynced != bHasSynced) return bHasSynced.compareTo(aHasSynced);

        final aDur = ((a['duration'] as num?) ?? targetSec).round();
        final bDur = ((b['duration'] as num?) ?? targetSec).round();
        return (aDur - targetSec).abs().compareTo((bDur - targetSec).abs());
      });

      final best = candidates.first;
      final id = best['id'];
      if (id != null) {
        try {
          final byIdUri = Uri.parse('${AppConstants.lrclibBaseUrl}/get/$id');
          final byIdResponse = await _client
              .get(byIdUri, headers: _headers)
              .timeout(const Duration(seconds: 8));
          if (byIdResponse.statusCode == 200) {
            final fullRecord = jsonDecode(byIdResponse.body);
            if (fullRecord is Map<String, dynamic>) {
              return fullRecord;
            }
          }
        } catch (_) {
          // Use best search record directly if /get/{id} fails.
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  LyricsResult _parseRecord(Map<String, dynamic> record) {
    final instrumental = (record['instrumental'] as bool?) ?? false;
    final syncedRaw = (record['syncedLyrics'] ?? '').toString();
    final plainRaw = (record['plainLyrics'] ?? '').toString();

    final lines = syncedRaw.isNotEmpty ? LrcParser.parse(syncedRaw) : const <LyricLine>[];

    return LyricsResult(
      syncedLines: lines,
      plainLyrics: plainRaw,
      isInstrumental: instrumental && lines.isEmpty && plainRaw.trim().isEmpty,
      source: 'lrclib',
    );
  }
}
