import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';

/// Resilient two-pass studio audio resolver.
///
/// - **Pass 1 (Priority):** strict studio match favoring 320 kbps / 160 kbps
///   (and rejecting `_96.mp4` on High Quality).
/// - **Pass 2 (Silent Relaxed Fallback):** normalizes punctuation, featured
///   artists (`feat.`, `ft.`, `&`, `,`), subtitles/album tags, loosens duration
///   window, and allows a valid 96 kbps stream instead of failing completely.
/// - Direct API fails softly with `debugPrint` logging and returns `null`.
class SaavnAudioResolver implements AudioSourceResolver {
  SaavnAudioResolver({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, ResolvedAudioStream> _streamCache = {};

  static const String _directApiBase = 'https://www.jiosaavn.com/api.php';
  static const List<String> _mirrorEndpoints = [
    'https://jiosavan-api-with-playlist.vercel.app/api/search/songs',
  ];

  static const List<String> _unwantedModifiers = [
    'cover',
    'slowed',
    'reverb',
    '8d',
    'live',
    'karaoke',
    'instrumental',
    'ringtone',
    'lofi',
    'lo-fi',
    'remix',
    'sped up',
    'speed up',
    'nightcore',
    'techno',
    'hyperpop',
    'tribute',
    'mashup',
    'bgm',
  ];

  @override
  Future<ResolvedAudioStream> resolveStream(
    Track track, {
    required AudioQuality quality,
    QualityTier? qualityTier,
    bool forceRefresh = false,
    int attempt = 0,
  }) async {
    final effectiveTier = qualityTier ??
        (quality == AudioQuality.high
            ? QualityTier.highQuality
            : QualityTier.dataSaver);
    final cacheKey = '${track.id}:${effectiveTier.key}';

    if (!forceRefresh) {
      final cached = _streamCache[cacheKey];
      if (cached != null && !cached.isExpired) {
        return cached;
      }
    }

    // 1. Primary mirror: Pass 1 (strict high bitrate), Pass 2 (relaxed + allow 96k).
    try {
      final mirror = await _resolveViaMirror(track, effectiveTier);
      if (mirror != null) {
        _streamCache[cacheKey] = mirror;
        return mirror;
      }
    } catch (e) {
      debugPrint('[ZyloSaavn] Mirror error for "${track.title}": $e');
    }

    // 2. Direct fallback (fails softly with debugPrint only).
    try {
      final direct = await _resolveDirect(track, effectiveTier);
      if (direct != null) {
        _streamCache[cacheKey] = direct;
        return direct;
      }
    } catch (e) {
      debugPrint('[ZyloSaavn] Direct error for "${track.title}": $e');
    }

    throw StateError('No playable match found');
  }

  Future<ResolvedAudioStream?> _resolveViaMirror(
    Track track,
    QualityTier tier,
  ) async {
    final queries = <String>[
      '${track.artist} ${track.title}'.trim(),
      normalizeText(track.title),
    ];

    final allItems = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    for (final q in queries) {
      if (q.isEmpty) continue;
      for (final endpoint in _mirrorEndpoints) {
        try {
          final uri = Uri.parse(endpoint).replace(
            queryParameters: {'query': q, 'limit': '12'},
          );
          final response = await _client
              .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(seconds: 5));
          if (response.statusCode != 200) continue;

          final decoded = jsonDecode(response.body);
          if (decoded is! Map<String, dynamic>) continue;
          final data = decoded['data'];
          final results = data is Map<String, dynamic>
              ? (data['results'] as List?) ?? const []
              : const [];
          for (final item in results.whereType<Map<String, dynamic>>()) {
            final id = (item['id'] ?? '').toString();
            if (id.isNotEmpty && seenIds.add(id)) {
              allItems.add(item);
            }
          }
          if (allItems.isNotEmpty) break;
        } catch (e) {
          debugPrint('[ZyloSaavn] Mirror query "$q" failed: $e');
        }
      }
      if (allItems.isNotEmpty && q == queries.first) {
        // Try strict pass on first query before hitting broader query.
        final strictPick = _pickBestFromMirror(
          allItems,
          track,
          tier,
          relaxed: false,
        );
        if (strictPick != null) return strictPick;
      }
    }

    if (allItems.isEmpty) return null;

    // Pass 1: strict high-bitrate studio match.
    final strict = _pickBestFromMirror(allItems, track, tier, relaxed: false);
    if (strict != null) return strict;

    // Pass 2: relaxed title/artist/duration match & allow 96 kbps fallback.
    final relaxed = _pickBestFromMirror(allItems, track, tier, relaxed: true);
    if (relaxed != null) {
      debugPrint(
        '[ZyloSaavn] Used relaxed fallback (${relaxed.bitrateKbps}k) for "${track.title}"',
      );
    }
    return relaxed;
  }

  ResolvedAudioStream? _pickBestFromMirror(
    List<Map<String, dynamic>> items,
    Track track,
    QualityTier tier, {
    required bool relaxed,
  }) {
    final ranked = _rankMirrorResults(items, track, relaxed: relaxed);
    if (ranked.isEmpty) return null;

    final rejectLow96 = !relaxed && tier == QualityTier.highQuality;

    for (final candidate in ranked.take(3)) {
      if (!relaxed && !candidate.artistMatched && candidate.score < 80) {
        continue;
      }
      if (relaxed && candidate.score < 20) {
        continue;
      }

      final top = candidate.data;
      final downloadList = (top['downloadUrl'] as List?) ?? const [];
      final picked = _pickQualityUrl(
        downloadList.whereType<Map<String, dynamic>>().toList(),
        tier,
        rejectLow96: rejectLow96,
      );
      if (picked == null) continue;

      final streamUri = Uri.tryParse(picked.url);
      if (streamUri == null || streamUri.toString().isEmpty) continue;

      return ResolvedAudioStream(
        uri: streamUri,
        videoId: (top['id'] ?? '').toString(),
        bitrateKbps: picked.bitrateKbps,
        codec: picked.bitrateKbps <= 128 ? 'AAC' : 'AAC MP4',
        mimeType: 'audio/mp4',
        resolvedAt: DateTime.now(),
        headers: const {},
        sourceLabel: relaxed ? 'sv_fallback' : 'sv_hq',
      );
    }
    return null;
  }

  Future<ResolvedAudioStream?> _resolveDirect(
    Track track,
    QualityTier tier,
  ) async {
    final primaryQuery = '${track.artist} ${track.title}'.trim();
    final searchUri = Uri.parse(_directApiBase).replace(
      queryParameters: {
        '__call': 'search.getResults',
        'q': primaryQuery,
        '_format': 'json',
        '_marker': '0',
        'n': '15',
      },
    );

    final response = await _client
        .get(searchUri, headers: const {'User-Agent': 'Mozilla/5.0'})
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      debugPrint('[ZyloSaavn] Direct HTTP ${response.statusCode}');
      return null;
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return null;
    final results = (decoded['results'] as List?) ?? const [];
    if (results.isEmpty) return null;

    final rawList = results.whereType<Map<String, dynamic>>().toList();
    // Pass 1 strict, Pass 2 relaxed.
    for (final relaxed in [false, true]) {
      final ranked = _rankDirectResults(rawList, track, relaxed: relaxed);
      final matched = ranked
          .where(
            (r) => relaxed
                ? r.score >= 25
                : (r.artistMatched && r.score >= 50),
          )
          .toList();
      if (matched.isEmpty) continue;

      final targetBitrate = tier == QualityTier.dataSaver
          ? 96
          : (relaxed ? 160 : 320);

      for (final item in matched.take(2)) {
        final enc = (item.data['encrypted_media_url'] ?? '').toString().trim();
        if (enc.isEmpty) continue;

        final authUri = Uri.parse(_directApiBase).replace(
          queryParameters: {
            '__call': 'song.generateAuthToken',
            'url': enc,
            'bitrate': '$targetBitrate',
            'api_version': '4',
            '_format': 'json',
            'ctx': 'web6dot0',
            '_marker': '0',
          },
        );

        final authResp = await _client
            .get(authUri, headers: const {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 4));
        if (authResp.statusCode != 200) continue;

        final authJson = jsonDecode(authResp.body);
        if (authJson is! Map<String, dynamic>) continue;
        final rawAuthUrl = (authJson['auth_url'] ?? '').toString().trim();
        if (rawAuthUrl.isEmpty) continue;

        final cleanAacUrl = rawAuthUrl
            .replaceFirst('web.saavncdn.com', 'aac.saavncdn.com')
            .split('?')
            .first;

        if (!relaxed &&
            tier == QualityTier.highQuality &&
            cleanAacUrl.toLowerCase().contains('_96.mp4')) {
          continue;
        }

        final uri = Uri.tryParse(cleanAacUrl);
        if (uri == null || uri.toString().isEmpty) continue;

        final has320 = (item.data['320kbps'] ?? 'true').toString() == 'true';
        final effectiveBitrate = tier == QualityTier.dataSaver
            ? 96
            : (cleanAacUrl.contains('_96.mp4')
                ? 96
                : (has320 ? 320 : 160));

        return ResolvedAudioStream(
          uri: uri,
          videoId: (item.data['id'] ?? '').toString(),
          bitrateKbps: effectiveBitrate,
          codec: effectiveBitrate <= 128 ? 'AAC' : 'AAC MP4',
          mimeType: 'audio/mp4',
          resolvedAt: DateTime.now(),
          headers: const {},
          sourceLabel: 'sv_direct',
        );
      }
    }
    return null;
  }

  List<_ScoredResult> _rankDirectResults(
    List<Map<String, dynamic>> raw,
    Track track, {
    required bool relaxed,
  }) {
    final scored = <_ScoredResult>[];
    for (final item in raw) {
      final name = _unescape((item['song'] ?? '').toString());
      final artistsText = _unescape(
        '${item['primary_artists'] ?? ''} ${item['singers'] ?? ''}',
      );
      final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
      final has320 = (item['320kbps'] ?? '').toString() == 'true';
      final result = scoreTrackMatch(
        candidateTitleRaw: name,
        candidateArtistsRaw: artistsText,
        durSec: durSec,
        has320: has320,
        track: track,
        relaxed: relaxed,
      );
      scored.add(_ScoredResult(item, result.score, result.artistMatched));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored;
  }

  List<_ScoredResult> _rankMirrorResults(
    List<Map<String, dynamic>> raw,
    Track track, {
    required bool relaxed,
  }) {
    final scored = <_ScoredResult>[];
    for (final item in raw) {
      final name = _unescape((item['name'] ?? '').toString());
      final artistsText = _extractArtistNames(item);
      final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
      final downloads = (item['downloadUrl'] as List?) ?? const [];
      final has320 = downloads.any(
        (d) => d is Map && (d['quality'] ?? '').toString().contains('320'),
      );
      final result = scoreTrackMatch(
        candidateTitleRaw: name,
        candidateArtistsRaw: artistsText,
        durSec: durSec,
        has320: has320,
        track: track,
        relaxed: relaxed,
      );
      scored.add(_ScoredResult(item, result.score, result.artistMatched));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored;
  }

  /// Exposed for unit testing strict vs relaxed matching passes.
  static ({double score, bool artistMatched}) scoreTrackMatch({
    required String candidateTitleRaw,
    required String candidateArtistsRaw,
    required int durSec,
    required bool has320,
    required Track track,
    required bool relaxed,
  }) {
    final trackTitle = normalizeText(stripSubtitleAndFeat(track.title));
    final candidateTitle = normalizeText(stripSubtitleAndFeat(candidateTitleRaw));
    final artistsNorm = normalizeText(candidateArtistsRaw);
    final userText = '${normalizeText(track.artist)} ${normalizeText(track.title)}';

    final artistTokens = track.artist
        .split(RegExp(r'[,&/]|feat\.?|ft\.?|\band\b|\bx\b', caseSensitive: false))
        .map(normalizeText)
        .where((t) => t.length >= 2)
        .toList();

    var score = 0.0;
    if (candidateTitle == trackTitle && trackTitle.isNotEmpty) {
      score += 70;
    } else if (trackTitle.isNotEmpty &&
        (candidateTitle.contains(trackTitle) ||
            trackTitle.contains(candidateTitle))) {
      score += relaxed ? 50 : 34;
    } else {
      // Token overlap for relaxed subtitle/punctuation differences.
      final qTokens =
          trackTitle.split(' ').where((w) => w.length >= 2).toSet();
      final cTokens =
          candidateTitle.split(' ').where((w) => w.length >= 2).toSet();
      if (qTokens.isNotEmpty && cTokens.isNotEmpty) {
        final overlap = qTokens.intersection(cTokens).length / qTokens.length;
        score += overlap >= 0.7 ? (relaxed ? 40 : 18) : -40;
      } else {
        score -= 40;
      }
    }

    var artistMatched = false;
    for (final token in artistTokens) {
      if (artistsNorm.contains(token)) {
        artistMatched = true;
        score += 55;
        break;
      }
    }
    if (!artistMatched) {
      score -= relaxed ? 20 : 70;
    }

    if (durSec > 0 && track.duration > Duration.zero) {
      final diff = (durSec - track.duration.inSeconds).abs();
      if (diff <= 3) {
        score += 55;
      } else if (diff <= 8) {
        score += 40;
      } else if (diff <= 18) {
        score += relaxed ? 22 : 12;
      } else if (diff <= 35) {
        score += relaxed ? 0 : -20;
      } else {
        score -= relaxed ? 30 : 75;
      }
    }

    if (has320) score += 15;

    final rawLower = candidateTitleRaw.toLowerCase();
    for (final term in _unwantedModifiers) {
      if (rawLower.contains(term) && !userText.contains(term)) {
        score -= relaxed ? 40 : 90;
      }
    }
    return (score: score, artistMatched: artistMatched);
  }

  static String stripSubtitleAndFeat(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*\([^)]*(feat|ft|from|ost|version|remaster|single|edit)[^)]*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[[^\]]*(feat|ft|from|ost|version|remaster|single|edit)[^\]]*\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*[-–|]\s*(from|ost|remaster|single|bonus).*$', caseSensitive: false), '')
        .trim();
  }

  static String normalizeText(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('&amp;', 'and')
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  ({String url, int bitrateKbps})? _pickQualityUrl(
    List<Map<String, dynamic>> downloadUrls,
    QualityTier tier, {
    required bool rejectLow96,
  }) {
    if (downloadUrls.isEmpty) return null;
    final parsed = <({String url, int bitrateKbps})>[];
    for (final entry in downloadUrls) {
      final url = (entry['url'] ?? entry['link'] ?? '').toString().trim();
      if (url.isEmpty) continue;
      if (rejectLow96 && url.toLowerCase().contains('_96.mp4')) continue;
      final qStr = (entry['quality'] ?? '').toString();
      final kbps = int.tryParse(qStr.replaceAll(RegExp(r'[^0-9]'), '')) ?? 160;
      if (rejectLow96 && kbps <= 96) continue;
      parsed.add((url: url, bitrateKbps: kbps));
    }
    if (parsed.isEmpty) return null;

    if (tier == QualityTier.dataSaver) {
      final reliable = parsed.where((e) => e.bitrateKbps >= 48).toList();
      final pool = reliable.isNotEmpty ? reliable : parsed;
      pool.sort((a, b) => a.bitrateKbps.compareTo(b.bitrateKbps));
      return pool.first;
    }

    parsed.sort((a, b) => b.bitrateKbps.compareTo(a.bitrateKbps));
    return parsed.first;
  }

  String _extractArtistNames(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is Map<String, dynamic>) {
      final primary = (artists['primary'] as List?) ?? const [];
      final names = primary
          .whereType<Map<String, dynamic>>()
          .map((a) => _unescape((a['name'] ?? '').toString()))
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) return names.join(', ');
    }
    return _unescape((item['primaryArtists'] ?? '').toString());
  }

