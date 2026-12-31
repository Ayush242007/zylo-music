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

  static const List<String> _mirrorSongByIdBases = [
    'https://jiosavan-api-with-playlist.vercel.app/api/songs',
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
    'lo fi',
    'remix',
    'sped up',
    'speed up',
    'nightcore',
    'techno',
    'hyperpop',
    'tribute',
    'mashup',
    'bgm',
    'female version',
    'male version',
    'reprise',
    'unplugged',
    'acoustic',
    'sad version',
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

    // 0. Exact Saavn ID lookup when the user tapped a Saavn search result
    //    (guarantees 100% exact song — never swaps to a different same-title track).
    if (track.id.startsWith('sv_') || track.id.startsWith('svd_')) {
      final rawId = track.id.replaceFirst(RegExp(r'^svd?_'), '').trim();
      if (rawId.isNotEmpty) {
        try {
          final exact = await _resolveMirrorById(rawId, effectiveTier);
          if (exact != null) {
            _streamCache[cacheKey] = exact;
            return exact;
          }
        } catch (e) {
          debugPrint('[ZyloSaavn] Exact ID lookup failed for $rawId: $e');
        }
      }
    }

    // 1. Primary mirror: Pass 1 (strict high bitrate), Pass 2 (relaxed + allow 96k,
    //    still strictly requiring artist match when track has a known artist).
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

  /// Searches JioSaavn's catalog (mirror first, direct fallback) for metadata
  /// search and playlist import matching.
  Future<List<Track>> searchTracks(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    // 1. Primary mirror
    for (final endpoint in _mirrorEndpoints) {
      try {
        final uri = Uri.parse(endpoint).replace(
          queryParameters: {'query': trimmed, 'limit': '$limit'},
        );
        final response = await _client
            .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 6));
        if (response.statusCode != 200) continue;

        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) continue;
        final data = decoded['data'];
        final results = data is Map<String, dynamic>
            ? (data['results'] as List?) ?? const []
            : const [];
        final tracks = results
            .whereType<Map<String, dynamic>>()
            .map(_mapMirrorToTrack)
            .where((t) => t.title.isNotEmpty)
            .toList();
        if (tracks.isNotEmpty) return tracks;
      } catch (e) {
        debugPrint('[ZyloSaavn] searchTracks mirror failed for "$trimmed": $e');
      }
    }

    // 2. Direct API fallback
    try {
      final uri = Uri.parse(_directApiBase).replace(
        queryParameters: {
          '__call': 'search.getResults',
          'q': trimmed,
          '_format': 'json',
          '_marker': '0',
          'n': '$limit',
        },
      );
      final response = await _client
          .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final results = (decoded['results'] as List?) ?? const [];
      return results
          .whereType<Map<String, dynamic>>()
          .map(_mapDirectToTrack)
          .where((t) => t.title.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('[ZyloSaavn] searchTracks direct failed for "$trimmed": $e');
      return const [];
    }
  }

  Future<ResolvedAudioStream?> _resolveMirrorById(
    String songId,
    QualityTier tier,
  ) async {
    for (final base in _mirrorSongByIdBases) {
      try {
        final uri = Uri.parse('$base/$songId');
        final response = await _client
            .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 5));
        if (response.statusCode != 200) continue;

        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) continue;
        final data = decoded['data'];
        Map<String, dynamic>? item;
        if (data is List &&
            data.isNotEmpty &&
            data.first is Map<String, dynamic>) {
          item = data.first as Map<String, dynamic>;
        } else if (data is Map<String, dynamic>) {
          item = data;
        }
        if (item == null) continue;

        final downloadList = (item['downloadUrl'] as List?) ?? const [];
        final picked = _pickQualityUrl(
              downloadList.whereType<Map<String, dynamic>>().toList(),
              tier,
              rejectLow96: tier == QualityTier.highQuality,
            ) ??
            _pickQualityUrl(
              downloadList.whereType<Map<String, dynamic>>().toList(),
              tier,
              rejectLow96: false,
            );
        if (picked == null) continue;

        final streamUri = Uri.tryParse(picked.url);
        if (streamUri == null || streamUri.toString().isEmpty) continue;

        return ResolvedAudioStream(
          uri: streamUri,
          videoId: (item['id'] ?? songId).toString(),
          bitrateKbps: picked.bitrateKbps,
          codec: picked.bitrateKbps <= 128 ? 'AAC' : 'AAC MP4',
          mimeType: 'audio/mp4',
          resolvedAt: DateTime.now(),
          headers: const {},
          sourceLabel: 'sv_exact',
        );
      } catch (e) {
        debugPrint('[ZyloSaavn] Mirror ID base $base failed: $e');
      }
    }
    return null;
  }

  Future<ResolvedAudioStream?> _resolveViaMirror(
    Track track,
    QualityTier tier,
  ) async {
    final cleanTitle = stripSubtitleAndFeat(track.title);
    final primaryArtist = primaryArtistName(track.artist);
    final hasKnownArtist = _hasKnownArtist(track.artist);

    // Always keep artist in query when known so we never pull unrelated
    // same-title tracks (e.g., "Safar" by Juss instead of "Safar" by Bayaan).
    final queries = <String>{
      if (primaryArtist.isNotEmpty && cleanTitle.isNotEmpty)
        '$cleanTitle $primaryArtist'.trim(),
      if (track.artist.isNotEmpty && track.title.isNotEmpty)
        '${track.artist} ${track.title}'.trim(),
      if (!hasKnownArtist && cleanTitle.isNotEmpty) cleanTitle,
    }.toList();

    final allItems = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    for (final q in queries) {
      if (q.isEmpty) continue;
      for (final endpoint in _mirrorEndpoints) {
        try {
          final uri = Uri.parse(endpoint).replace(
            queryParameters: {'query': q, 'limit': '15'},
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

    // Pass 2: relaxed subtitle/duration match & allow 96 kbps fallback,
    // still blocking wrong-artist hijacks.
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
    final hasKnownArtist = _hasKnownArtist(track.artist);

    for (final candidate in ranked.take(4)) {
      if (!_isAcceptableMatch(
        candidate,
        hasKnownArtist: hasKnownArtist,
        relaxed: relaxed,
      )) {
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

  static bool _isAcceptableMatch(
    _ScoredResult candidate, {
    required bool hasKnownArtist,
    required bool relaxed,
  }) {
    if (hasKnownArtist) {
      // NEVER play a different artist's song with the same title —
      // let HybridAudioResolver fall through to YouTube Music instead!
      if (!candidate.artistMatched) {
        return false;
      }
      return relaxed ? candidate.score >= 55 : candidate.score >= 85;
    }
    return relaxed ? candidate.score >= 45 : candidate.score >= 65;
  }

  Future<ResolvedAudioStream?> _resolveDirect(
    Track track,
    QualityTier tier,
  ) async {
    final cleanTitle = stripSubtitleAndFeat(track.title);
    final primaryArtist = primaryArtistName(track.artist);
    final primaryQuery = primaryArtist.isNotEmpty
        ? '$cleanTitle $primaryArtist'.trim()
        : '${track.artist} ${track.title}'.trim();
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
    final hasKnownArtist = _hasKnownArtist(track.artist);
    // Pass 1 strict, Pass 2 relaxed (still artist-verified).
    for (final relaxed in [false, true]) {
      final ranked = _rankDirectResults(rawList, track, relaxed: relaxed);
      final matched = ranked
          .where(
            (r) => _isAcceptableMatch(
              r,
              hasKnownArtist: hasKnownArtist,
              relaxed: relaxed,
            ),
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
      final albumText = _unescape((item['album'] ?? '').toString());
      final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
      final has320 = (item['320kbps'] ?? '').toString() == 'true';
      final result = scoreTrackMatch(
        candidateTitleRaw: name,
        candidateArtistsRaw: artistsText,
        candidateAlbumRaw: albumText,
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
      final albumRaw = item['album'] is Map ? (item['album']['name'] ?? '') : '';
      final albumText = _unescape(albumRaw.toString());
      final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
      final downloads = (item['downloadUrl'] as List?) ?? const [];
      final has320 = downloads.any(
        (d) => d is Map && (d['quality'] ?? '').toString().contains('320'),
      );
      final result = scoreTrackMatch(
        candidateTitleRaw: name,
        candidateArtistsRaw: artistsText,
        candidateAlbumRaw: albumText,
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
    String candidateAlbumRaw = '',
    required int durSec,
    required bool has320,
    required Track track,
    required bool relaxed,
  }) {
    final trackTitle = normalizeText(stripSubtitleAndFeat(track.title));
    final candidateTitle = normalizeText(stripSubtitleAndFeat(candidateTitleRaw));
    final artistsNorm = normalizeText(candidateArtistsRaw);
    final albumNorm = normalizeText(stripSubtitleAndFeat(track.album));
    final candAlbumNorm = normalizeText(stripSubtitleAndFeat(candidateAlbumRaw));
    final userText = '${normalizeText(track.artist)} ${normalizeText(track.title)} ${normalizeText(track.album)}';

    final artistTokens = splitArtistTokens(track.artist);

    var score = 0.0;
    if (candidateTitle == trackTitle && trackTitle.isNotEmpty) {
      score += 75;
    } else if (trackTitle.isNotEmpty &&
        candidateTitle.isNotEmpty &&
        (_containsWholePhrase(candidateTitle, trackTitle) ||
            _containsWholePhrase(trackTitle, candidateTitle))) {
      score += relaxed ? 50 : 34;
    } else {
      final qTokens =
          trackTitle.split(' ').where((w) => w.length >= 2).toSet();
      final cTokens =
          candidateTitle.split(' ').where((w) => w.length >= 2).toSet();
      if (qTokens.isNotEmpty && cTokens.isNotEmpty) {
        final overlap = qTokens.intersection(cTokens).length / qTokens.length;
        if (overlap >= 0.75) {
          score += relaxed ? 38 : 16;
        } else {
          return (score: -999, artistMatched: false);
        }
      } else {
        return (score: -999, artistMatched: false);
      }
    }

    var artistMatched = false;
    var matchedArtistCount = 0;
    for (final token in artistTokens) {
      if (_containsWholePhrase(artistsNorm, token)) {
        artistMatched = true;
        matchedArtistCount += 1;
      }
    }
    if (artistMatched) {
      score += 60 + (matchedArtistCount > 1 ? 15 : 0);
    } else if (artistTokens.isNotEmpty) {
      // Strongly penalize wrong-artist tracks so they never hijack playback.
      score -= relaxed ? 80 : 120;
    }

    // Album match breaks ties when the same artist has two tracks with the same title
    // (e.g. single vs movie album vs reprise).
    if (albumNorm.length >= 3 &&
        candAlbumNorm.length >= 3 &&
        (_containsWholePhrase(candAlbumNorm, albumNorm) ||
            _containsWholePhrase(albumNorm, candAlbumNorm))) {
      score += 25;
    }

    final rawLower = '${candidateTitleRaw.toLowerCase()} ${candidateAlbumRaw.toLowerCase()}';
    for (final term in _unwantedModifiers) {
      if (rawLower.contains(term) && !userText.contains(term)) {
        // NEVER accept a Female Version / Cover / Remix / Slowed / Reprise
        // as a fallback for the original studio track!
        return (score: -999, artistMatched: false);
      }
    }

    if (durSec > 0 && track.duration > Duration.zero) {
      final diff = (durSec - track.duration.inSeconds).abs();
      if (diff > 25) {
        return (score: -999, artistMatched: false);
      }
      if (diff <= 2) {
        score += 65;
      } else if (diff <= 5) {
        score += 50;
      } else if (diff <= 12) {
        score += relaxed ? 25 : 18;
      } else {
        score += relaxed ? 0 : -25;
      }
    }

    // Tiny tie-breaker only (never overrides wrong artist or wrong duration).
    if (has320) score += 6;
    return (score: score, artistMatched: artistMatched);
  }

  static bool _hasKnownArtist(String raw) {
    final trimmed = raw.trim().toLowerCase();
    return trimmed.isNotEmpty && trimmed != 'unknown artist';
  }

  static String primaryArtistName(String raw) {
    final tokens = splitArtistTokens(raw);
    return tokens.isNotEmpty ? tokens.first : raw.trim();
  }

  static List<String> splitArtistTokens(String raw) {
    if (!_hasKnownArtist(raw)) return const [];
    return raw
        .split(RegExp(r'[,&/;]|\bfeat\.?\b|\bft\.?\b|\band\b|\bx\b', caseSensitive: false))
        .map(normalizeText)
        .where((t) => t.length >= 2)
        .toSet()
        .toList();
  }

  static bool _containsWholePhrase(String haystack, String needle) {
    if (haystack.isEmpty || needle.isEmpty) return false;
    final paddedHay = ' $haystack ';
    final paddedNeedle = ' $needle ';
    return paddedHay.contains(paddedNeedle);
  }

  static String stripSubtitleAndFeat(String raw) {
    return raw
        .replaceAll(
          RegExp(r'\s*\([^)]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^)]*\)',
              caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'\s*\[[^\]]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^\]]*\]',
              caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'\s*[-–|]\s*(from|ost|remaster|single|bonus|original motion picture).*$',
              caseSensitive: false),
          '',
        )
        .trim();
  }

  static String normalizeText(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('&amp;', 'and')
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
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

  Track _mapMirrorToTrack(Map<String, dynamic> item) {
    final name = _unescape((item['name'] ?? '').toString()).trim();
    final artists = _extractArtistNames(item);
    final images = (item['image'] as List?) ?? const [];
    final art = images.isNotEmpty && images.last is Map<String, dynamic>
        ? (images.last['url'] ?? '').toString()
        : '';
    final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
    return Track(
      id: 'sv_${item['id']}',
      title: name,
      artist: artists.isEmpty ? 'Unknown Artist' : artists,
      album: _unescape(
        ((item['album'] is Map ? item['album']['name'] : '') ?? '').toString(),
      ),
      artworkUrl: art,
      duration: Duration(seconds: durSec),
      source: 'saavn',
    );
  }

  Track _mapDirectToTrack(Map<String, dynamic> item) {
    final name = _unescape((item['song'] ?? '').toString()).trim();
    final artists = _unescape((item['primary_artists'] ?? '').toString()).trim();
    final art = (item['image'] ?? '')
        .toString()
        .replaceAll('150x150', '500x500')
        .replaceAll('50x50', '500x500');
    final durSec = int.tryParse((item['duration'] ?? '').toString()) ?? 0;
    return Track(
      id: 'sv_${item['id']}',
      title: name,
      artist: artists.isEmpty ? 'Unknown Artist' : artists,
      album: _unescape((item['album'] ?? '').toString()),
      artworkUrl: art,
      duration: Duration(seconds: durSec),
      source: 'saavn',
    );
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
      final tracks = await searchTracks(seed.artist, limit: limit + 6);
      return tracks
          .where((t) => t.title.toLowerCase() != seed.title.toLowerCase())
          .take(limit)
          .toList();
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
