import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';
import 'saavn_audio_resolver.dart';
import 'youtube_audio_resolver.dart';

/// Silent Auto-only orchestrating resolver.
///
/// - Checks encrypted offline vault first (when available).
/// - High Quality: tries official YouTube audio (`itag 251` Opus preferred)
///   and Saavn high-bitrate studio match (320/160 kbps), relaxing quietly to
///   lower-bitrate fallbacks before ever reporting failure.
/// - Data Saver: prefers lowest reliable audio-only bitrate stream.
/// - Full per-source diagnostics go to `debugPrint` ONLY; callers receive a
///   neutral error message if every fallback fails.
class HybridAudioResolver implements AudioSourceResolver {
  HybridAudioResolver({
    YouTubeAudioResolver? youtube,
    SaavnAudioResolver? saavn,
    this._offlineResolver,
  })  : _youtube = youtube ?? YouTubeAudioResolver(),
        _saavn = saavn ?? SaavnAudioResolver();

  final YouTubeAudioResolver _youtube;
  final SaavnAudioResolver _saavn;
  final Future<ResolvedAudioStream?> Function(String trackId)? _offlineResolver;

  YouTubeAudioResolver get youtubeResolver => _youtube;
  SaavnAudioResolver get saavnResolver => _saavn;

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

    // Fast, reliable Saavn-first with hedged YouTube fallback:
    // - On attempt 0: Saavn resolves direct 320k studio AAC MP4 in ~0.1–1.0s
    //   with ZERO headers/proxy overhead. If it hasn't finished within 750ms
    //   (or returns no match), YouTube starts in parallel and first valid wins.
    // When the track already has an exact youtubeVideoId (e.g. imported from YouTube
    // Music playlist like "Safar" = zfWlGsiFDzk), prefer YouTube/NewPipe first so
    // fuzzy Saavn text search can never hijack it with a wrong/female/alternate version!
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
        () => _saavn.resolveStream(
              track,
              quality: quality,
              qualityTier: tier,
              forceRefresh: forceRefresh,
              attempt: attempt,
            ),
      ];
      for (var i = 0; i < order.length; i++) {
        try {
          final resolved =
              await order[i]().timeout(const Duration(seconds: 12));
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
    var finished = 0;
    var ytStarted = false;
    Timer? hedgeTimer;

    void tryStartYouTube() {
      if (ytStarted || completer.isCompleted) return;
      ytStarted = true;
      _youtube
          .resolveStream(
            track,
            quality: quality,
            qualityTier: tier,
            forceRefresh: forceRefresh,
            attempt: attempt,
          )
          .timeout(const Duration(seconds: 12))
          .then((resolved) {
            if (!completer.isCompleted &&
                !resolved.isExpired &&
                resolved.uri.toString().isNotEmpty) {
              completer.complete(resolved);
            } else {
              finished += 1;
              if (finished >= 2 && !completer.isCompleted) {
                completer.completeError(
                  StateError("Couldn't play this track. Tap to retry."),
                );
              }
            }
          })
          .catchError((Object e) {
            debugPrint('[ZyloAudio] Fallback failed for "${track.title}": $e');
            finished += 1;
            if (finished >= 2 && !completer.isCompleted) {
              completer.completeError(
                StateError("Couldn't play this track. Tap to retry."),
              );
            }
          });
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
            finished += 1;
            tryStartYouTube();
          }
        })
        .catchError((Object e) {
          debugPrint('[ZyloAudio] Primary failed for "${track.title}": $e');
          finished += 1;
          tryStartYouTube();
          if (finished >= 2 && !completer.isCompleted) {
            completer.completeError(
              StateError("Couldn't play this track. Tap to retry."),
            );
          }
        });

    // If primary hasn't answered in 750ms, hedge with YouTube/NewPipe in parallel.
    hedgeTimer = Timer(const Duration(milliseconds: 750), tryStartYouTube);

    try {
      return await completer.future.timeout(const Duration(seconds: 14));
    } catch (e) {
      debugPrint('[ZyloAudio] All sources failed for "${track.title}": $e');
      // Never expose internal source names or exception classes to the UI.
      throw StateError("Couldn't play this track. Tap to retry.");
    } finally {
      hedgeTimer.cancel();
    }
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
  }

  @override
  void clearCache() {
    _youtube.clearCache();
    _saavn.clearCache();
  }

  @override
  void dispose() {
    _youtube.dispose();
    _saavn.dispose();
  }
}
