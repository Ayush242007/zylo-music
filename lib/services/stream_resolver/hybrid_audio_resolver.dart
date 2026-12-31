import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'archive_audio_resolver.dart';
import 'audio_source_resolver.dart';
import 'saavn_audio_resolver.dart';
import 'youtube_audio_resolver.dart';

/// Silent Auto-only orchestrating resolver.
///
/// - Checks encrypted offline vault first (when available).
/// - High Quality: tries official studio audio (Saavn 320/160 kbps), YouTube
///   (`itag 251` Opus on Android, strictly MP4/AAC on iOS `AVPlayer`),
///   Internet Archive direct MP3/M4A (zero bot checks, instant Range seeking),
///   and a final free SoundCloud/web relay backup on iOS (since Android gets
///   SoundCloud from native `NewPipeExtractor`).
/// - Data Saver: prefers lowest reliable audio-only bitrate stream.
/// - Full per-source diagnostics go to `debugPrint` ONLY; callers receive a
///   neutral error message if every fallback fails.
class HybridAudioResolver implements AudioSourceResolver {
  HybridAudioResolver({
    YouTubeAudioResolver? youtube,
    SaavnAudioResolver? saavn,
    ArchiveAudioResolver? archive,
    this._offlineResolver,
    http.Client? httpClient,
  })  : _youtube = youtube ?? YouTubeAudioResolver(),
        _saavn = saavn ?? SaavnAudioResolver(),
        _archive = archive ?? ArchiveAudioResolver(),
        _http = httpClient ?? http.Client();

  static const String _webRelayBase = 'https://zylo-music.cloud.run';

  final YouTubeAudioResolver _youtube;
  final SaavnAudioResolver _saavn;
  final ArchiveAudioResolver _archive;
  final http.Client _http;
  final Future<ResolvedAudioStream?> Function(String trackId)? _offlineResolver;

  YouTubeAudioResolver get youtubeResolver => _youtube;
  SaavnAudioResolver get saavnResolver => _saavn;
  ArchiveAudioResolver get archiveResolver => _archive;

