import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../models/track.dart';
import '../metadata/metadata_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

/// 100% free, zero-API-key infinite Smart Play & taste-learning radio engine.
///
/// Combines:
/// 1. Deezer public `artist/{id}/related` + 2nd-hop expansion (same-vibe peers)
/// 2. Saavn / YouTube related tracks (Bollywood, Punjabi & indie coverage)
/// 3. On-device taste profile (`SharedPreferences` + SQLite history):
///    - Play: +2   • Listen >45%: +3   • Like: +6   • Unlike: -2
///    - Early manual skip (2–30s / <40%): -2 + short-term skipped-artist avoid list
/// 4. Strict base-title deduplication + chart safety net so suggestions NEVER end!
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

  bool _tasteLoaded = false;
  final Map<String, int> _artistScores = {};
  final List<String> _recentSkipKeys = [];
  final List<String> _recentSkipArtists = [];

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
      // If user explicitly plays or likes a previously skipped artist, un-ban them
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
    int limit = 4,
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

    final exFirst = extractArtistNames(excludeArtist).isNotEmpty
        ? extractArtistNames(excludeArtist).first.toLowerCase()
        : '';

    final entries = combined.entries
        .where((e) => e.value > 0 && e.key != exFirst)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return entries.take(limit).map((e) => display[e.key]!).toList();
  }

  Future<List<Track>> getAutoplayNext({
    required Track seed,
    required Set<String> excludeIds,
    required Set<String> excludeCanonicalKeys,
    int limit = 12,
  }) async {
    await _ensureTasteLoaded();
    final tasteArtists = await _getTasteArtists(
      limit: 3,
      excludeArtist: seed.artist,
    );

    // Build strict excluded base-title set (seed + existing queue + recent skips)
    final excludedBaseTitles = <String>{
      baseTitleKey(seed.title),
      ..._recentSkipKeys.take(15),
    }..removeWhere((k) => k.isEmpty);
    for (final k in excludeCanonicalKeys) {
      final bk = baseTitleKey(k.split('|').first);
      if (bk.isNotEmpty) excludedBaseTitles.add(bk);
    }

    // Parallel discovery: Deezer related + StreamResolver related + user taste artists
    final futures = <Future<List<Track>>>[
      _metadata.getDeezerRelatedTracks(seed, limit: limit + 10),
      _streamResolver.getRelatedTracks(seed, limit: limit + 8),
      for (final ta in tasteArtists) _metadata.searchTracks(ta, limit: 8),
    ];

    final results = await Future.wait(futures);
    final peerPool = <Track>[...results[0]]..shuffle(_rng);
    final resolverPool = <Track>[...results[1]]..shuffle(_rng);
    final tastePools = results
        .skip(2)
        .map((list) => List<Track>.of(list)..shuffle(_rng))
        .toList();

    final seenIds = <String>{...excludeIds, seed.id};
    final seenTitles = <String>{...excludedBaseTitles};
    final artistCounts = <String, int>{};
    final out = <Track>[];

    bool tryAdd(Track track, {int maxPerArtist = 2, bool allowSkipped = false}) {
      if (track.id.isEmpty || seenIds.contains(track.id)) return false;
      if (excludeCanonicalKeys.contains(track.canonicalKey)) return false;
      if (!allowSkipped && isSkippedArtist(track.artist)) return false;
      if (isSameOrExcludedTitle(track.title, seenTitles)) return false;
      final bk = baseTitleKey(track.title);
      if (bk.isEmpty) return false;
      final primary = extractArtistNames(track.artist).isNotEmpty
          ? extractArtistNames(track.artist).first.toLowerCase()
          : 'unknown';
      if ((artistCounts[primary] ?? 0) >= maxPerArtist) return false;

      seenIds.add(track.id);
      seenTitles.add(bk);
      artistCounts[primary] = (artistCounts[primary] ?? 0) + 1;
      out.add(track);
      return true;
    }

    // Round-robin interleave: Deezer vibe peers -> user taste picks -> resolver picks
    for (var i = 0; i < 8 && out.length < limit; i++) {
      if (i < peerPool.length) tryAdd(peerPool[i], maxPerArtist: 2);
      for (final pool in tastePools) {
        if (i < pool.length && out.length < limit) {
          tryAdd(pool[i], maxPerArtist: 2);
        }
      }
      if (i < resolverPool.length && out.length < limit) {
        tryAdd(resolverPool[i], maxPerArtist: 2);
      }
    }

    if (out.length < limit) {
      for (final t in [...peerPool, ...tastePools.expand((e) => e), ...resolverPool]) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 2);
      }
    }

    // 2nd-hop expansion: pick a fresh peer track and expand its related artists
    // so long listening sessions NEVER hit a dead end!
    if (out.length < limit && out.isNotEmpty) {
      try {
        final hopSeed = out[_rng.nextInt(out.length)];
        final hopTracks = await _metadata.getDeezerRelatedTracks(
          hopSeed,
          limit: limit + 6,
        );
        hopTracks.shuffle(_rng);
        for (final t in hopTracks) {
          if (out.length >= limit) break;
          tryAdd(t, maxPerArtist: 2);
        }
      } catch (_) {}
    }

    // Endless safety net: top up from trending charts when a niche artist pool runs dry
    if (out.length < limit) {
      try {
        final charts = await _metadata.getTrendingCharts(limit: 30);
        charts.shuffle(_rng);
        for (final t in charts) {
          if (out.length >= limit) break;
          tryAdd(t, maxPerArtist: 2);
        }
      } catch (_) {}
    }

    return out;
  }

  /// Builds "Top Picks For You" seeded from recently played artists/tracks.
  Future<List<Track>> getTopPicksForYou({int limit = 16}) async {
    final recent = await _storage.getRecentlyPlayed(limit: 12);
    if (recent.isEmpty) {
      return _metadata.getTrendingCharts(limit: limit);
    }

    final topArtists = await _getTasteArtists(limit: 3);
    final picks = <Track>[];
    final seenTitles = recent.map((t) => baseTitleKey(t.title)).toSet();

    final futures = <Future<List<Track>>>[
      _metadata.getDeezerRelatedTracks(recent.first, limit: limit),
      if (topArtists.isNotEmpty)
        _metadata.searchTracks(topArtists.first, limit: 8),
    ];

    final lists = await Future.wait(futures);
    for (final list in lists) {
      for (final track in list) {
        final bk = baseTitleKey(track.title);
        if (bk.isNotEmpty && seenTitles.add(bk) && !isSkippedArtist(track.artist)) {
          picks.add(track);
        }
      }
    }

    if (picks.length < 6) {
      final charts = await _metadata.getTrendingCharts(limit: limit);
      for (final track in charts) {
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
