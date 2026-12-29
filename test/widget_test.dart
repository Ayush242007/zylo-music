import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pulse/audio/auto_mix_engine.dart';
import 'package:pulse/core/utils/duration_formatter.dart';
import 'package:pulse/core/utils/lrc_parser.dart';
import 'package:pulse/models/app_settings.dart';
import 'package:pulse/models/audio_quality_settings.dart';
import 'package:pulse/models/track.dart';
import 'package:pulse/services/offline/vault_proxy_server.dart';
import 'package:pulse/services/playlist_io/playlist_io_service.dart';
import 'package:pulse/services/stream_resolver/audio_source_resolver.dart';
import 'package:pulse/services/stream_resolver/preload_cache_service.dart';
import 'package:pulse/services/stream_resolver/saavn_audio_resolver.dart';
import 'package:pulse/services/stream_resolver/youtube_audio_resolver.dart';

void main() {
  group('LrcParser', () {
    test('parses timestamps with centiseconds and sorts them', () {
      const raw = '''
[offset:0]
[00:12.50]Second line
[00:05.00]First line
[01:02.250]Third line
''';
      final lines = LrcParser.parse(raw);
      expect(lines.length, 3);
      expect(lines[0].text, 'First line');
      expect(lines[0].timestamp, const Duration(seconds: 5));
      expect(lines[1].text, 'Second line');
      expect(lines[1].timestamp, const Duration(seconds: 12, milliseconds: 500));
      expect(lines[2].text, 'Third line');
      expect(
        lines[2].timestamp,
        const Duration(minutes: 1, seconds: 2, milliseconds: 250),
      );
    });

    test('findActiveIndex returns exact active line for playback position', () {
      const raw = '''
[00:05.00]One
[00:10.00]Two
[00:20.00]Three
''';
      final lines = LrcParser.parse(raw);
      expect(LrcParser.findActiveIndex(lines, const Duration(seconds: 2)), -1);
      expect(LrcParser.findActiveIndex(lines, const Duration(seconds: 5)), 0);
      expect(LrcParser.findActiveIndex(lines, const Duration(seconds: 15)), 1);
      expect(LrcParser.findActiveIndex(lines, const Duration(seconds: 30)), 2);
    });
  });

  group('Track & formatters', () {
    test('upgrades Deezer and iTunes artwork to 1000px square', () {
      const dz = Track(
        id: 'dz_1',
        title: 'Test',
        artist: 'Artist',
        artworkUrl:
            'https://e-cdns-images.dzcdn.net/images/cover/abc/250x250-000000-80-0-0.jpg',
      );
      expect(dz.highResArtworkUrl, contains('1000x1000'));

      const it = Track(
        id: 'it_1',
        title: 'Test',
        artist: 'Artist',
        artworkUrl: 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg',
      );
      expect(it.highResArtworkUrl, contains('1000x1000bb.jpg'));
    });

    test('formats elapsed and remaining durations cleanly', () {
      expect(formatDuration(const Duration(minutes: 3, seconds: 7)), '3:07');
      expect(
        formatRemainingDuration(
          const Duration(minutes: 1),
          const Duration(minutes: 3, seconds: 30),
        ),
        '-2:30',
      );
    });
  });

  group('AppSettings & QualityTier migration', () {
    test('returns clamped crossfade duration when enabled and zero when off', () {
      const enabled = AppSettings(crossfadeEnabled: true, crossfadeDurationSeconds: 6);
      expect(enabled.effectiveCrossfadeDuration, const Duration(seconds: 6));

      const clamped = AppSettings(crossfadeEnabled: true, crossfadeDurationSeconds: 99);
      expect(clamped.effectiveCrossfadeDuration, const Duration(seconds: 12));

      const disabled = AppSettings(crossfadeEnabled: false, crossfadeDurationSeconds: 8);
      expect(disabled.effectiveCrossfadeDuration, Duration.zero);
    });

    test('migrates legacy lossless settings cleanly to highQuality', () {
      expect(QualityTier.fromKey('lossless'), QualityTier.highQuality);
      expect(QualityTier.fromKey('hi_res_lossless'), QualityTier.highQuality);
      expect(QualityTier.fromKey('data_saver'), QualityTier.dataSaver);

      final migrated = AudioQualitySettings.fromJson({
        'wifiQuality': 'hi_res_lossless',
        'mobileQuality': 'lossless',
      });
      expect(migrated.streamingQuality, QualityTier.highQuality);
    });
  });

  group('Resolver crash-safety & relaxed matching', () {
    test('YouTube safe parsers never throw on St... or malformed values', () {
      expect(YouTubeAudioResolver.parseDurationSafe('Streamed live'), isNull);
      expect(YouTubeAudioResolver.parseDurationSafe('LIVE'), isNull);
      expect(
        YouTubeAudioResolver.parseDurationSafe('3:42'),
        const Duration(minutes: 3, seconds: 42),
      );
      expect(
        YouTubeAudioResolver.parseDurationSafe('1:02:03'),
        const Duration(hours: 1, minutes: 2, seconds: 3),
      );
      expect(YouTubeAudioResolver.safeInt('Started 2h ago'), 2);
      expect(YouTubeAudioResolver.safeInt('invalid'), 0);
      expect(
        YouTubeAudioResolver.extractPlaylistId(
          'https://music.youtube.com/playlist?list=PL1234567890abcdef',
        ),
        'PL1234567890abcdef',
      );
    });

    test('Saavn relaxed matching accepts featured/punctuation variants', () {
      const track = Track(
        id: 't1',
        title: 'If You Believe',
        artist: 'Strive to Be feat. Patch Crowe',
        duration: Duration(seconds: 153),
      );
      final strict = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: 'If You Believe (Single)',
        candidateArtistsRaw: 'Strive to Be, Patch Crowe',
        durSec: 153,
        has320: true,
        track: track,
        relaxed: false,
      );
      expect(strict.artistMatched, isTrue);
      expect(strict.score, greaterThan(100));

      final relaxed = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: 'Death Wish Love (From Twisters)',
        candidateArtistsRaw: 'Benson Boone',
        durSec: 165,
        has320: false,
        track: const Track(
          id: 't2',
          title: 'Death Wish Love',
          artist: 'Twisters Soundtrack',
          duration: Duration(seconds: 160),
        ),
        relaxed: true,
      );
      expect(relaxed.score, greaterThan(20));
    });
  });

  group('PlaylistIoService', () {
    const io = PlaylistIoService();

    test('parses UTF-8 BOM CSV with quoted commas and auto-detects columns', () {
      const csv = '\uFEFF"Track Name","Artist Name(s)","Album Name","Duration (ms)"\n'
          '"Hello, World","Arijit Singh, Shreya","Love, Life","215000"\n';
      final parsed = io.parseFileBytes(
        fileName: 'my_playlist.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      expect(parsed.tracks.length, 1);
      expect(parsed.tracks.first.title, 'Hello, World');
      expect(parsed.tracks.first.artist, 'Arijit Singh, Shreya');
      expect(parsed.tracks.first.durationSeconds, 215);
    });

    test('rejects legacy .xls with helpful format prompt', () {
      expect(
        () => io.parseFileBytes(
          fileName: 'old.xls',
          bytes: Uint8List.fromList([0, 1, 2]),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('parses M3U8 and Apple Music XML playlists', () {
      const m3u = '#EXTM3U\n#EXTINF:200,The Weeknd - Blinding Lights\nhttps://example.com\n';
      final parsedM3u = io.parseFileBytes(
        fileName: 'mix.m3u8',
        bytes: Uint8List.fromList(utf8.encode(m3u)),
      );
      expect(parsedM3u.tracks.length, 1);
      expect(parsedM3u.tracks.first.title, 'Blinding Lights');
      expect(parsedM3u.tracks.first.artist, 'The Weeknd');

      const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
  <dict>
    <key>Tracks</key>
    <dict>
      <key>101</key>
      <dict>
        <key>Name</key><string>Candy</string>
        <key>Artist</key><string>Doja Cat</string>
        <key>Total Time</key><integer>190000</integer>
      </dict>
    </dict>
    <key>Playlists</key>
    <array>
      <dict><key>Name</key><string>Late Vibes</string></dict>
    </array>
  </dict>
</plist>
''';
      final parsedXml = io.parseFileBytes(
        fileName: 'library.xml',
        bytes: Uint8List.fromList(utf8.encode(xml)),
      );
      expect(parsedXml.suggestedName, 'Late Vibes');
      expect(parsedXml.tracks.length, 1);
      expect(parsedXml.tracks.first.title, 'Candy');
      expect(parsedXml.tracks.first.durationSeconds, 190);
    });
  });

  group('Vault AES-256-CTR seeking', () {
    test('decryptAesCtrRange matches plaintext byte-for-byte on unaligned slice', () async {
      final cipher = AesCtr.with256bits(macAlgorithm: MacAlgorithm.empty);
      final key = SecretKey(List<int>.generate(32, (i) => (i * 7 + 3) & 0xFF));
      final nonce = List<int>.generate(16, (i) => (i * 13 + 5) & 0xFF);
      final plaintext = List<int>.generate(1024, (i) => (i * 31 + 17) & 0xFF);

      final encrypted = await cipher.encrypt(
        plaintext,
        secretKey: key,
        nonce: nonce,
      );

      final tempDir = await Directory.systemTemp.createTemp('zylo_vault_test_');
      try {
        final file = File('${tempDir.path}/sample.pulse');
        await file.writeAsBytes(encrypted.cipherText);

        const start = 37;
        const end = 523;
        final decryptedSlice = await decryptAesCtrRange(
          encryptedFile: file,
          masterKey: key,
          baseNonce: nonce,
          start: start,
          endInclusive: end,
        );
        expect(decryptedSlice, equals(plaintext.sublist(start, end + 1)));

        final c = computeCtrCounterAtBlock(
          [...List<int>.filled(15, 0), 0xFE],
          3,
        );
        expect(c[14], 1);
        expect(c[15], 1);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('AutoMixEngine.equalPowerGains', () {
    test('keeps constant power across endpoints and midpoint', () {
      final start = AutoMixEngine.equalPowerGains(0.0);
      expect(start.outgoingGain, closeTo(1.0, 1e-6));
      expect(start.incomingGain, closeTo(0.0, 1e-6));

      final mid = AutoMixEngine.equalPowerGains(0.5);
      final power = mid.outgoingGain * mid.outgoingGain +
          mid.incomingGain * mid.incomingGain;
      expect(power, closeTo(1.0, 1e-6));
      expect(mid.outgoingGain, closeTo(math.sqrt(0.5), 1e-6));

      final end = AutoMixEngine.equalPowerGains(1.0);
      expect(end.outgoingGain, closeTo(0.0, 1e-6));
      expect(end.incomingGain, closeTo(1.0, 1e-6));
    });
  });

  group('PreloadCacheService', () {
    Track makeTrack(String id) => Track(
          id: id,
          title: 'Track $id',
          artist: 'Artist',
          album: 'Album',
          artworkUrl: '',
          duration: const Duration(minutes: 3),
        );

    test('preloads upcoming 2 tracks into local files, honors tier, and evicts old tracks', () async {
      final tempDir = await Directory.systemTemp.createTemp('zylo_preload_test_');
      final fakeBytes = Uint8List.fromList(List<int>.filled(4096, 7));
      final resolver = _FakeAudioResolver();
      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(fakeBytes),
          200,
          contentLength: fakeBytes.length,
          headers: const {'content-type': 'audio/mp4'},
        );
      });
      final cache = PreloadCacheService(
        resolver: resolver,
        maxUpcomingTracks: 2,
        maxCacheBytes: 64 * 1024,
        minValidAudioBytes: 1024,
        startupDelay: Duration.zero,
        httpClient: client,
        cacheDirOverride: tempDir,
      );

      try {
        await cache.init();
        cache.markActiveTrack('t0');
        cache.scheduleUpcoming(
          [makeTrack('t1'), makeTrack('t2'), makeTrack('t3')],
          qualityTier: QualityTier.highQuality,
          immediate: true,
        );

        await cache.statusSubject.stream
            .firstWhere((s) => s.readyTrackIds.length == 2)
            .timeout(const Duration(seconds: 5));

        expect(cache.isTrackReady('t1', qualityTier: QualityTier.highQuality), isTrue);
        expect(cache.isTrackReady('t2', qualityTier: QualityTier.highQuality), isTrue);
        expect(cache.isTrackReady('t3', qualityTier: QualityTier.highQuality), isFalse);
        expect(resolver.resolvedIds, ['t1', 't2']);

        // Instant hit serves local file:// stream.
        final hit = cache.getReadyStream('t1', qualityTier: QualityTier.highQuality);
        expect(hit, isNotNull);
        expect(hit!.sourceLabel, 'preload_cache');
        expect(hit.uri.scheme, 'file');
        expect(File.fromUri(hit.uri).existsSync(), isTrue);

        // Mismatched quality tier must NOT reuse wrong-tier cached file.
        expect(cache.getReadyStream('t1', qualityTier: QualityTier.dataSaver), isNull);

        // Advance queue to t1 -> t1 stays protected as active, t2 stays, t3 preloads.
        cache.markActiveTrack('t1');
        cache.scheduleUpcoming(
          [makeTrack('t2'), makeTrack('t3')],
          qualityTier: QualityTier.highQuality,
          immediate: true,
        );

        await cache.statusSubject.stream
            .firstWhere((s) => s.readyTrackIds.contains('t3'))
            .timeout(const Duration(seconds: 5));

        expect(cache.isTrackReady('t1'), isTrue);
        expect(cache.isTrackReady('t2'), isTrue);
        expect(cache.isTrackReady('t3'), isTrue);

        // Disabling preload clears upcoming files safely while keeping active t1.
        await cache.setEnabled(false);
        expect(cache.isTrackReady('t2'), isFalse);
        expect(cache.isTrackReady('t3'), isFalse);
        expect(cache.isTrackReady('t1'), isTrue);

        await cache.clearCache();
        expect(cache.currentStatus.totalBytes, 0);
      } finally {
        await cache.dispose();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('Exact song matching & Unicode safety', () {
    test('rejects wrong-artist Safar hijack on Saavn scoring', () {
      const target = Track(
        id: 'it_1770578896',
        title: 'Safar',
        artist: 'Bayaan & Sherazam',
        album: 'Safar - Single',
        duration: Duration(seconds: 217),
        source: 'itunes',
      );

      final wrongArtist = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: 'Safar',
        candidateArtistsRaw: 'Juss, Mixsingh',
        candidateAlbumRaw: 'Safar',
        durSec: 198,
        has320: true,
        track: target,
        relaxed: true,
      );
      expect(wrongArtist.artistMatched, isFalse);
      expect(wrongArtist.score, lessThan(40));

      final rightArtist = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: 'Safar',
        candidateArtistsRaw: 'Bayaan, Sherazam',
        candidateAlbumRaw: 'Safar',
        durSec: 217,
        has320: true,
        track: target,
        relaxed: false,
      );
      expect(rightArtist.artistMatched, isTrue);
      expect(rightArtist.score, greaterThan(200));

      final lofiSameArtist = SaavnAudioResolver.scoreTrackMatch(
        candidateTitleRaw: 'Safar (Lo-fi)',
        candidateArtistsRaw: 'Bayaan, Sherazam',
        candidateAlbumRaw: 'Safar (Lo-fi)',
        durSec: 217,
        has320: true,
        track: target,
        relaxed: false,
      );
      expect(rightArtist.score, greaterThan(lofiSameArtist.score));
    });

    test('YouTube scoring matches multi-artist Topic channel over wrong-artist Topic', () {
      const target = Track(
        id: 'it_1770578896',
        title: 'Safar',
        artist: 'Bayaan & Sherazam',
        album: 'Safar - Single',
        duration: Duration(seconds: 217),
      );

      final wrongScore = YouTubeAudioResolver.scoreCandidate(
        videoTitle: 'Safar',
        videoAuthor: 'Juss - Topic',
        videoDuration: const Duration(seconds: 198),
        track: target,
        userQueryLower: 'bayaan & sherazam safar',
      );
      final rightScore = YouTubeAudioResolver.scoreCandidate(
        videoTitle: 'Safar',
        videoAuthor: 'Bayaan - Topic',
        videoDuration: const Duration(seconds: 217),
        track: target,
        userQueryLower: 'bayaan & sherazam safar',
      );
      expect(rightScore, greaterThan(wrongScore + 150));
    });

    test('Hindi/Devanagari playlist rows produce distinct dedupeKeys', () {
      const row1 = ImportedTrackRow(
        title: 'सफ़र',
        artist: 'अरिजीत सिंह',
        durationSeconds: 366,
      );
      const row2 = ImportedTrackRow(
        title: 'तेरा यार हूँ मैं',
        artist: 'अरिजीत सिंह',
        durationSeconds: 264,
      );
      expect(row1.dedupeKey, isNot(equals(row2.dedupeKey)));
      expect(row1.dedupeKey.startsWith('|'), isFalse);
      expect(normalizeKey('सफ़र'), isNotEmpty);
    });

    test('YouTube Music CSV preserves exact YouTube ID and Image URL for Safar & Taare', () {
      const io = PlaylistIoService();
      const csv = '''No.,Title,Artist,Type,Duration,Plays/Views,Subtitle (Raw),Added At (IST),YouTube ID,YouTube Music URL,Image URL
12,Safar,Bayaan & Sherazam,song,,,Song • Bayaan & Sherazam,,zfWlGsiFDzk,https://music.youtube.com/watch?v=zfWlGsiFDzk,https://yt3.googleusercontent.com/safar=w544-h544-l90-rj
47,Taare,Farak,video,,,Farak,,OUilrtigWGg,https://music.youtube.com/watch?v=OUilrtigWGg,https://yt3.googleusercontent.com/taare=w544-h544-l90-rj
419,CANDY,ROSALÍA,song,,,Song • ROSALÍA,,hq6xn6kAp74,https://music.youtube.com/watch?v=hq6xn6kAp74,https://yt3.googleusercontent.com/candy=w544-h544-l90-rj
''';
      final parsed = io.parseFileBytes(
        fileName: 'Favorite-mcwitz.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      expect(parsed.tracks.length, 3);
      expect(parsed.tracks[0].preMatchedTrack?.youtubeVideoId, 'zfWlGsiFDzk');
      expect(parsed.tracks[0].preMatchedTrack?.artworkUrl, contains('safar'));
      expect(parsed.tracks[1].preMatchedTrack?.youtubeVideoId, 'OUilrtigWGg');
      expect(parsed.tracks[2].preMatchedTrack?.youtubeVideoId, 'hq6xn6kAp74');
    });
  });
}

class _FakeAudioResolver implements AudioSourceResolver {
  final List<String> resolvedIds = [];

  @override
  Future<ResolvedAudioStream> resolveStream(
    Track track, {
    required AudioQuality quality,
    QualityTier? qualityTier,
    bool forceRefresh = false,
    int attempt = 0,
  }) async {
    resolvedIds.add(track.id);
    return ResolvedAudioStream(
      uri: Uri.parse('https://example.com/${track.id}.m4a'),
      videoId: track.id,
      bitrateKbps: qualityTier == QualityTier.dataSaver ? 96 : 320,
      codec: 'aac',
      mimeType: 'audio/mp4',
      resolvedAt: DateTime.now(),
    );
  }

  @override
  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10}) async =>
      const [];

  @override
  void invalidate(String trackId) {}

  @override
  void clearCache() {}

  @override
  void dispose() {}
}
