import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';

/// Safe, resilient YouTube (+ SoundCloud) audio-only resolver.
///
/// Key fixes:
/// - **Primary on Android: Native `NewPipeExtractor v0.27.2` (`zylo/newpipe`)**
///   solving late-2026 YouTube player/JS challenges right on the user's device
///   IP (with automatic YouTube search fallback when a YouTube Music Art Track
///   ID is unplayable, plus SoundCloud fallback!).
/// - **Fallback: `youtube_explode_dart`** for non-Android or backup attempts.
/// - **Safe InnerTube search:** bypasses `youtube_explode_dart` `search_list.dart`
///   `toDateTime()` crash (`FormatException: St...`) using `int.tryParse` only.
/// - **High Quality:** prefers official label / Topic / Official Audio tracks
///   and prioritizes `itag 251` (Opus/WebM, 48 kHz VBR) over `itag 140`.
class YouTubeAudioResolver implements AudioSourceResolver {
  YouTubeAudioResolver({YoutubeExplode? client, http.Client? httpClient})
      : _yt = client ?? YoutubeExplode(),
        _http = httpClient ?? http.Client();

  static const MethodChannel _newPipeChannel = MethodChannel('zylo/newpipe');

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
    'lofi',
    'lo-fi',
    'lo fi',
    'remix',
    'female version',
    'male version',
    'reprise',
    'unplugged',
    'acoustic',
    'sad version',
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

    // 1. On Android, use native NewPipeExtractor v0.27.2 first (handles YouTube
    //    Art Track fallbacks and SoundCloud backup directly on device IP).
    if (Platform.isAndroid) {
      final viaNewPipe = await _resolveViaNewPipe(
        track,
        isHighQuality: isHighQuality,
        skipExactId: attempt.isOdd,
      );
      if (viaNewPipe != null) {
        _streamCache[cacheKey] = viaNewPipe;
        return viaNewPipe;
      }
    }

    final isIOS = Platform.isIOS || Platform.isMacOS;
    final deadline = DateTime.now().add(
      Duration(milliseconds: isIOS ? 12000 : 5500),
    );
    final orderedStrategies = isIOS
        ? <_ClientStrategy>[
            _strategies[1], // ios
            _strategies[2], // androidVr
            _strategies[0], // androidSdkless
            _strategies[3], // android
            _strategies[4], // tv
          ]
        : _strategies;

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