  @override
  Future<ResolvedAudioStream> resolveStream(
    Track track, {
    required AudioQuality quality,
    QualityTier? qualityTier,
    bool forceRefresh = false,
    int attempt = 0,
  }) async {
    // 1. Offline vault first (always playable instantly without data).
    if (!forceRefresh && _offlineResolver != null) {
      try {
        final offline = await _offlineResolver(track.id);
        if (offline != null) return offline;
      } catch (e) {
        debugPrint('[ZyloAudio] Offline vault lookup failed: $e');
      }
    }

    final tier = qualityTier ??
        (quality == AudioQuality.high
            ? QualityTier.highQuality
            : QualityTier.dataSaver);
    final isIOS = Platform.isIOS || Platform.isMacOS;

    // When the track already has an exact youtubeVideoId (e.g. imported from YouTube
    // Music playlist like "Safar" = zfWlGsiFDzk), prefer YouTube first so fuzzy
    // Saavn text search can never hijack it with a wrong/female/alternate version!
    final preferYouTubeFirst =
        attempt.isOdd || (track.youtubeVideoId?.trim().isNotEmpty ?? false);

    if (preferYouTubeFirst) {
      final order = <Future<ResolvedAudioStream> Function()>[
        () => _youtube.resolveStream(
              track,
              quality: quality,
              qualityTier: tier,
              forceRefresh: forceRefresh,
              attempt: attempt,
            ),
        () => _archive.resolveStream(
              track,
              quality: quality,
              qualityTier: tier,
              forceRefresh: forceRefresh,
              attempt: attempt,
            ),
        () => _saavn.resolveStream(
              track,
              quality: quality,
              qualityTier: tier,
              forceRefresh: forceRefresh,
              attempt: attempt,
            ),
        if (isIOS)
          () => _resolveViaWebRelay(
                track,
                isHighQuality: tier == QualityTier.highQuality,
              ),
      ];
      for (var i = 0; i < order.length; i++) {
        try {
          final timeoutSec = i == 0 ? (isIOS ? 13 : 12) : 8;
          final resolved =
              await order[i]().timeout(Duration(seconds: timeoutSec));
          if (!resolved.isExpired && resolved.uri.toString().isNotEmpty) {
            return resolved;
          }
        } catch (e) {
          debugPrint('[ZyloAudio] Source $i failed for "${track.title}": $e');
        }
      }
      throw StateError("Couldn't play this track. Tap to retry.");
    }

    final completer = Completer<ResolvedAudioStream>();
    final totalFallbackSources = isIOS ? 3 : 2;
    var finished = 0;
    var fallbacksStarted = false;
    Timer? hedgeTimer;

    void onOneFailed(String label, Object e) {
      debugPrint('[ZyloAudio] $label failed for "${track.title}": $e');
      finished += 1;
      if (finished >= totalFallbackSources && !completer.isCompleted) {
        if (isIOS) {
          // Final iOS backup: free web relay (gives SoundCloud HLS/MP3 + Archive.org parity).
          _resolveViaWebRelay(
            track,
            isHighQuality: tier == QualityTier.highQuality,
          ).then((resolved) {
            if (!completer.isCompleted &&
                !resolved.isExpired &&
                resolved.uri.toString().isNotEmpty) {
              completer.complete(resolved);
            } else if (!completer.isCompleted) {
              completer.completeError(
                StateError("Couldn't play this track. Tap to retry."),
              );
            }
          }).catchError((Object err) {
            debugPrint('[ZyloAudio] Web relay failed for "${track.title}": $err');
            if (!completer.isCompleted) {
              completer.completeError(
                StateError("Couldn't play this track. Tap to retry."),
              );
            }
          });
        } else {
          completer.completeError(
            StateError("Couldn't play this track. Tap to retry."),
          );
        }
      }
    }

    void startFallbacks() {
      if (fallbacksStarted || completer.isCompleted) return;
      fallbacksStarted = true;

      _youtube
          .resolveStream(
            track,
            quality: quality,
            qualityTier: tier,
            forceRefresh: forceRefresh,
            attempt: attempt,
          )
          .timeout(Duration(seconds: isIOS ? 13 : 12))
          .then((resolved) {
            if (!completer.isCompleted &&
                !resolved.isExpired &&
                resolved.uri.toString().isNotEmpty) {
              completer.complete(resolved);
            } else {
              onOneFailed('YouTube', 'empty/expired');
            }
          })
          .catchError((Object e) => onOneFailed('YouTube', e));

      if (isIOS) {
        _archive
            .resolveStream(
              track,
              quality: quality,
              qualityTier: tier,
              forceRefresh: forceRefresh,
              attempt: attempt,
            )
            .timeout(const Duration(seconds: 9))
            .then((resolved) {
              if (!completer.isCompleted &&
                  !resolved.isExpired &&
                  resolved.uri.toString().isNotEmpty) {
                completer.complete(resolved);
              } else {
                onOneFailed('Archive', 'empty/expired');
              }
            })
            .catchError((Object e) => onOneFailed('Archive', e));
      }
    }

    // Start fast Saavn studio resolution immediately when no exact youtubeVideoId exists.
    _saavn
        .resolveStream(
          track,
          quality: quality,
          qualityTier: tier,
          forceRefresh: forceRefresh,
          attempt: attempt,
        )
        .timeout(const Duration(seconds: 5))
        .then((resolved) {
          if (!completer.isCompleted &&
              !resolved.isExpired &&
              resolved.uri.toString().isNotEmpty) {
            completer.complete(resolved);
          } else {
            startFallbacks();
            onOneFailed('Saavn', 'empty/expired');
          }
        })
        .catchError((Object e) {
          startFallbacks();
          onOneFailed('Saavn', e);
        });

    // If primary hasn't answered in 750ms, hedge with YouTube (+ Archive.org on iOS).
    hedgeTimer = Timer(const Duration(milliseconds: 750), startFallbacks);

    try {
      return await completer.future.timeout(
        Duration(seconds: isIOS ? 20 : 14),
      );
    } catch (e) {
      debugPrint('[ZyloAudio] All sources failed for "${track.title}": $e');
      // Last-ditch Archive.org attempt on Android if both Saavn and NewPipe failed.
      if (!isIOS) {
        try {
          return await _archive
              .resolveStream(
                track,
                quality: quality,
                qualityTier: tier,
                forceRefresh: forceRefresh,
                attempt: attempt,
              )
              .timeout(const Duration(seconds: 8));
        } catch (err) {
          debugPrint('[ZyloAudio] Android Archive fallback failed: $err');
        }
      }
      // Never expose internal source names or exception classes to the UI.
      throw StateError("Couldn't play this track. Tap to retry.");
    } finally {
      hedgeTimer.cancel();
    }
  }

