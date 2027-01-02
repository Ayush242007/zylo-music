import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../audio/pulse_audio_handler.dart';

/// Bridges live playback metadata and state to native Home Screen widgets
/// (Android AppWidgets 4×1 / 4×2 and iOS WidgetKit Small / Medium / Lock Screen)
/// and executes widget quick actions (`play_pause`, `next`, `previous`, `open`).
class HomeWidgetService {
  HomeWidgetService({
    required this.audioHandler,
    this.onOpenNowPlaying,
  });

  static const MethodChannel _channel = MethodChannel('com.zylo.music/widget');

  final PulseAudioHandler audioHandler;
  final VoidCallback? onOpenNowPlaying;

  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<PlaybackState>? _stateSub;
  StreamSubscription<dynamic>? _snapshotSub;
  Timer? _periodicTimer;
  Timer? _delayedSyncTimer;

  String _lastPushSignature = '';
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (!(Platform.isAndroid || Platform.isIOS)) return;

    _channel.setMethodCallHandler(_handleNativeCall);

    _mediaSub = audioHandler.mediaItem.listen((_) {
      unawaited(pushNow(force: true));
      // Re-push shortly after so late artwork URL / duration updates always land.
      _scheduleDelayedSync();
    });

    _stateSub = audioHandler.playbackState.listen((_) {
      unawaited(pushNow(force: false));
    });

    _snapshotSub = audioHandler.playingStream.listen((_) {
      unawaited(pushNow(force: true));
      _scheduleDelayedSync();
    });

    // Periodically refresh progress bar on active widgets without spamming.
    _periodicTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (audioHandler.playbackState.value.playing) {
        unawaited(pushNow(force: true));
      }
    });

    unawaited(pushNow(force: true));
    unawaited(_consumePendingAction());
  }

  void _scheduleDelayedSync() {
    _delayedSyncTimer?.cancel();
    _delayedSyncTimer = Timer(const Duration(milliseconds: 1400), () {
      unawaited(pushNow(force: true));
    });
  }

  Future<void> _consumePendingAction() async {
    try {
      final action = await _channel.invokeMethod<String>('getPendingAction');
      if (action != null && action.isNotEmpty) {
        await _executeAction(action);
      }
    } catch (_) {}
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'widgetAction') {
      final action = call.arguments is String ? call.arguments as String : '';
      await _executeAction(action);
    }
    return null;
  }

  Future<void> _executeAction(String action) async {
    switch (action) {
      case 'play_pause':
        if (audioHandler.playbackState.value.playing) {
          await audioHandler.pause();
        } else {
          await audioHandler.play();
        }
        break;
      case 'next':
        await audioHandler.skipToNext();
        break;
      case 'previous':
        await audioHandler.skipToPrevious();
        break;
      case 'open':
        onOpenNowPlaying?.call();
        break;
      default:
        break;
    }
  }

  Future<void> pushNow({bool force = false}) async {
    if (!(Platform.isAndroid || Platform.isIOS)) return;

    final item = audioHandler.mediaItem.valueOrNull;
    final track = audioHandler.currentTrack;
    final state = audioHandler.playbackState.value;

    final title = (item?.title.trim().isNotEmpty == true)
        ? item!.title.trim()
        : (track?.title.trim() ?? '');
    final artist = (item?.artist?.trim().isNotEmpty == true)
        ? item!.artist!.trim()
        : (track?.artist.trim() ?? '');
    final album = (item?.album?.trim().isNotEmpty == true)
        ? item!.album!.trim()
        : (track?.album.trim() ?? '');

    final artUri = item?.artUri;
    var artUrl = (artUri != null &&
            (artUri.scheme == 'http' || artUri.scheme == 'https'))
        ? artUri.toString()
        : '';
    if (artUrl.isEmpty && track != null && track.artworkUrl.startsWith('http')) {
      artUrl = track.artworkUrl;
    }
    final artFilePath =
        (artUri != null && artUri.scheme == 'file') ? artUri.toFilePath() : '';

    final isPlaying = state.playing;
    final positionMs = state.position.inMilliseconds;
    final durationMs = (item?.duration?.inMilliseconds ?? 0) > 0
        ? item!.duration!.inMilliseconds
        : (track?.duration.inMilliseconds ?? 0);

    // Deduplicate rapid state ticks (ignore tiny position changes unless forced).
    final sig = '$title|$artist|$artUrl|$artFilePath|$isPlaying|$durationMs';
    if (!force && sig == _lastPushSignature) return;
    _lastPushSignature = sig;

    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'title': title,
        'artist': artist,
        'album': album,
        'artUrl': artUrl,
        'artFilePath': artFilePath,
        'isPlaying': isPlaying,
        'positionMs': positionMs < 0 ? 0 : positionMs,
        'durationMs': durationMs < 0 ? 0 : durationMs,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      debugPrint('[ZyloWidget] update skipped: $e');
    }
  }

  Future<void> dispose() async {
    _periodicTimer?.cancel();
    _delayedSyncTimer?.cancel();
    await _mediaSub?.cancel();
    await _stateSub?.cancel();
    await _snapshotSub?.cancel();
  }
}
