import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../models/track.dart';
import '../metadata/metadata_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

class _SceneConfig {
  const _SceneConfig({
    required this.id,
    required this.artists,
    required this.freshQueries,
  });

  final String id;
  final List<String> artists;
  final List<String> freshQueries;
}

/// 100% free, zero-API-key Smart Play & taste-learning radio engine.
///
/// v2.0.1 upgrades:
/// - Scene & language awareness (e.g., AP Dhillon -> fresh modern Punjabi wave
///   peers like Karan Aujla, Shubh, Talwiinder, Diljit, Cheema Y, Arjan Dhillon)
/// - Strict junk filter (blocks mashups, jukeboxes, slowed/reverb, 8D, lofi,
///   remixes, ringtones, covers, bhajans, karaoke, sad/female versions, etc.)
/// - Primary-artist extraction & scene-locked taste mixing so switching vibes
///   never leaks unrelated genres into your queue
/// - Multi-hop Deezer + fresh year-targeted queries so autoplay never runs dry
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

  static const List<_SceneConfig> _scenes = [
    _SceneConfig(
      id: 'punjabi_wave',
      artists: [
        'AP Dhillon',
        'Karan Aujla',
        'Shubh',
        'Talwiinder',
        'Diljit Dosanjh',
        'Gurinder Gill',
        'Shinda Kahlon',
        'Prem Dhillon',
        'Arjan Dhillon',
        'Cheema Y',
        'Navaan Sandhu',
        'Tegi Pannu',
        'Wazir Patar',
        'Sidhu Moose Wala',
        'Jassa Dhillon',
        'Chani Nattan',
        'Inderpal Moga',
        'Hustinder',
        'Nirvair Pannu',
        'Harkirat Sangha',
        'Gulab Sidhu',
        'Jordan Sandhu',
        'Dhanda Nyoliwala',
        'Raf Saperra',
        'PropheC',
        'Ikky',
        'Gminxr',
        'MXRCI',
        'Intense',
        'Mani Longia',
        'Garry Sandhu',
        'Amrit Maan',
        'R Nait',
        'Harrdy Sandhu',
        'Guru Randhawa',
        'Parmish Verma',
        'Amrinder Gill',
        'Mankirt Aulakh',
        'Khan Bhaini',
        'Imran Khan',
        'Bilal Saeed',
        'Yo Yo Honey Singh',
      ],
      freshQueries: [
        'latest punjabi songs 2026',
        'new punjabi hits 2025',
        'punjabi hip hop new songs',
      ],
    ),
    _SceneConfig(
      id: 'desi_hiphop',
      artists: [
        'KR\$NA',
        'Seedhe Maut',
        'Divine',
        'Raftaar',
        'Talha Anjum',
        'Talhah Yunus',
        'Young Stunners',
        'Karma',
        'King',
        'Hanumankind',
        'Yashraj',
        'Ikka',
        'MC Stan',
        'Emiway Bantai',
        'Bella',
        'Paradox',
        'Kalam Ink',
        'Dino James',
        'Raga',
        'Chaar Diwaari',
        'Prabh Deep',
        'Naezy',
      ],
      freshQueries: [
        'desi hip hop hits 2025',
        'latest indian rap songs 2026',
      ],
    ),
    _SceneConfig(
      id: 'indie_urdu',
      artists: [
        'Bayaan',
        'Sherazam',
        'Hasan Raheem',
        'Abdul Hannan',
        'Kaifi Khalil',
        'Anuv Jain',
        'Prateek Kuhad',
        'Mitraz',
        'Aditya Rikhari',
        'AUR',
        'Zaeden',
        'Ritviz',
        'When Chai Met Toast',
        'The Local Train',
        'Osho Jain',
        'Dikshant',
        'Taba Chake',
        'Rovalio',
        'Maanu',
        'Ali Sethi',
        'Umair',
        'Samar Jafri',
        'Shamoon Ismail',
        'Darshan Raval',
      ],
      freshQueries: [
        'indian indie songs 2025',
        'latest indie pop hindi 2026',
      ],
    ),
    _SceneConfig(
      id: 'bollywood_modern',
      artists: [
        'Arijit Singh',
        'Pritam',
        'Vishal Mishra',
        'Jubin Nautiyal',
        'B Praak',
        'Shreya Ghoshal',
        'Atif Aslam',
        'Sachin-Jigar',
        'Sachet-Parampara',
        'Armaan Malik',
        'Mohit Chauhan',
        'KK',
        'Mithoon',
        'A.R. Rahman',
        'Sonu Nigam',
        'Stebin Ben',
        'Varun Jain',
        'Shilpa Rao',
        'Jasleen Royal',
        'Raghav Chaitanya',
        'Amit Trivedi',
        'Vishal-Shekhar',
      ],
      freshQueries: [
        'latest bollywood songs 2026',
        'new hindi hits 2025',
      ],
    ),
    _SceneConfig(
      id: 'global_pop_rnb',
      artists: [
        'The Weeknd',
        'Drake',
        'Travis Scott',
        'SZA',
        'Billie Eilish',
        'Dua Lipa',
        'Sabrina Carpenter',
        'Post Malone',
        'Kendrick Lamar',
        'Bruno Mars',
        'Justin Bieber',
        'Ariana Grande',
        'Taylor Swift',
        'Central Cee',
        'Future',
        'Metro Boomin',
        'Don Toliver',
        'Kanye West',
        'Frank Ocean',
        'Daniel Caesar',
        'Charlie Puth',
        'Ed Sheeran',
        'Coldplay',
      ],
      freshQueries: [
        'top pop hits 2026',
        'new english hip hop r&b 2025',
      ],
    ),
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

  static _SceneConfig? _detectScene(String artistRaw, [String titleRaw = '']) {
    final hay = '${artistRaw.toLowerCase()} ${titleRaw.toLowerCase()}';
    for (final scene in _scenes) {
      for (final a in scene.artists) {
        final al = a.toLowerCase();
        if (hay.contains(al)) return scene;
      }
    }
    if (RegExp(r'\b(punjabi|jatt|yaar|dil|gaddi|kudi|munda|velly|sher|pind)\b')
        .hasMatch(hay)) {
      return _scenes.first;
    }
    return null;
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
    int limit = 4,
    String excludeArtist = '',
    _SceneConfig? sceneFilter,
  }) async {
    await _ensureTasteLoaded();
    final combined = <String, int>{};
    final display = <String, String>{};

    bool matchesScene(String name) {
      if (sceneFilter == null) return true;
      final lower = name.toLowerCase();
      return sceneFilter.artists.any((a) => lower.contains(a.toLowerCase()));
    }

    _artistScores.forEach((name, pts) {
      if (pts <= 0 || isSkippedArtist(name) || !matchesScene(name)) return;
      final key = name.toLowerCase();
      combined[key] = (combined[key] ?? 0) + pts;
      display[key] = name;
    });

    final dbTop = await _storage.getTopArtists(limit: 12);
    for (var i = 0; i < dbTop.length; i++) {
      final a = dbTop[i];
      if (isSkippedArtist(a) || !matchesScene(a)) continue;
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
    int limit = 14,
  }) async {
    await _ensureTasteLoaded();
    final scene = _detectScene(seed.artist, seed.title);
    final seedPrimary = extractArtistNames(seed.artist).isNotEmpty
        ? extractArtistNames(seed.artist).first.toLowerCase()
        : '';

    // Only pull taste artists that match the active music scene so switching
    // to AP Dhillon stays locked onto fresh Punjabi hits!
    final tasteArtists = await _getTasteArtists(
      limit: 3,
      excludeArtist: seed.artist,
      sceneFilter: scene,
    );

    final scenePeers = <String>[];
    if (scene != null) {
      final pool = scene.artists
          .where((a) =>
              a.toLowerCase() != seedPrimary &&
              !isSkippedArtist(a) &&
              !tasteArtists.any((t) => t.toLowerCase() == a.toLowerCase()))
          .toList()
        ..shuffle(_rng);
      scenePeers.addAll(pool.take(5));
    }

    // Build strict excluded base-title set (seed + existing queue + recent skips)
    final excludedBaseTitles = <String>{
      baseTitleKey(seed.title),
      ..._recentSkipKeys.take(15),
    }..removeWhere((k) => k.isEmpty);
    for (final k in excludeCanonicalKeys) {
      final bk = baseTitleKey(k.split('|').first);
      if (bk.isNotEmpty) excludedBaseTitles.add(bk);
    }

    // Parallel discovery: scene peers (latest tracks!) + Deezer related + taste + resolver
    final peerQueries = scenePeers.map((a) async {
      final list = await _metadata.searchTracks('$a latest', limit: 6);
      if (list.length >= 3) return list;
      return _metadata.searchTracks(a, limit: 6);
    }).toList();

    final freshSceneQuery = scene != null
        ? _metadata.searchTracks(
            scene.freshQueries[_rng.nextInt(scene.freshQueries.length)],
            limit: 14,
          )
        : Future.value(const <Track>[]);

    final futures = await Future.wait<dynamic>([
      Future.wait(peerQueries),
      freshSceneQuery,
      _metadata.getDeezerRelatedTracks(seed, limit: limit + 8),
      Future.wait(tasteArtists.map((ta) => _metadata.searchTracks(ta, limit: 6))),
      _streamResolver.getRelatedTracks(seed, limit: limit + 6),
    ]);

    final scenePeerBuckets = (futures[0] as List<List<Track>>)
        .map((l) => List<Track>.of(l)..shuffle(_rng))
        .toList();
    final freshScenePool = List<Track>.of(futures[1] as List<Track>)..shuffle(_rng);
    final deezerPool = List<Track>.of(futures[2] as List<Track>)..shuffle(_rng);
    final tastePools = (futures[3] as List<List<Track>>)
        .map((l) => List<Track>.of(l)..shuffle(_rng))
        .toList();
    final resolverPool = List<Track>.of(futures[4] as List<Track>)..shuffle(_rng);

    final seenIds = <String>{...excludeIds, seed.id};
    final seenTitles = <String>{...excludedBaseTitles};
    final artistCounts = <String, int>{};
    final out = <Track>[];

    bool tryAdd(Track track, {int maxPerArtist = 2, bool requireScene = false}) {
      if (track.id.isEmpty || seenIds.contains(track.id)) return false;
      if (excludeCanonicalKeys.contains(track.canonicalKey)) return false;
      if (isSkippedArtist(track.artist)) return false;
      if (isJunkSuggestion(track, seed: seed)) return false;
      if (isSameOrExcludedTitle(track.title, seenTitles)) return false;
      if (requireScene && scene != null) {
        final lower = '${track.artist} ${track.title}'.toLowerCase();
        if (!scene.artists.any((a) => lower.contains(a.toLowerCase()))) {
          return false;
        }
      }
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

    // Round-robin interleave: fresh scene peers -> same-scene taste -> fresh scene hits -> Deezer peers
    for (var i = 0; i < 6 && out.length < limit; i++) {
      for (final bucket in scenePeerBuckets) {
        if (i < bucket.length && out.length < limit) {
          tryAdd(bucket[i], maxPerArtist: 2);
        }
      }
      for (final pool in tastePools) {
        if (i < pool.length && out.length < limit) {
          tryAdd(pool[i], maxPerArtist: 2);
        }
      }
      if (i < freshScenePool.length && out.length < limit) {
        tryAdd(freshScenePool[i], maxPerArtist: 2);
      }
      if (scene == null && i < deezerPool.length && out.length < limit) {
        tryAdd(deezerPool[i], maxPerArtist: 2);
      }
    }

    // Fill from remaining scene/peer pools (preferring scene-matched Deezer items first)
    for (final t in [
      ...scenePeerBuckets.expand((e) => e),
      ...freshScenePool,
      ...tastePools.expand((e) => e),
      ...deezerPool,
    ]) {
      if (out.length >= limit) break;
      tryAdd(t, maxPerArtist: 2, requireScene: scene != null);
    }

    // Relax scene requirement only if we still need tracks
    if (out.length < limit) {
      for (final t in [...deezerPool, ...resolverPool]) {
        if (out.length >= limit) break;
        tryAdd(t, maxPerArtist: 2);
      }
    }

    // 2nd-hop expansion: pick a fresh peer track and expand if still short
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

    // Endless safety net: top up from trending charts only when everything else dries up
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

    final seed = recent.first;
    final scene = _detectScene(seed.artist, seed.title);
    final topArtists = await _getTasteArtists(limit: 3, sceneFilter: scene);
    final picks = <Track>[];
    final seenTitles = recent.map((t) => baseTitleKey(t.title)).toSet();

    final peerPick = scene != null
        ? (List<String>.of(scene.artists)
              ..removeWhere(
                (a) => extractArtistNames(seed.artist)
                    .any((s) => s.toLowerCase() == a.toLowerCase()),
              )
              ..shuffle(_rng))
            .take(2)
            .toList()
        : const <String>[];

    final futures = await Future.wait<List<Track>>([
      for (final p in peerPick) _metadata.searchTracks('$p latest', limit: 6),
      if (topArtists.isNotEmpty)
        _metadata.searchTracks('${topArtists.first} latest', limit: 8),
      _metadata.getDeezerRelatedTracks(seed, limit: limit),
    ]);

    for (final list in futures) {
      for (final track in list) {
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
