import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';
import 'saavn_audio_resolver.dart';

/// Free direct audio-only resolver backed by Internet Archive (`archive.org`).
///
/// Serves clean progressive MP3 / M4A files with native HTTP Range support
/// (100% compatible with both iOS `AVPlayer` and Android `ExoPlayer` — zero
/// video, zero bot checks, instant seeking).
///
/// Uses strict title + artist + duration (±20s) matching and hard-rejects
/// covers, remixes, slowed/reverb, vocals-only, flips, and female/male edits.
class ArchiveAudioResolver implements AudioSourceResolver {
  ArchiveAudioResolver({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, ResolvedAudioStream> _streamCache = {};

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
    'tribute',
    'mashup',
    'bgm',
    'female version',
    'male version',
    'reprise',
    'unplugged',
    'acoustic',
    'sad version',
    'down pitched',
    'downpitched',
    'flip',
    'vocals only',
    'acapella',
    'percussion',
    're-upload',
    'reupload',
    'slowed version',
  ];

  static int _parseDurationSec(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return 0;
    if (s.contains(':')) {
      final parts = s.split(':').map((p) => double.tryParse(p.trim())).toList();
      if (parts.any((n) => n == null || n < 0)) return 0;
      if (parts.length == 2) return (parts[0]! * 60 + parts[1]!).round();
      if (parts.length == 3) {
        return (parts[0]! * 3600 + parts[1]! * 60 + parts[2]!).round();
      }
    }
    final n = double.tryParse(s);
    return (n != null && n > 0) ? n.round() : 0;
  }

  static bool _containsWholePhrase(String haystack, String needle) {
    if (haystack.isEmpty || needle.isEmpty) return false;
    return ' $haystack '.contains(' $needle ');
  }

  static ({double score, bool artistMatched}) _scoreText({
    required String candTitleRaw,
    required String candArtistsRaw,
    required int durSec,
    required Track track,
  }) {
    final tTitle = SaavnAudioResolver.normalizeText(
      SaavnAudioResolver.stripSubtitleAndFeat(track.title),
    );
    final cTitle = SaavnAudioResolver.normalizeText(
      SaavnAudioResolver.stripSubtitleAndFeat(candTitleRaw),
    );
    final cArt = SaavnAudioResolver.normalizeText(candArtistsRaw);
    final userText =
        '${SaavnAudioResolver.normalizeText(track.artist)} ${SaavnAudioResolver.normalizeText(track.title)} ${SaavnAudioResolver.normalizeText(track.album)}';
    final artistTokens = SaavnAudioResolver.splitArtistTokens(track.artist);

    if (tTitle.isEmpty || cTitle.isEmpty) {
      return (score: -999, artistMatched: false);
    }

    var score = 0.0;
    if (cTitle == tTitle) {
      score += 75;
    } else if (_containsWholePhrase(cTitle, tTitle) ||
        _containsWholePhrase(tTitle, cTitle)) {
      score += 50;
    } else {
      final qToks = tTitle.split(' ').where((w) => w.length >= 2).toSet();
      final cToks = cTitle.split(' ').where((w) => w.length >= 2).toSet();
      if (qToks.isEmpty || cToks.isEmpty) {
        return (score: -999, artistMatched: false);
      }
      final overlap = qToks.intersection(cToks).length / qToks.length;
      if (overlap >= 0.75) {
        score += 38;
      } else {
        return (score: -999, artistMatched: false);
      }
    }

    final rawLower = '${candTitleRaw.toLowerCase()} ${candArtistsRaw.toLowerCase()}';
    for (final term in _unwantedModifiers) {
      if (rawLower.contains(term) && !userText.contains(term)) {
        return (score: -999, artistMatched: false);
      }
    }

    var artistMatched = false;
    var matchedCount = 0;
    for (final tok in artistTokens) {
      if (_containsWholePhrase(cArt, tok) ||
          _containsWholePhrase(cTitle, tok)) {
        artistMatched = true;
        matchedCount += 1;
      }
    }
    if (artistMatched) {
      score += 60 + (matchedCount > 1 ? 15 : 0);
    } else if (artistTokens.isNotEmpty) {
      score -= 80;
    }

    final targetDur = track.duration.inSeconds;
    if (durSec > 0 && targetDur > 0) {
      final diff = (durSec - targetDur).abs();
      if (diff > 20) return (score: -999, artistMatched: false);
      if (diff <= 2) {
        score += 65;
      } else if (diff <= 5) {
        score += 50;
      } else if (diff <= 12) {
        score += 25;
      }
    }
    return (score: score, artistMatched: artistMatched);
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
      if (cached != null && !cached.isExpired) return cached;
    }

    final cleanTitle = SaavnAudioResolver.stripSubtitleAndFeat(track.title);
    final tWords = SaavnAudioResolver.normalizeText(cleanTitle)
        .split(' ')
        .where((w) => w.length >= 2)
        .take(5)
        .toList();
    if (tWords.isEmpty) {
      throw StateError('No archive query');
    }

    final primaryArtist = SaavnAudioResolver.primaryArtistName(track.artist);
    final knownArtist = primaryArtist.isNotEmpty &&
        primaryArtist.toLowerCase() != 'unknown artist';
    final artistWords = knownArtist
        ? SaavnAudioResolver.normalizeText(primaryArtist)
            .split(' ')
            .where((w) => w.length >= 2)
            .toList()
        : const <String>[];

    final titleClause =
        tWords.map((w) => 'title:(${Uri.encodeQueryComponent(w)})').join('+AND+');
    final aWord = artistWords.isNotEmpty ? artistWords.first : '';
    final lucene = aWord.isNotEmpty
        ? '($titleClause)+AND+(${Uri.encodeQueryComponent(aWord)})+AND+mediatype:audio'
        : '($titleClause)+AND+mediatype:audio';

    final searchUrl =
        'https://archive.org/advancedsearch.php?q=$lucene&fl[]=identifier,title,creator,downloads&sort[]=downloads+desc&rows=8&output=json';

    final searchResp = await _http
        .get(Uri.parse(searchUrl), headers: const {'User-Agent': 'ZyloPlayer/1.2'})
        .timeout(const Duration(seconds: 5));
    if (searchResp.statusCode != 200) {
      throw StateError('Archive search HTTP ${searchResp.statusCode}');
    }

    final searchJson = jsonDecode(searchResp.body);
    final respObj = searchJson is Map ? searchJson['response'] : null;
    final docs = respObj is Map ? respObj['docs'] : null;
    if (docs is! List || docs.isEmpty) {
      throw StateError('No archive matches');
    }

    final ranked = <({
      String id,
      String title,
      String creator,
      double score,
      bool artistMatched,
    })>[];

    for (final raw in docs) {
      if (raw is! Map) continue;
      final id = (raw['identifier'] ?? '').toString().trim();
      final title = (raw['title'] ?? '').toString();
      final creator = (raw['creator'] ?? '').toString();
      if (id.isEmpty) continue;
      final s = _scoreText(
        candTitleRaw: title,
        candArtistsRaw: '$creator $title',
        durSec: 0,
        track: track,
      );
      ranked.add((
        id: id,
        title: title,
        creator: creator,
        score: s.score,
        artistMatched: s.artistMatched,
      ));
    }
    ranked.sort((a, b) => b.score.compareTo(a.score));

    for (final cand in ranked.take(4)) {
      if (knownArtist && !cand.artistMatched) continue;
      if (cand.score < 50) continue;

      http.Response metaResp;
      try {
        metaResp = await _http
            .get(
              Uri.parse('https://archive.org/metadata/${Uri.encodeComponent(cand.id)}'),
              headers: const {'User-Agent': 'ZyloPlayer/1.2'},
            )
            .timeout(const Duration(seconds: 5));
        if (metaResp.statusCode != 200) continue;
      } catch (e) {
        debugPrint('[ZyloArchive] metadata(${cand.id}) failed: $e');
        continue;
      }

      final meta = jsonDecode(metaResp.body);
      final files = meta is Map ? meta['files'] : null;
      if (files is! List) continue;

      final candidates = <({
        String name,
        String ext,
        int durSec,
        int bitrateKbps,
        double score,
      })>[];

      for (final rawFile in files) {
        if (rawFile is! Map) continue;
        final name = (rawFile['name'] ?? '').toString().trim();
        final lower = name.toLowerCase();
        // MP3 & M4A only: universal native decoding & Range seeking on iOS AVPlayer.
        if (!lower.endsWith('.mp3') && !lower.endsWith('.m4a')) continue;
        final durSec = _parseDurationSec(rawFile['length']);
        if (durSec > 0 && durSec < 50) continue;
        final targetDur = track.duration.inSeconds;
        if (targetDur > 0 && durSec > 0 && (durSec - targetDur).abs() > 20) {
          continue;
        }
        final sizeBytes = int.tryParse((rawFile['size'] ?? '').toString()) ?? 0;
        if (sizeBytes > 25 * 1024 * 1024) continue;

        final bitrateRaw = (rawFile['bitrate'] ?? '')
            .toString()
            .replaceAll(RegExp(r'[^0-9]'), '');
        final bitrate = int.tryParse(bitrateRaw) ?? 160;
        final baseName = name
            .replaceAll(RegExp(r'\.(mp3|m4a)$', caseSensitive: false), '')
            .replaceAll(RegExp(r'[_-]+'), ' ');
        final fScore = _scoreText(
          candTitleRaw: baseName,
          candArtistsRaw: '${cand.creator} ${cand.title} $baseName',
          durSec: durSec,
          track: track,
        );
        if (fScore.score < 20) continue;

        final ext = lower.endsWith('.m4a') ? 'm4a' : 'mp3';
        final fmtBonus = ext == 'm4a' ? 18.0 : 16.0;
        final bitrateBonus = isHighQuality ? (bitrate / 64.0) : (-bitrate / 64.0);
        candidates.add((
          name: name,
          ext: ext,
          durSec: durSec,
          bitrateKbps: bitrate > 0 ? bitrate : 160,
          score: fScore.score + fmtBonus + bitrateBonus,
        ));
      }

      if (candidates.isEmpty) continue;
      candidates.sort((a, b) => b.score.compareTo(a.score));
      final best = candidates.first;
      final encodedName =
          best.name.split('/').map(Uri.encodeComponent).join('/');
      final uri = Uri.parse(
        'https://archive.org/download/${Uri.encodeComponent(cand.id)}/$encodedName',
      );
      final resolved = ResolvedAudioStream(
        uri: uri,
        videoId: cand.id,
        bitrateKbps: best.bitrateKbps,
        codec: best.ext == 'm4a' ? 'AAC' : 'MP3',
        mimeType: best.ext == 'm4a' ? 'audio/mp4' : 'audio/mpeg',
        resolvedAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(hours: 2)),
        headers: const {},
        sourceLabel: 'archive',
      );
      _streamCache[cacheKey] = resolved;
      return resolved;
    }

    throw StateError('No playable archive audio');
  }

  @override
  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10}) async =>
      const [];

  @override
  void invalidate(String trackId) {
    _streamCache.removeWhere((k, _) => k.startsWith('$trackId:'));
  }

  @override
  void clearCache() => _streamCache.clear();

  @override
  void dispose() => _http.close();
}
