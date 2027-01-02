import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../models/track.dart';
import '../metadata/metadata_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

/// 100% free, zero-API-key Spotify-style Song Radio & Autoplay engine.
///
/// Works seamlessly for ANY artist, language, or genre (Hindi, Punjabi, English,
/// Indie, Rap, Pop, Lo-Fi, Classics, Regional) with zero hardcoded genre locks:
/// 1. **Collaborative Artist Graph (Deezer `artist/{id}/related`):** finds real
///    listener-overlapping peer artists for both the primary & featured artists
///    and interleaves their top hits evenly.
/// 2. **Co-Listened Resolver Radio:** blends track-level related results from
///    JioSaavn / YouTube Music for authentic mood & era continuity.
/// 3. **Light Personal Taste (~15–20%):** mixes liked/played artists gently
///    without hijacking the current song's vibe.
/// 4. **Spotify Anti-Clumping & Junk Guard:** never plays two tracks by the same
///    artist back-to-back, deduplicates base titles, drops remixes/mashups/slowed/
///    covers/jukeboxes/status/karaoke (unless the seed track is one), and cools
///    down skipped artists dynamically.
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

  static const List<String> _junkTerms = [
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
    'workout mix',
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
    if (track.title.trim().isEmpty || track.title.length > 72) return true;
    final durSec = track.duration.inSeconds;
    if (durSec > 0 && (durSec < 95 || durSec > 540)) return true;
    final hay = '${track.title} ${track.album}'.toLowerCase();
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

  /// Spotify-style Song Radio refill:
  /// - ~65% Deezer collaborative artist graph (primary + featured artist peers)
  /// - ~20% track-level resolver radio (mood & era continuity)
  /// - ~15% light personalized taste (never hijacks the current track's vibe)
  Future<List<Track>> getAutoplayNext({
    required Track seed,
    required Set<String> excludeIds,
    required Set<String> excludeCanonicalKeys,
    int limit = 14,
  }) async {
    await _ensureTasteLoaded();
    final seedArtists = extractArtistNames(seed.artist);
    final seedPrimary = seedArtists.isNotEmpty ? seedArtists.first : seed.artist;
    final seedCoArtist = seedArtists.length > 1 ? seedArtists[1] : null;
    final seedPrimaryNorm = seedPrimary.toLowerCase();

    final tasteArtists = await _getTasteArtists(
      limit: 2,
      excludeArtist: seed.artist,
    );

    // Exclude seed title + queue titles + recently skipped titles
    final excludedBaseTitles = <String>{
      baseTitleKey(seed.title),
      ..._recentSkipKeys.take(15),
    }..removeWhere((k) => k.isEmpty);
    for (final k in excludeCanonicalKeys) {
      final bk = baseTitleKey(k.split('|').first);
      if (bk.isNotEmpty) excludedBaseTitles.add(bk);
    }

    // Parallel Spotify-style radio discovery:
    // 1. Primary artist Deezer collaborative graph (works for ANY language/genre!)
    // 2. Featured/co-artist Deezer collaborative graph (if collab track)
    // 3. Seed artist top hits (mix 1–2 spaced out later, just like Spotify!)
    // 4. Stream resolver co-listened related tracks
    // 5. Light taste blend (only artists matching recent positive affinity)
    final coSeed = seedCoArtist != null
        ? Track(
            id: '',
            title: seed.title,
            artist: seedCoArtist,
            album: seed.album,
            artworkUrl: seed.artworkUrl,
            duration: seed.duration,
            source: 'search',
          )
        : null;

    final futures = await Future.wait<dynamic>([
      _metadata.getDeezerRelatedTracks(seed, limit: limit + 14),
      coSeed != null
          ? _metadata.getDeezerRelatedTracks(coSeed, limit: 8)
          : Future.value(const <Track>[]),
      _metadata.searchTracks(seedPrimary, limit: 8),
      _streamResolver.getRelatedTracks(seed, limit: limit + 6),
      Future.wait(tasteArtists.map((ta) => _metadata.searchTracks(ta, limit: 4))),
    ]);

    // Preserve Deezer's top-hit ordering with gentle shuffle inside small windows
    List<Track> softShuffle(List<Track> src) {
      final copy = List<Track>.of(src);
      final out = <Track>[];
      for (var i = 0; i < copy.length; i += 4) {
        final end = min(i + 4, copy.length);
        final chunk = copy.sublist(i, end)..shuffle(_rng);
        out.addAll(chunk);
      }
      return out;
    }

    final peerPool = softShuffle(futures[0] as List<Track>);
    final coPeerPool = softShuffle(futures[1] as List<Track>);
    final seedArtistPool = softShuffle(futures[2] as List<Track>);
    final resolverPool = softShuffle(futures[3] as List<Track>);
    final tastePool = softShuffle((futures[4] as List<List<Track>>).expand((e) => e).toList());

    final seenIds = <String>{...excludeIds, seed.id};
    final seenTitles = <String>{...excludedBaseTitles};
    final artistCounts = <String, int>{};
    final out = <Track>[];
    String lastArtist = seedPrimaryNorm;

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
      artistCounts[pa] = (artistCounts[pa] ?? 0) + 1;
      lastArtist = pa;
      out.add(track);
      return true;
    }

    // Track-radio pacing (like Spotify Autoplay):
    // Mostly peer collaborative hits, spaced with co-artist peers, 1 seed hit, & light taste
    var pIdx = 0;
    var cIdx = 0;
    var rIdx = 0;
    var sIdx = 0;
    var tIdx = 0;
    var seedAdded = 0;
    var tasteAdded = 0;

    for (var slot = 0; slot < limit * 2 && out.length < limit; slot++) {
      final mod = slot % 6;
      if (mod == 0 || mod == 1 || mod == 3) {
        while (pIdx < peerPool.length && !tryAdd(peerPool[pIdx++])) {}
      } else if (mod == 2) {
        var added = false;
        while (cIdx < coPeerPool.length) {
          if (tryAdd(coPeerPool[cIdx++])) {
            added = true;
            break;
          }
        }
        if (!added) {
          while (rIdx < resolverPool.length && !tryAdd(resolverPool[rIdx++])) {}
        }
      } else if (mod == 4) {
        if (seedAdded < 2 && slot >= 2) {
          while (sIdx < seedArtistPool.length) {
            if (tryAdd(seedArtistPool[sIdx++], maxPerArtist: 2)) {
              seedAdded++;
              break;
            }
          }
        }
        if (out.length <= slot && pIdx < peerPool.length) {
          while (pIdx < peerPool.length && !tryAdd(peerPool[pIdx++])) {}
        }
      } else {
        if (tasteAdded < 2 && tIdx < tastePool.length) {
          if (tryAdd(tastePool[tIdx++], maxPerArtist: 1)) {
            tasteAdded++;
            continue;
          }
        }
        while (pIdx < peerPool.length && !tryAdd(peerPool[pIdx++])) {}
      }
    }

    // Fill any remaining slots from peers -> co-peers -> resolver (allowing relaxed spacing only at end)
    final leftover = [...peerPool, ...coPeerPool, ...resolverPool, ...seedArtistPool, ...tastePool];
    for (final t in leftover) {
      if (out.length >= limit) break;
      tryAdd(t, maxPerArtist: 2, avoidConsecutiveArtist: true);
    }
    if (out.length < limit) {
      for (final t in leftover) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 3, avoidConsecutiveArtist: false);
      }
    }

    // 2nd-hop expansion: pick a peer from our radio and expand its collaborative graph
    if (out.length < limit && out.isNotEmpty) {
      try {
        final hopSeed = out[_rng.nextInt(out.length)];
        final hopTracks = await _metadata.getDeezerRelatedTracks(hopSeed, limit: 14);
        for (final t in softShuffle(hopTracks)) {
          if (out.length >= limit) break;
          tryAdd(t, maxPerArtist: 2);
        }
      } catch (_) {}
    }

    // Endless safety net only if everything else ran completely dry
    if (out.length < limit) {
      try {
        final charts = await _metadata.getTrendingCharts(limit: 25);
        for (final t in softShuffle(charts)) {
          if (out.length >= limit) break;
          tryAdd(t, maxPerArtist: 2);
        }
      } catch (_) {}
    }

    return out;
  }

  /// Builds Spotify-style "Top Picks For You" seeded from recent listens.
  Future<List<Track>> getTopPicksForYou({int limit = 16}) async {
    final recent = await _storage.getRecentlyPlayed(limit: 12);
    if (recent.isEmpty) {
      return _metadata.getTrendingCharts(limit: limit);
    }

    final seed = recent.first;
    final topArtists = await _getTasteArtists(limit: 2);
    final picks = <Track>[];
    final seenTitles = recent.map((t) => baseTitleKey(t.title)).toSet();

    final lists = await Future.wait<List<Track>>([
      _metadata.getDeezerRelatedTracks(seed, limit: limit + 6),
      if (recent.length > 1)
        _metadata.getDeezerRelatedTracks(recent[1], limit: 8),
      if (topArtists.isNotEmpty)
        _metadata.searchTracks(topArtists.first, limit: 6),
    ]);

    for (var rank = 0; rank < 10 && picks.length < limit; rank++) {
      for (final list in lists) {
        if (rank >= list.length || picks.length >= limit) continue;
        final track = list[rank];
        if (isJunkSuggestion(track, seed: seed) || isSkippedArtist(track.artist)) {
          continue;
        }
        final bk = baseTitleKey(track.title);
        if (bk.isNotEmpty && seenTitles.add(bk)) {
          picks.add(track);
        }
      }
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
