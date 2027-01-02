import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../models/track.dart';
import '../metadata/metadata_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

/// Free, zero-API-key AI Suggestion & Autoplay Engine for Zylo.
///
/// Key guarantees:
/// 1. **Same-Language & Same-Genre Fresh Discovery (no spam!):**
///    Queries Zylo's live Cloud Run suggestion engine (`https://zylo-music.cloud.run/api/related`)
///    FIRST so it works reliably even on Indian Jio/Airtel 5G networks where Deezer
///    is throttled or blocked. Falls back seamlessly to on-device Deezer + Saavn
///    matching when offline or unreachable.
/// 2. **Rolling 80-Song Anti-Repeat Memory:** Remembers recently suggested titles
///    so Autoplay NEVER loops the same 4–5 songs over and over.
/// 3. **Hard Spam & Junk Blocker:** Strictly rejects `"Top 50 Global"`,
///    `"Global Hardcore (Updated)"`, `"Dancefloor Hits 2015"`, `"Techno Bangers"`,
///    mashups, jukeboxes, slowed/reverb, 8D, lofi, remixes, karaoke, covers,
///    ringtones, status clips, bhajans, and self-titled spam tracks.
/// 4. **Zero Back-to-Back Same Artist** spacing + skip-adaptive cooling.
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
  final http.Client _client = http.Client();

  bool _tasteLoaded = false;
  final Map<String, int> _artistScores = {};
  final List<String> _recentSkipKeys = [];
  final List<String> _recentSkipArtists = [];
  final List<String> _recentlySuggestedKeys = [];

  static const int _maxRecentSuggested = 80;

  static const List<String> _junkTerms = [
    'top 50',
    'top 100',
    'top 40',
    'top hits',
    'global ',
    'hardcore',
    'dancefloor',
    'techno bangers',
    'hits 200',
    'hits 201',
    'hits 202',
    '(updated)',
    'updated)',
    'gym ',
    'workout mix',
    'jukebox',
    'mashup',
    'non stop',
    'non-stop',
    'slowed',
    'reverb',
    'lofi',
    'lo-fi',
    '8d',
    'karaoke',
    'instrumental',
    'ringtone',
    'whatsapp',
    'status',
    'bgm',
    'compilation',
    'best of',
    'mega mix',
    'megamix',
    'dj mix',
    'party mix',
    'dj remix',
    'remix',
    'sped up',
    'nightcore',
    'cover',
    'tribute',
    'sad version',
    'female version',
    'male version',
    'reprise',
    'unplugged',
    'acoustic version',
    'dialogue',
    'podcast',
    'bhajan',
    'aarti',
    'chalisa',
    'kirtan',
    'christmas',
    'jingle',
    'vol.',
    'playlist',
    'trance dance',
    'full album',
    'full video',
  ];

  static final RegExp _suffixNoise = RegExp(
    r'\s*-\s*(?:from|ost|slowed|reverb|lofi|lo-fi|remix|acoustic|reprise|unplugged|live|version|instrumental|karaoke|cover|8d|sped up|nightcore|radio edit|edit|extended|original|male|female|sad|duet).*$',
    caseSensitive: false,
  );

  static String baseTitleKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'\s*\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\s*\[[^\]]*\]'), ' ')
        .replaceAll(_suffixNoise, '')
        .replaceAll(RegExp(r'\s+(?:feat|ft)\.?\s+.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F]+', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> extractArtistNames(String raw) {
    return raw
        .split(RegExp(r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b|\band\b)\s*', caseSensitive: false))
        .map((s) => s.trim())
        .where((s) => s.length >= 2 && s.toLowerCase() != 'unknown artist')
        .take(3)
        .toList();
  }

  static String primaryArtistKey(String raw) {
    final list = extractArtistNames(raw);
    return list.isNotEmpty ? list.first.toLowerCase() : 'unknown';
  }

  static bool isJunkSuggestion(Track track, {Track? seed}) {
    final title = track.title.trim();
    if (title.isEmpty || title.length > 72) return true;
    final durSec = track.duration.inSeconds;
    if (durSec > 0 && (durSec < 95 || durSec > 540)) return true;

    // Reject self-titled spam entries (e.g., "Beenie Man — Beenie Man")
    final tk = baseTitleKey(title);
    final ak = baseTitleKey(primaryArtistKey(track.artist));
    if (tk.isNotEmpty && tk == ak) return true;

    // Reject generic "Global / Hits 2015 / DJ ..." spam artists
    final artistLower = track.artist.toLowerCase();
    for (final badArtist in const [
      'dancefloor hits',
      'techno bangers',
      'gym ',
      'party hits',
      'top 50',
      'top 100',
      'hits 201',
      'hits 202',
    ]) {
      if (artistLower.contains(badArtist)) return true;
    }

    final hay = '$title ${track.album}'.toLowerCase();
    final seedHay = '${seed?.title ?? ''} ${seed?.album ?? ''}'.toLowerCase();
    for (final term in _junkTerms) {
      if (hay.contains(term) && !seedHay.contains(term)) {
        return true;
      }
    }
    return false;
  }

  static bool isSameOrExcludedTitle(String candidateTitle, Set<String> excludedKeys) {
    final key = baseTitleKey(candidateTitle);
    if (key.isEmpty) return true;
    if (excludedKeys.contains(key)) return true;
    for (final ex in excludedKeys) {
      if (ex.length < 4) continue;
      if (key == ex || key.startsWith('$ex ') || ex.startsWith('$key ')) {
        return true;
      }
    }
    return false;
  }

  void _rememberSuggested(String titleKey) {
    if (titleKey.isEmpty) return;
    _recentlySuggestedKeys.remove(titleKey);
    _recentlySuggestedKeys.add(titleKey);
    if (_recentlySuggestedKeys.length > _maxRecentSuggested) {
      _recentlySuggestedKeys.removeRange(
        0,
        _recentlySuggestedKeys.length - _maxRecentSuggested,
      );
    }
  }

  bool isSkippedArtist(String artist) {
    if (_recentSkipArtists.isEmpty) return false;
    final lower = artist.toLowerCase();
    for (final s in _recentSkipArtists) {
      final ex = s.toLowerCase();
      if (ex.length >= 2 && lower.contains(ex)) return true;
    }
    return false;
  }

  Future<void> _ensureTasteLoaded() async {
    if (_tasteLoaded) return;
    _tasteLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.prefTasteProfileJson);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final artists = map['artists'];
      if (artists is Map<String, dynamic>) {
        artists.forEach((k, v) {
          final pts = (v as num?)?.toInt() ?? 0;
          if (pts != 0) _artistScores[k] = pts;
        });
      }
      final skips = map['skips'];
      if (skips is List) {
        _recentSkipKeys.addAll(skips.whereType<String>().take(25));
      }
      final skipArtists = map['skipArtists'];
      if (skipArtists is List) {
        _recentSkipArtists.addAll(skipArtists.whereType<String>().take(8));
      }
    } catch (_) {}
  }

  Future<void> _saveTaste() async {
    try {
      if (_artistScores.length > 55) {
        final entries = _artistScores.entries.toList()
          ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
        _artistScores
          ..clear()
          ..addEntries(entries.take(55));
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AppConstants.prefTasteProfileJson,
        jsonEncode({
          'artists': _artistScores,
          'skips': _recentSkipKeys.take(25).toList(),
          'skipArtists': _recentSkipArtists.take(8).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _bumpArtistTaste(Track track, int delta) async {
    await _ensureTasteLoaded();
    for (final artist in extractArtistNames(track.artist)) {
      final prev = _artistScores[artist] ?? 0;
      final next = (prev + delta).clamp(-10, 200);
      if (next == 0) {
        _artistScores.remove(artist);
      } else {
        _artistScores[artist] = next;
      }
      if (delta > 0) {
        final lower = artist.toLowerCase();
        _recentSkipArtists.removeWhere((x) => x.toLowerCase() == lower);
      }
    }
    await _saveTaste();
  }

  Future<void> recordPlay(Track track) => _bumpArtistTaste(track, 2);

  Future<void> recordFullListen(Track track) => _bumpArtistTaste(track, 3);

  Future<void> recordLike(Track track, {required bool liked}) =>
      _bumpArtistTaste(track, liked ? 6 : -2);

  Future<void> recordEarlySkip(Track track) async {
    await _ensureTasteLoaded();
    final bk = baseTitleKey(track.title);
    if (bk.isNotEmpty) {
      _recentSkipKeys.remove(bk);
      _recentSkipKeys.insert(0, bk);
      if (_recentSkipKeys.length > 25) {
        _recentSkipKeys.removeRange(25, _recentSkipKeys.length);
      }
    }
    final names = extractArtistNames(track.artist);
    if (names.isNotEmpty) {
      final primary = names.first;
      _recentSkipArtists.removeWhere(
        (x) => x.toLowerCase() == primary.toLowerCase(),
      );
      _recentSkipArtists.insert(0, primary);
      if (_recentSkipArtists.length > 8) {
        _recentSkipArtists.removeRange(8, _recentSkipArtists.length);
      }
    }
    await _bumpArtistTaste(track, -2);
  }

  Future<List<String>> _getTasteArtists({
    int limit = 2,
    String excludeArtist = '',
  }) async {
    await _ensureTasteLoaded();
    final combined = <String, int>{};
    final display = <String, String>{};

    _artistScores.forEach((name, pts) {
      if (pts <= 0 || isSkippedArtist(name)) return;
      final key = name.toLowerCase();
      combined[key] = (combined[key] ?? 0) + pts;
      display[key] = name;
    });

    final dbTop = await _storage.getTopArtists(limit: 10);
    for (var i = 0; i < dbTop.length; i++) {
      final a = dbTop[i];
      if (isSkippedArtist(a)) continue;
      final key = a.toLowerCase();
      combined[key] = (combined[key] ?? 0) + (8 - i).clamp(1, 8);
      display[key] ??= a;
    }

    final exFirst = primaryArtistKey(excludeArtist);
    final entries = combined.entries
        .where((e) => e.value > 0 && e.key != exFirst)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return entries.take(limit).map((e) => display[e.key]!).toList();
  }

  /// Calls Zylo's live Cloud Run recommendation API (reachable even when
  /// Deezer is blocked on Indian mobile networks like Jio/Airtel 5G).
  Future<List<Track>> _fetchCloudSuggestions({
    required Track seed,
    required List<String> topArtists,
    required Set<String> excludedTitleKeys,
    required Set<String> excludeIds,
    int limit = 16,
  }) async {
    try {
      final uri = Uri.https('zylo-music.cloud.run', '/api/related', {
        'artist': seed.artist,
        'title': seed.title,
        'topArtists': topArtists.join('|'),
        'excludeTitles': excludedTitleKeys.take(45).join('|'),
        'excludeIds': excludeIds.take(40).join(','),
        'excludeArtists': _recentSkipArtists.join('|'),
        'limit': limit.toString(),
      });
      final resp = await _client.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return const [];
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final list = (json['tracks'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map((m) {
        final durSec = (m['duration'] as num?)?.toInt() ?? 0;
        return Track(
          id: (m['id'] ?? '').toString(),
          title: (m['title'] ?? '').toString().trim(),
          artist: (m['artist'] ?? 'Unknown Artist').toString().trim(),
          album: (m['album'] ?? '').toString().trim(),
          artworkUrl: (m['artworkUrl'] ?? '').toString(),
          duration: Duration(seconds: durSec > 0 ? durSec : 0),
          source: (m['source'] ?? 'saavn').toString(),
        );
      }).where((t) => t.id.isNotEmpty && t.title.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<Track>> getAutoplayNext({
    required Track seed,
    required Set<String> excludeIds,
    required Set<String> excludeCanonicalKeys,
    int limit = 14,
  }) async {
    await _ensureTasteLoaded();
    final tasteArtists = await _getTasteArtists(
      limit: 2,
      excludeArtist: seed.artist,
    );

    // Exclude seed title + current queue + skipped + rolling last 80 suggestions!
    final excludedBaseTitles = <String>{
      baseTitleKey(seed.title),
      ..._recentSkipKeys.take(20),
      ..._recentlySuggestedKeys,
    }..removeWhere((k) => k.isEmpty);
    for (final k in excludeCanonicalKeys) {
      final bk = baseTitleKey(k.split('|').first);
      if (bk.isNotEmpty) excludedBaseTitles.add(bk);
    }

    final seenIds = <String>{...excludeIds, seed.id};
    final seenTitles = <String>{...excludedBaseTitles};
    final artistCounts = <String, int>{};
    final out = <Track>[];
    String lastArtist = primaryArtistKey(seed.artist);

    bool tryAdd(
      Track track, {
      int maxPerArtist = 2,
      bool avoidConsecutiveArtist = true,
    }) {
      if (track.id.isEmpty || seenIds.contains(track.id)) return false;
      if (excludeCanonicalKeys.contains(track.canonicalKey)) return false;
      if (isSkippedArtist(track.artist)) return false;
      if (isJunkSuggestion(track, seed: seed)) return false;
      if (isSameOrExcludedTitle(track.title, seenTitles)) return false;
      final bk = baseTitleKey(track.title);
      if (bk.isEmpty) return false;
      final pa = primaryArtistKey(track.artist);
      if (avoidConsecutiveArtist && pa == lastArtist) return false;
      if ((artistCounts[pa] ?? 0) >= maxPerArtist) return false;

      seenIds.add(track.id);
      seenTitles.add(bk);
      _rememberSuggested(bk);
      artistCounts[pa] = (artistCounts[pa] ?? 0) + 1;
      lastArtist = pa;
      out.add(track);
      return true;
    }

    // 1. Primary: Zylo Cloud Run AI Suggestion Engine (genre & language matched, fresh hits!)
    final cloudRecs = await _fetchCloudSuggestions(
      seed: seed,
      topArtists: tasteArtists,
      excludedTitleKeys: seenTitles,
      excludeIds: seenIds,
      limit: limit + 6,
    );
    for (final t in cloudRecs) {
      if (out.length >= limit) break;
      tryAdd(t, maxPerArtist: 1, avoidConsecutiveArtist: true);
    }
    if (out.length < limit) {
      for (final t in cloudRecs) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 2, avoidConsecutiveArtist: true);
      }
    }

    // 2. Fallback / Top-up: On-device Deezer graph + primary artist hits
    if (out.length < limit) {
      final futures = await Future.wait<List<Track>>([
        _metadata.getDeezerRelatedTracks(seed, limit: limit + 10),
        _streamResolver.getRelatedTracks(seed, limit: limit + 4),
      ]);
      final fallbackPool = <Track>[...futures[0], ...futures[1]]..shuffle(_rng);
      for (final t in fallbackPool) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 1, avoidConsecutiveArtist: true);
      }
      if (out.length < limit) {
        for (final t in fallbackPool) {
          if (out.length >= limit) break;
          tryAdd(t, maxPerArtist: 2, avoidConsecutiveArtist: true);
        }
      }
    }

    // 3. Last resort only if rolling 80-song history excluded almost everything:
    // clear ONLY oldest half of recently suggested memory and draw fresh real trending charts
    if (out.length < 4) {
      if (_recentlySuggestedKeys.length > 20) {
        _recentlySuggestedKeys.removeRange(0, _recentlySuggestedKeys.length ~/ 2);
      }
      final charts = await _metadata.getTrendingCharts(limit: 28);
      charts.shuffle(_rng);
      for (final t in charts) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 2, avoidConsecutiveArtist: true);
      }
    }

    return out;
  }

  /// Builds "Top Picks For You" seeded from recently played artists/tracks.
  Future<List<Track>> getTopPicksForYou({int limit = 16}) async {
    final recent = await _storage.getRecentlyPlayed(limit: 12);
    if (recent.isEmpty) {
      return _metadata.getTrendingCharts(limit: limit);
    }

    final seed = recent.first;
    final topArtists = await _getTasteArtists(limit: 2);
    final picks = <Track>[];
    final seenTitles = recent.map((t) => baseTitleKey(t.title)).toSet();

    final cloud = await _fetchCloudSuggestions(
      seed: seed,
      topArtists: topArtists,
      excludedTitleKeys: seenTitles,
      excludeIds: recent.map((t) => t.id).toSet(),
      limit: limit + 4,
    );
    for (final track in cloud) {
      if (isJunkSuggestion(track, seed: seed) || isSkippedArtist(track.artist)) {
        continue;
      }
      final bk = baseTitleKey(track.title);
      if (bk.isNotEmpty && seenTitles.add(bk)) picks.add(track);
      if (picks.length >= limit) return picks;
    }

    final fallback = await _metadata.getDeezerRelatedTracks(seed, limit: limit);
    for (final track in fallback) {
      if (isJunkSuggestion(track, seed: seed) || isSkippedArtist(track.artist)) {
        continue;
      }
      final bk = baseTitleKey(track.title);
      if (bk.isNotEmpty && seenTitles.add(bk)) picks.add(track);
      if (picks.length >= limit) break;
    }

    if (picks.length < 6) {
      final charts = await _metadata.getTrendingCharts(limit: limit);
      for (final track in charts) {
        if (isJunkSuggestion(track)) continue;
        final bk = baseTitleKey(track.title);
        if (bk.isNotEmpty && seenTitles.add(bk)) picks.add(track);
      }
    }

    return picks.take(limit).toList();
  }

  /// Tracks for a curated Mood/Genre preset using Deezer/iTunes public search.
  Future<List<Track>> getMoodTracks(MoodPreset preset, {int limit = 16}) {
    return _metadata.searchTracks(preset.query, limit: limit);
  }
}