  String _unescape(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  @override
  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10}) async {
    try {
      final uri = Uri.parse(_mirrorEndpoints.first).replace(
        queryParameters: {'query': seed.artist, 'limit': '${limit + 6}'},
      );
      final response = await _client
          .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      final results = (decoded is Map<String, dynamic> &&
              decoded['data'] is Map<String, dynamic>)
          ? ((decoded['data']['results'] as List?) ?? const [])
          : const [];

      final tracks = <Track>[];
      for (final item in results.whereType<Map<String, dynamic>>()) {
        final name = _unescape((item['name'] ?? '').toString()).trim();
        if (name.isEmpty || name.toLowerCase() == seed.title.toLowerCase()) {
          continue;
        }
        final artists = _extractArtistNames(item);
        final images = (item['image'] as List?) ?? const [];
        final art = images.isNotEmpty && images.last is Map<String, dynamic>
            ? (images.last['url'] ?? '').toString()
            : '';
        final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;

        tracks.add(
          Track(
            id: 'sv_${item['id']}',
            title: name,
            artist: artists.isEmpty ? seed.artist : artists,
            album: _unescape(
              ((item['album'] is Map ? item['album']['name'] : '') ?? '')
                  .toString(),
            ),
            artworkUrl: art,
            duration: Duration(seconds: durSec),
            source: 'saavn',
          ),
        );
        if (tracks.length >= limit) break;
      }
      return tracks;
    } catch (e) {
      debugPrint('[ZyloSaavn] Related tracks skipped: $e');
      return const [];
    }
  }

  @override
  void invalidate(String trackId) {
    _streamCache.removeWhere((key, _) => key.startsWith('$trackId:'));
  }

  @override
  void clearCache() => _streamCache.clear();

  @override
  void dispose() => _client.close();
}

class _ScoredResult {
  const _ScoredResult(this.data, this.score, this.artistMatched);
  final Map<String, dynamic> data;
  final double score;
  final bool artistMatched;
}