      for (var s = 0; s < orderedStrategies.length; s++) {
        if (DateTime.now().isAfter(deadline)) break;

        final strategy = orderedStrategies[(attempt + s) % orderedStrategies.length];
        try {
          final manifest = await _yt.videos.streams
              .getManifest(
                videoId,
                ytClients: [strategy.client],
                requireWatchPage: strategy.requireWatchPage,
              )
              .timeout(Duration(seconds: isIOS ? 4 : 3));

          final audioStreams = manifest.audioOnly.toList();
          if (audioStreams.isEmpty) {
            debugPrint('[ZyloYT] ${strategy.name} returned 0 audioOnly streams for $videoId');
            continue;
          }

          final selected = _pickBestAudioOnlyStream(
            audioStreams,
            isHighQuality: isHighQuality,
          );
          if (selected == null || selected.url.toString().trim().isEmpty) {
            debugPrint(
              '[ZyloYT] ${strategy.name} $videoId had no AVPlayer-compatible MP4/AAC stream',
            );
            continue;
          }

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

  Future<ResolvedAudioStream?> _resolveViaNewPipe(
    Track track, {
    required bool isHighQuality,
    bool skipExactId = false,
  }) async {
    // 1. Try exact videoId first when present (fastest if video is playable).
    final exactId = track.youtubeVideoId?.trim() ?? '';
    if (!skipExactId && exactId.isNotEmpty) {
      try {
        final raw = await _newPipeChannel
            .invokeMapMethod<String, dynamic>('resolveYouTubeVideo', {
              'videoId': exactId,
              'highQuality': isHighQuality,
            })
            .timeout(const Duration(seconds: 7));
        final parsed = _mapNewPipeResult(raw);
        if (parsed != null) return parsed;
      } catch (e) {
        debugPrint('[ZyloNewPipe] exactId($exactId) skipped: $e');
      }
    }

    // 2. Search regular YouTube (solves YouTube Music Art Track IDs like
    //    zfWlGsiFDzk "Safar" -> 09Urt8CSQAA "Bayaan | Sherazam - Safar").
    final cleanTitle = _cleanSearchTitle(track.title);
    final primaryArtist = _primaryArtist(track.artist);
    final query = primaryArtist.isNotEmpty
        ? '$cleanTitle $primaryArtist'.trim()
        : cleanTitle;
    if (query.isEmpty) return null;

    try {
      final raw = await _newPipeChannel
          .invokeMapMethod<String, dynamic>('searchAndResolve', {
            'service': 'youtube',
            'query': query,
            'title': track.title,
            'artist': track.artist,
            'durationSeconds': track.duration.inSeconds,
            'highQuality': isHighQuality,
          })
          .timeout(const Duration(seconds: 10));
      final parsed = _mapNewPipeResult(raw);
      if (parsed != null) return parsed;
    } catch (e) {
      debugPrint('[ZyloNewPipe] YT search("$query") skipped: $e');
    }

    // 3. Final free backup: SoundCloud via NewPipeExtractor!
    try {
      final raw = await _newPipeChannel
          .invokeMapMethod<String, dynamic>('searchAndResolve', {
            'service': 'soundcloud',
            'query': query,
            'title': track.title,
            'artist': track.artist,
            'durationSeconds': track.duration.inSeconds,
            'highQuality': isHighQuality,
          })
          .timeout(const Duration(seconds: 8));
      final parsed = _mapNewPipeResult(raw);
      if (parsed != null) return parsed;
    } catch (e) {
      debugPrint('[ZyloNewPipe] SoundCloud search("$query") skipped: $e');
    }

    return null;
  }

  ResolvedAudioStream? _mapNewPipeResult(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    final urlStr = (raw['url'] ?? '').toString().trim();
    if (urlStr.isEmpty) return null;
    final uri = Uri.tryParse(urlStr);
    if (uri == null) return null;
    final kbps = safeInt(raw['bitrateKbps'], fallback: 128);
    final codec = (raw['codec'] ?? 'AAC').toString();
    final mime = (raw['mimeType'] ?? 'audio/mp4').toString();
    final videoId = (raw['videoId'] ?? '').toString();
    final source = (raw['sourceLabel'] ?? 'np_yt').toString();
    return ResolvedAudioStream(
      uri: uri,
      videoId: videoId,
      bitrateKbps: kbps > 0 ? kbps : 128,
      codec: codec,
      mimeType: mime,
      resolvedAt: DateTime.now(),
      expiresAt: _extractExpiry(uri),
      headers: const {},
      sourceLabel: source,
    );
  }

  /// Safe InnerTube `/youtubei/v1/search` bypassing `youtube_explode_dart`'s
  /// crashing `toDateTime()` parser, with guarded fallback to `_yt.search`.
  Future<List<String>> _searchAndRankVideos(Track track) async {
    final cleanTitle = _cleanSearchTitle(track.title);
    final primaryArtist = _primaryArtist(track.artist);
    final primaryQuery = primaryArtist.isNotEmpty
        ? '$cleanTitle $primaryArtist official audio'.trim()
        : '$cleanTitle official audio'.trim();
    var items = await _safeInnerTubeSearch(primaryQuery);

    // If niche/indie track returned few hits with "official audio", try broader query.
    if (items.length < 3 && primaryArtist.isNotEmpty) {
      final fallbackQuery = '$cleanTitle $primaryArtist'.trim();
      final extra = await _safeInnerTubeSearch(fallbackQuery);
      final seen = items.map((e) => e.id).toSet();
      items = [
        ...items,
        ...extra.where((e) => seen.add(e.id)),
      ];
    }

    final results = items.isNotEmpty
        ? items
        : await _guardedExplodeSearch(primaryQuery);

    if (results.isEmpty) return const [];

    final userQueryLower =
        '${track.artist} ${track.title} ${track.album}'.toLowerCase();
    final candidates = <_ScoredVideo>[];

    for (final v in results.take(18)) {
      if (v.isLive || v.id.isEmpty) continue;
      final s = scoreCandidate(
        videoTitle: v.title,
        videoAuthor: v.author,
        videoDuration: v.duration,
        track: track,
        userQueryLower: userQueryLower,
      );
      candidates.add(_ScoredVideo(v.id, s));
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    // Avoid picking a completely wrong-artist video if top score is deeply negative.
    final positive = candidates.where((c) => c.score >= -10).toList();
    final pool = positive.isNotEmpty ? positive : candidates;
    return pool.take(4).map((c) => c.videoId).toList();
  }

  /// Searches YouTube InnerTube safely for tracks (used as final fallback in
  /// Playlist Import so niche/regional/indie songs are almost never missed).
  Future<List<Track>> searchTracks(String query, {int limit = 10}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final items = await _safeInnerTubeSearch(trimmed);
      final tracks = <Track>[];
      for (final v in items) {
        if (v.isLive || v.id.isEmpty) continue;
        final dur = v.duration;
        if (dur != null && (dur.inSeconds < 30 || dur.inSeconds > 900)) {
          continue;
        }
        final cleanTitle = _cleanVideoTitle(v.title);
        final author = v.author.replaceAll(' - Topic', '').trim();
        tracks.add(
          Track(
            id: 'yt_${v.id}',
            title: cleanTitle.isEmpty ? v.title : cleanTitle,
            artist: author.isEmpty ? 'Unknown Artist' : author,
            album: 'YouTube Music',
            artworkUrl: v.artworkUrl,
            duration: dur ?? Duration.zero,
            source: 'youtube',
            youtubeVideoId: v.id,
          ),
        );
        if (tracks.length >= limit) break;
      }
      return tracks;
    } catch (e) {
      debugPrint('[ZyloYT] searchTracks failed for "$trimmed": $e');
      return const [];
    }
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

  static String _norm(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('&amp;', 'and')
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _containsWholePhrase(String haystack, String needle) {
    if (haystack.isEmpty || needle.isEmpty) return false;
    return ' $haystack '.contains(' $needle ');
  }

  static String _cleanSearchTitle(String raw) {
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
        .trim();
  }

  static List<String> _artistTokens(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed == 'unknown artist') return const [];
    return raw
        .split(RegExp(r'[,&/;]|\bfeat\.?\b|\bft\.?\b|\band\b|\bx\b', caseSensitive: false))
        .map(_norm)
        .where((t) => t.length >= 2)
        .toSet()
        .toList();
  }

  static String _primaryArtist(String raw) {
    final tokens = _artistTokens(raw);
    return tokens.isNotEmpty ? tokens.first : raw.trim();
  }

  /// Exposed for unit testing multi-artist and duration-aware scoring.
  static double scoreCandidate({
    required String videoTitle,
    required String videoAuthor,
    required Duration? videoDuration,
    required Track track,
    required String userQueryLower,
  }) {
    final titleLower = videoTitle.toLowerCase();
    final authorLower = videoAuthor.toLowerCase();
    final titleNorm = _norm(_cleanSearchTitle(videoTitle));
    final authorNorm = _norm(videoAuthor.replaceAll('- Topic', ''));
    final trackTitleNorm = _norm(_cleanSearchTitle(track.title));
    final albumNorm = _norm(_cleanSearchTitle(track.album));
    final artistTokens = _artistTokens(track.artist);

    var score = 0.0;
    if (trackTitleNorm.isNotEmpty) {
      if (titleNorm == trackTitleNorm) {
        score += 55;
      } else if (_containsWholePhrase(titleNorm, trackTitleNorm)) {
        score += 40;
      } else {
        score -= 50;
      }
    }

    var artistMatched = false;
    var matchedArtistCount = 0;
    for (final token in artistTokens) {
      if (_containsWholePhrase(authorNorm, token) ||
          _containsWholePhrase(titleNorm, token)) {
        artistMatched = true;
        matchedArtistCount += 1;
      }
    }

    if (artistMatched) {
      score += 65 + (matchedArtistCount > 1 ? 15 : 0);
    } else if (artistTokens.isNotEmpty) {
      // Never let another artist's "- Topic" upload beat the real track!
      score -= 95;
    }

    if (albumNorm.length >= 3 && _containsWholePhrase(titleNorm, albumNorm)) {
      score += 20;
    }

    // Prefer official label / Topic / Official Audio over music videos.
    if (authorLower.endsWith('- topic') || authorLower.contains('topic')) {
      score += artistMatched ? 65 : 5;
    }
    if (titleLower.contains('official audio')) score += artistMatched ? 45 : 10;
    if (titleLower.contains('provided to youtube')) {
      score += artistMatched ? 40 : 5;
    }
    if (authorLower.contains('official') || authorLower.contains('vevo')) {
      score += artistMatched ? 20 : 0;
    }
    if (titleLower.contains('official lyric') ||
        titleLower.contains('lyric video')) {
      score += 10;
    }
    if (titleLower.contains('music video') ||
        titleLower.contains('official video')) {
      score -= 8; // Prefer studio audio over videos with intros/outros.
    }

    if (videoDuration != null && track.duration > Duration.zero) {
      final diffSec = (videoDuration.inSeconds - track.duration.inSeconds).abs();
      if (diffSec <= 2) {
        score += 65;
      } else if (diffSec <= 5) {
        score += 50;
      } else if (diffSec <= 12) {
        score += 20;
      } else if (diffSec <= 25) {
        score -= 15;
      } else if (diffSec > 60) {
        score -= 80;
      } else {
        score -= 40;
      }
    }

    for (final term in _unwantedModifiers) {
      if (titleLower.contains(term) && !userQueryLower.contains(term)) {
        score -= 70;
      }
    }
    return score;
  }

  AudioOnlyStreamInfo? _pickBestAudioOnlyStream(
    List<AudioOnlyStreamInfo> streams, {
    required bool isHighQuality,
  }) {
    if (streams.isEmpty) return null;

    // Apple AVPlayer (iOS & macOS) CANNOT decode WebM/Opus audioOnly streams (itag 249/250/251).
    // Strictly keep MP4/M4A/AAC streams on Apple platforms in BOTH High Quality & Data Saver!
    final isApple = Platform.isIOS || Platform.isMacOS;
    final poolAll = isApple
        ? streams.where((s) {
            final container = s.container.name.toLowerCase();
            final codec = s.audioCodec.toLowerCase();
            return container == 'mp4' ||
                container == 'm4a' ||
                codec.contains('mp4a') ||
                codec.contains('aac') ||
                s.tag == 140 ||
                s.tag == 139 ||
                s.tag == 141;
          }).toList()
        : streams;
    if (poolAll.isEmpty) return null;

    if (isHighQuality) {
      // High Quality: prioritize itag 251 (Opus/WebM, 48 kHz VBR) over itag 140 (128k AAC) on Android.
      if (!isApple) {
        final itag251 = poolAll.where((s) => s.tag == 251).toList();
        if (itag251.isNotEmpty) return itag251.first;
        final opus = poolAll
            .where((s) => s.audioCodec.toLowerCase().contains('opus'))
            .toList()
          ..sort((a, b) =>
              b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
        if (opus.isNotEmpty) return opus.first;
      }
      final itag141 = poolAll.where((s) => s.tag == 141).toList();
      if (itag141.isNotEmpty) return itag141.first;
      final itag140 = poolAll.where((s) => s.tag == 140).toList();
      if (itag140.isNotEmpty) return itag140.first;
      final sorted = List<AudioOnlyStreamInfo>.from(poolAll)
        ..sort((a, b) =>
            b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
      return sorted.first;
    }

    // Data Saver: pick the lowest reliable audio-only bitrate stream (>= 40 kbps).
    final reliable = poolAll
        .where((s) => s.bitrate.bitsPerSecond >= 40000)
        .toList();
    final pool = reliable.isNotEmpty ? reliable : poolAll;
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
