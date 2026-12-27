import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';

/// Safe, resilient YouTube audio-only resolver.
///
/// Key fixes:
/// - **Bypasses `youtube_explode_dart` `search_list.dart` `toDateTime()` crash**
///   (`FormatException: Invalid radix-10 number (at character 1) St...` caused by
///   3-word upload strings such as `"Streamed live recently"` / `"Started ..."`)
///   by searching YouTube InnerTube `/youtubei/v1/search` directly using
///   `int.tryParse` exclusively.
/// - **High Quality:** strongly prefers official label / Topic / Official Audio
///   tracks over music videos and prioritizes `itag 251` (Opus/WebM, 48 kHz VBR)
///   over `itag 140` (128 kbps AAC) on Android (keeps MP4/AAC on iOS).
/// - **Data Saver:** selects the lowest reliable audio-only bitrate stream.
/// - **Silent fallback:** skips HTTP 403/410/404/5xx/empty URLs and cycles
///   across multiple InnerTube clients and ranked candidate videos.
/// - **Never exposes raw errors to UI:** logs full details with `debugPrint`.
class YouTubeAudioResolver implements AudioSourceResolver {
  YouTubeAudioResolver({YoutubeExplode? client, http.Client? httpClient})
      : _yt = client ?? YoutubeExplode(),
        _http = httpClient ?? http.Client();

  final YoutubeExplode _yt;
  final http.Client _http;
  final Map<String, ResolvedAudioStream> _streamCache = {};
  final Map<String, List<String>> _rankedVideoIdCache = {};

  static const String _innerTubeSearchUrl =
      'https://www.youtube.com/youtubei/v1/search?prettyPrint=false';
  static const String _innerTubeBrowseUrl =
      'https://www.youtube.com/youtubei/v1/browse?prettyPrint=false';

  static const Map<String, dynamic> _innerTubeWebContext = {
    'client': {
      'clientName': 'WEB',
      'clientVersion': '2.20250101.00.00',
      'hl': 'en',
      'gl': 'IN',
    },
  };

  static final List<_ClientStrategy> _strategies = [
    _ClientStrategy(
      name: 'androidSdkless',
      client: YoutubeApiClient.androidSdkless,
      requireWatchPage: false,
    ),
    _ClientStrategy(
      name: 'ios',
      client: YoutubeApiClient.ios,
      requireWatchPage: false,
    ),
    _ClientStrategy(
      name: 'androidVr',
      client: YoutubeApiClient.androidVr,
      requireWatchPage: false,
    ),
    _ClientStrategy(
      name: 'android',
      client: YoutubeApiClient.android,
      requireWatchPage: false,
    ),
    _ClientStrategy(
      name: 'tv',
      client: YoutubeApiClient.tv,
      requireWatchPage: true,
    ),
  ];

  static const List<String> _unwantedModifiers = [
    'cover',
    'slowed',
    'reverb',
    '8d',
    'live',
    'karaoke',
    'instrumental',
    'nightcore',
    'sped up',
    'speed up',
    'bass boosted',
    'reaction',
    'parody',
    'chipmunk',
  ];