  /// Final iOS backup matching Android's NewPipeExtractor SoundCloud fallback.
  /// Resolves clean audio-only streams (MP3 / M4A / HLS) — zero video embeds.
  Future<ResolvedAudioStream> _resolveViaWebRelay(
    Track track, {
    required bool isHighQuality,
  }) async {
    final params = <String, String>{
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
      'duration': '${track.duration.inSeconds}',
      'quality': isHighQuality ? 'high' : 'saver',
    };
    final uri = Uri.parse('$_webRelayBase/api/stream').replace(
      queryParameters: params,
    );
    final resp = await _http
        .get(uri, headers: const {'User-Agent': 'ZyloIOS/1.2'})
        .timeout(const Duration(seconds: 7));
    if (resp.statusCode != 200) {
      throw StateError('Relay HTTP ${resp.statusCode}');
    }
    final json = jsonDecode(resp.body);
    if (json is! Map) throw StateError('Invalid relay response');

    final directUrl = (json['directUrl'] ?? '').toString().trim();
    final relUrl = (json['url'] ?? '').toString().trim();
    final chosen = directUrl.startsWith('https://')
        ? directUrl
        : (relUrl.startsWith('/') ? '$_webRelayBase$relUrl' : relUrl);
    final streamUri = Uri.tryParse(chosen);
    if (streamUri == null || chosen.isEmpty) {
      throw StateError('Empty relay URL');
    }

    final format = (json['format'] ?? 'mp3').toString().toLowerCase();
    final isHls = json['isHls'] == true || format == 'm3u8';
    final kbps = int.tryParse((json['bitrateKbps'] ?? '').toString()) ?? 128;
    final src = (json['source'] ?? 'relay').toString();
    return ResolvedAudioStream(
      uri: streamUri,
      videoId: track.id,
      bitrateKbps: kbps,
      codec: isHls
          ? 'AAC'
          : (format == 'm4a' ? 'AAC' : 'MP3'),
      mimeType: isHls
          ? 'application/x-mpegURL'
          : (format == 'm4a' ? 'audio/mp4' : 'audio/mpeg'),
      resolvedAt: DateTime.now(),
      expiresAt: DateTime.now().add(Duration(minutes: src == 'soundcloud' ? 8 : 30)),
      headers: const {},
      sourceLabel: 'ios_$src',
    );
  }

  @override
  Future<List<Track>> getRelatedTracks(Track seed, {int limit = 10}) async {
    try {
      final primary = await _saavn.getRelatedTracks(seed, limit: limit);
      if (primary.length >= 4) return primary;
      final secondary = await _youtube.getRelatedTracks(seed, limit: limit);
      return [...primary, ...secondary].take(limit).toList();
    } catch (e) {
      debugPrint('[ZyloAudio] Related tracks lookup failed: $e');
      return const [];
    }
  }

  @override
  void invalidate(String trackId) {
    _youtube.invalidate(trackId);
    _saavn.invalidate(trackId);
    _archive.invalidate(trackId);
  }

  @override
  void clearCache() {
    _youtube.clearCache();
    _saavn.clearCache();
    _archive.clearCache();
  }

  @override
  void dispose() {
    _youtube.dispose();
    _saavn.dispose();
    _archive.dispose();
    _http.close();
  }
}