  /// Safely parses duration strings like `3:45` or `1:02:10` without throwing.
  static Duration? parseDurationSafe(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().toUpperCase();
    if (trimmed.isEmpty || trimmed == 'LIVE' || trimmed == 'SHORTS') {
      return null;
    }
    final parts = trimmed.split(':');
    if (parts.isEmpty || parts.length > 3) return null;
    final nums = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part.trim());
      if (value == null || value < 0) return null;
      nums.add(value);
    }
    if (nums.length == 1) return Duration(seconds: nums[0]);
    if (nums.length == 2) return Duration(minutes: nums[0], seconds: nums[1]);
    return Duration(hours: nums[0], minutes: nums[1], seconds: nums[2]);
  }

  /// Safely extracts an integer from dynamic JSON values (never throws).
  static int safeInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      final direct = int.tryParse(value.trim());
      if (direct != null) return direct;
      final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isNotEmpty) {
        return int.tryParse(digits) ?? fallback;
      }
    }
    return fallback;
  }

  @override
  Future<ResolvedAudioStream> resolveStream(
    Track track, {
    required AudioQuality quality,
    QualityTier? qualityTier,
    bool forceRefresh = false,
    int attempt = 0,
  }) async {
    final tier = qualityTier ??
        (quality == AudioQuality.high
            ? QualityTier.highQuality
            : QualityTier.dataSaver);
    final isHighQuality = tier == QualityTier.highQuality;
    final cacheKey = '${track.id}:${tier.key}';

    if (!forceRefresh) {
      final cached = _streamCache[cacheKey];
      if (cached != null && !cached.isExpired) {
        return cached;
      }
    }

    final deadline = DateTime.now().add(const Duration(milliseconds: 5500));

    final candidateIds = <String>[];
    if (track.youtubeVideoId != null && track.youtubeVideoId!.isNotEmpty) {
      candidateIds.add(track.youtubeVideoId!);
    }

    if (!forceRefresh && _rankedVideoIdCache.containsKey(track.id)) {
      for (final id in _rankedVideoIdCache[track.id]!) {
        if (!candidateIds.contains(id)) candidateIds.add(id);
      }
    } else {
      final ranked = await _searchAndRankVideos(track);
      if (ranked.isNotEmpty) {
        _rankedVideoIdCache[track.id] = ranked;
      }
      for (final id in ranked) {
        if (!candidateIds.contains(id)) candidateIds.add(id);
      }
    }

    if (candidateIds.isEmpty) {
      debugPrint('[ZyloYT] No candidate videos found for "${track.title}"');
      throw StateError('No match found');
    }

    final startIdx = attempt % candidateIds.length;
    for (var offset = 0; offset < candidateIds.length; offset++) {
      if (DateTime.now().isAfter(deadline)) break;

      final videoId = candidateIds[(startIdx + offset) % candidateIds.length];

      for (var s = 0; s < _strategies.length; s++) {
        if (DateTime.now().isAfter(deadline)) break;

        final strategy = _strategies[(attempt + s) % _strategies.length];
        try {
          final manifest = await _yt.videos.streams
              .getManifest(
                videoId,
                ytClients: [strategy.client],
                requireWatchPage: strategy.requireWatchPage,
              )
              .timeout(const Duration(seconds: 3));

          final audioStreams = manifest.audioOnly.toList();
          if (audioStreams.isEmpty) {
            debugPrint('[ZyloYT] ${strategy.name} returned 0 audioOnly streams for $videoId');
            continue;
          }

          final selected = _pickBestAudioOnlyStream(
            audioStreams,
            isHighQuality: isHighQuality,
          );
          if (selected.url.toString().trim().isEmpty) continue;

          final headers = _headersForStrategy(strategy);
          final reachable = await _verifyStreamReachable(selected.url, headers);
          if (!reachable.ok) {
            debugPrint(
              '[ZyloYT] ${strategy.name} $videoId rejected (HTTP ${reachable.status})',
            );
            continue;
          }

          final isOpus = selected.tag == 251 ||
              selected.audioCodec.toLowerCase().contains('opus');
          final bitrate = (selected.bitrate.bitsPerSecond / 1000).round();

          final resolved = ResolvedAudioStream(
            uri: selected.url,
            videoId: videoId,
            bitrateKbps: bitrate > 0 ? bitrate : (isOpus ? 160 : 128),
            codec: isOpus ? 'OPUS' : 'AAC',
            mimeType: isOpus ? 'audio/webm' : 'audio/mp4',
            resolvedAt: DateTime.now(),
            expiresAt: _extractExpiry(selected.url),
            headers: headers,
            sourceLabel: isOpus ? 'yt_opus' : 'yt_${strategy.name}',
          );

          _streamCache[cacheKey] = resolved;
          return resolved;
        } catch (error) {
          debugPrint('[ZyloYT] ${strategy.name} failed for $videoId: $error');
        }
      }
    }

    throw StateError('No playable audio stream');
  }

  /// Safe InnerTube `/youtubei/v1/search` bypassing `youtube_explode_dart`'s
  /// crashing `toDateTime()` parser, with guarded fallback to `_yt.search`.
  Future<List<String>> _searchAndRankVideos(Track track) async {
    final query = '${track.artist} ${track.title} official audio'.trim();
    final items = await _safeInnerTubeSearch(query);

    final results = items.isNotEmpty
        ? items
        : await _guardedExplodeSearch(query);

    if (results.isEmpty) return const [];

    final userQueryLower = '${track.artist} ${track.title}'.toLowerCase();
    final candidates = <_ScoredVideo>[];

    for (final v in results.take(15)) {
      if (v.isLive || v.id.isEmpty) continue;
      candidates.add(_ScoredVideo(v.id, _scoreCandidate(v, track, userQueryLower)));
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.take(4).map((c) => c.videoId).toList();
  }

  Future<List<_SafeSearchItem>> _safeInnerTubeSearch(String query) async {
    try {
      final resp = await _http
          .post(
            Uri.parse(_innerTubeSearchUrl),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
            },
            body: jsonEncode({
              'context': _innerTubeWebContext,
              'query': query,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode != 200) {
        debugPrint('[ZyloYT] InnerTube search HTTP ${resp.statusCode}');
        return const [];
      }

      final root = jsonDecode(resp.body);
      if (root is! Map<String, dynamic>) return const [];

      final contents = root['contents']?['twoColumnSearchResultsRenderer']
          ?['primaryContents']?['sectionListRenderer']?['contents'];
      if (contents is! List) return const [];

      final items = <_SafeSearchItem>[];
      for (final section in contents) {
        if (section is! Map<String, dynamic>) continue;
        final sectionItems = section['itemSectionRenderer']?['contents'];
        if (sectionItems is! List) continue;

        for (final entry in sectionItems) {
          if (entry is! Map<String, dynamic>) continue;
          final vr = entry['videoRenderer'];
          if (vr is! Map<String, dynamic>) continue;

          final videoId = (vr['videoId'] ?? '').toString().trim();
          if (videoId.isEmpty) continue;

          final title = _parseRunsText(vr['title']);
          final author = _parseRunsText(vr['ownerText'] ?? vr['longBylineText']);
          final lengthText = (vr['lengthText']?['simpleText'] ?? '').toString();
          final dur = parseDurationSafe(lengthText);

          // Check badges/overlay for live streams safely.
          final badges = (vr['badges'] as List?) ?? const [];
          final isLive = dur == null &&
              (lengthText.toUpperCase().contains('LIVE') ||
                  badges.any((b) =>
                      b is Map &&
                      (b['metadataBadgeRenderer']?['style'] ?? '')
                          .toString()
                          .toUpperCase()
                          .contains('LIVE')));

          final thumbs = (vr['thumbnail']?['thumbnails'] as List?) ?? const [];
          final artUrl = thumbs.isNotEmpty && thumbs.last is Map
              ? (thumbs.last['url'] ?? '').toString()
              : '';

          items.add(
            _SafeSearchItem(
              id: videoId,
              title: title,
              author: author,
              duration: dur,
              artworkUrl: artUrl,
              isLive: isLive,
            ),
          );
        }
      }
      return items;
    } catch (e) {
      debugPrint('[ZyloYT] Safe InnerTube search failed: $e');
      return const [];
    }
  }

  Future<List<_SafeSearchItem>> _guardedExplodeSearch(String query) async {
    try {
      final results =
          await _yt.search.search(query).timeout(const Duration(seconds: 5));
      return results
          .take(12)
          .map(
            (v) => _SafeSearchItem(
              id: v.id.value,
              title: v.title,
              author: v.author,
              duration: v.duration,
              artworkUrl: v.thumbnails.highResUrl,
              isLive: v.isLive,
            ),
          )
          .toList();
    } catch (e) {
      // Catches youtube_explode_dart FormatException / St... upload date bugs cleanly.
      debugPrint('[ZyloYT] Fallback search skipped safely: $e');
      return const [];
    }
  }

  /// Imports a public YouTube or YouTube Music playlist URL (`list=...`).
  Future<({String title, List<Track> tracks})> fetchPublicPlaylist(
    String urlOrId,
  ) async {
    final playlistId = extractPlaylistId(urlOrId);
    if (playlistId == null || playlistId.isEmpty) {
      throw StateError('Please paste a valid YouTube playlist link.');
    }

    // 1. Safe InnerTube browse endpoint (never crashes on upload dates).
    final viaInnerTube = await _safeInnerTubePlaylist(playlistId);
    if (viaInnerTube != null && viaInnerTube.tracks.isNotEmpty) {
      return viaInnerTube;
    }

    // 2. Guarded youtube_explode_dart fallback.
    try {
      final meta = await _yt.playlists
          .get(playlistId)
          .timeout(const Duration(seconds: 8));
      final videos = await _yt.playlists
          .getVideos(playlistId)
          .take(300)
          .toList()
          .timeout(const Duration(seconds: 20));
      final tracks = videos.map((v) {
        final author = v.author.replaceAll(' - Topic', '').trim();
        return Track(
          id: 'yt_${v.id.value}',
          title: _cleanVideoTitle(v.title),
          artist: author.isEmpty ? 'Unknown Artist' : author,
          album: meta.title,
          artworkUrl: v.thumbnails.highResUrl,
          duration: v.duration ?? Duration.zero,
          source: 'youtube',
          youtubeVideoId: v.id.value,
        );
      }).toList();
      return (title: meta.title, tracks: tracks);
    } catch (e) {
      debugPrint('[ZyloYT] Playlist import fallback failed: $e');
      throw StateError('Could not load that YouTube playlist. Make sure it is public.');
    }
  }

  static String? extractPlaylistId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters['list'] != null) {
      final id = uri.queryParameters['list']!.trim();
      if (id.isNotEmpty) return id;
    }
    if (RegExp(r'^[a-zA-Z0-9_-]{12,64}$').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  Future<({String title, List<Track> tracks})?> _safeInnerTubePlaylist(
    String playlistId,
  ) async {
    try {
      final browseId =
          playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
      final resp = await _http
          .post(
            Uri.parse(_innerTubeBrowseUrl),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
            },
            body: jsonEncode({
              'context': _innerTubeWebContext,
              'browseId': browseId,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;

      final root = jsonDecode(resp.body);
      if (root is! Map<String, dynamic>) return null;

      final playlistTitle =
          (root['metadata']?['playlistMetadataRenderer']?['title'] ??
                  'Imported Playlist')
              .toString()
              .trim();

      final tracks = <Track>[];
      _collectPlaylistVideoRenderers(root, playlistTitle, tracks);
      if (tracks.isEmpty) return null;
      return (title: playlistTitle, tracks: tracks);
    } catch (e) {
      debugPrint('[ZyloYT] Safe InnerTube playlist browse failed: $e');
      return null;
    }
  }

  void _collectPlaylistVideoRenderers(
    dynamic node,
    String playlistTitle,
    List<Track> out,
  ) {
    if (out.length >= 400) return;
    if (node is Map<String, dynamic>) {
      final pvr = node['playlistVideoRenderer'];
      if (pvr is Map<String, dynamic>) {
        final videoId = (pvr['videoId'] ?? '').toString().trim();
        if (videoId.isNotEmpty) {
          final rawTitle = _parseRunsText(pvr['title']);
          final artist =
              _parseRunsText(pvr['shortBylineText'] ?? pvr['longBylineText'])
                  .replaceAll(' - Topic', '')
                  .trim();
          final lenSec = safeInt(pvr['lengthSeconds']);
          final thumbs = (pvr['thumbnail']?['thumbnails'] as List?) ?? const [];
          final art = thumbs.isNotEmpty && thumbs.last is Map
              ? (thumbs.last['url'] ?? '').toString()
              : '';
          if (rawTitle.isNotEmpty && rawTitle != '[Deleted video]' && rawTitle != '[Private video]') {
            out.add(
              Track(
                id: 'yt_$videoId',
                title: _cleanVideoTitle(rawTitle),
                artist: artist.isEmpty ? 'Unknown Artist' : artist,
                album: playlistTitle,
                artworkUrl: art,
                duration: Duration(seconds: lenSec),
                source: 'youtube',
                youtubeVideoId: videoId,
              ),
            );
          }
        }
        return;
      }
      for (final value in node.values) {
        _collectPlaylistVideoRenderers(value, playlistTitle, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectPlaylistVideoRenderers(item, playlistTitle, out);
      }
    }
  }

  String _parseRunsText(dynamic obj) {
    if (obj is Map<String, dynamic>) {
      final simple = obj['simpleText'];
      if (simple is String && simple.isNotEmpty) return simple;
      final runs = obj['runs'];
      if (runs is List) {
        return runs
            .whereType<Map>()
            .map((r) => (r['text'] ?? '').toString())
            .join()
            .trim();
      }
    }
    return '';
  }

  String _cleanVideoTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\(official[^)]*\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[official[^\]]*\]', caseSensitive: false), '')
        .trim();
  }

  Map<String, String> _headersForStrategy(_ClientStrategy strategy) {
    final clientMap = strategy.client.payload['context']?['client'];
    final clientUa =
        clientMap is Map<String, dynamic> ? clientMap['userAgent'] : null;
    if (clientUa is String && clientUa.trim().isNotEmpty) {
      return {'User-Agent': clientUa.trim()};
    }
    return const {};
  }

  Future<({bool ok, String status})> _verifyStreamReachable(
    Uri url,
    Map<String, String> headers,
  ) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
      final req = await client.getUrl(url).timeout(const Duration(seconds: 2));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 2));
      final code = res.statusCode;
      await res.drain<void>();
      return (ok: code == 200 || code == 206, status: '$code');
    } catch (e) {
      return (ok: false, status: e.toString());
    } finally {
      client?.close(force: true);
    }
  }

  double _scoreCandidate(
    _SafeSearchItem video,
    Track track,
    String userQueryLower,
  ) {
    final titleLower = video.title.toLowerCase();
    final authorLower = video.author.toLowerCase();
    final artistLower = track.artist.toLowerCase();
    final trackLower = track.title.toLowerCase();

    var score = 0.0;
    if (titleLower.contains(trackLower)) score += 25;
    if (authorLower.contains(artistLower) || titleLower.contains(artistLower)) {
      score += 20;
    }

    // Strongly prefer official label / Topic / Official Audio over music videos.
    if (authorLower.endsWith('- topic') || authorLower.contains('topic')) {
      score += 65;
    }
    if (titleLower.contains('official audio')) score += 50;
    if (titleLower.contains('provided to youtube')) score += 45;
    if (authorLower.contains('official') || authorLower.contains('vevo')) {
      score += 20;
    }
    if (titleLower.contains('official lyric') ||
        titleLower.contains('lyric video')) {
      score += 12;
    }
    if (titleLower.contains('music video') ||
        titleLower.contains('official video')) {
      score -= 8; // Prefer studio audio over videos with intros/outros.
    }

    final videoDuration = video.duration;
    if (videoDuration != null && track.duration > Duration.zero) {
      final diffSec =
          (videoDuration.inSeconds - track.duration.inSeconds).abs();
      if (diffSec <= 2) {
        score += 65;
      } else if (diffSec <= 5) {
        score += 50;
      } else if (diffSec <= 12) {
        score += 20;
      } else if (diffSec <= 30) {
        score -= 10;
      } else if (diffSec > 60) {
        score -= 70;
      } else {
        score -= 35;
      }
    }

    for (final term in _unwantedModifiers) {
      if (titleLower.contains(term) && !userQueryLower.contains(term)) {
        score -= 60;
      }
    }
    return score;
  }

  AudioOnlyStreamInfo _pickBestAudioOnlyStream(
    List<AudioOnlyStreamInfo> streams, {
    required bool isHighQuality,
  }) {
    if (isHighQuality) {
      // High Quality: prioritize itag 251 (Opus/WebM, 48 kHz VBR) over itag 140 (128k AAC) on Android.
      if (!Platform.isIOS) {
        final itag251 = streams.where((s) => s.tag == 251).toList();
        if (itag251.isNotEmpty) return itag251.first;
        final opus = streams
            .where((s) => s.audioCodec.toLowerCase().contains('opus'))
            .toList()
          ..sort((a, b) =>
              b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
        if (opus.isNotEmpty) return opus.first;
      }
      final itag140 = streams.where((s) => s.tag == 140).toList();
      if (itag140.isNotEmpty) return itag140.first;
      final sorted = List<AudioOnlyStreamInfo>.from(streams)
        ..sort((a, b) =>
            b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
      return sorted.first;
    }

    // Data Saver: pick the lowest reliable audio-only bitrate stream (>= 40 kbps).
    final reliable = streams
        .where((s) => s.bitrate.bitsPerSecond >= 40000)
        .toList();
    final pool = reliable.isNotEmpty ? reliable : streams;
    final sorted = List<AudioOnlyStreamInfo>.from(pool)
      ..sort(
        (a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond),
      );
    return sorted.first;
  }

  DateTime? _extractExpiry(Uri url) {
    final expireParam = url.queryParameters['expire'];
    if (expireParam == null) return null;
    final epochSeconds = int.tryParse(expireParam);
    if (epochSeconds == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  }

  @override
  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10}) async {
    try {
      final items = await _safeInnerTubeSearch('${seed.artist} similar songs mix');
      final tracks = <Track>[];
      for (final v in items.take(limit * 2)) {
        if (v.isLive) continue;
        final dur = v.duration;
        if (dur == null || dur.inSeconds < 60 || dur.inSeconds > 600) continue;
        final cleanTitle = _cleanVideoTitle(v.title);
        final author = v.author.replaceAll(' - Topic', '').trim();
        if (cleanTitle.toLowerCase() == seed.title.toLowerCase()) continue;

        tracks.add(
          Track(
            id: 'yt_${v.id}',
            title: cleanTitle.isEmpty ? v.title : cleanTitle,
            artist: author.isEmpty ? seed.artist : author,
            album: 'Zylo Mix',
            artworkUrl: v.artworkUrl,
            duration: dur,
            source: 'youtube',
            youtubeVideoId: v.id,
          ),
        );
        if (tracks.length >= limit) break;
      }
      return tracks;
    } catch (e) {
      debugPrint('[ZyloYT] Related tracks skipped: $e');
      return const [];
    }
  }

  @override
  void invalidate(String trackId) {
    _streamCache.removeWhere((key, _) => key.startsWith('$trackId:'));
  }

  @override
  void clearCache() {
    _streamCache.clear();
    _rankedVideoIdCache.clear();
  }

  @override
  void dispose() {
    _yt.close();
    _http.close();
  }
}

class _ClientStrategy {
  const _ClientStrategy({
    required this.name,
    required this.client,
    required this.requireWatchPage,
  });

  final String name;
  final YoutubeApiClient client;
  final bool requireWatchPage;
}

class _SafeSearchItem {
  const _SafeSearchItem({
    required this.id,
    required this.title,
    required this.author,
    required this.duration,
    required this.artworkUrl,
    required this.isLive,
  });

  final String id;
  final String title;
  final String author;
  final Duration? duration;
  final String artworkUrl;
  final bool isLive;
}

class _ScoredVideo {
  const _ScoredVideo(this.videoId, this.score);
  final String videoId;
  final double score;
}
