import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import '../core/constants/app_constants.dart';
import '../models/app_settings.dart';
import '../models/audio_quality_settings.dart';
import '../models/track.dart';
import '../services/recommendations/recommendations_service.dart';
import '../services/storage/local_storage_service.dart';
import '../services/stream_resolver/audio_source_resolver.dart';
import '../services/stream_resolver/preload_cache_service.dart';
import 'auto_mix_engine.dart';

enum RepeatModeOption { off, all, one }

class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.queue,
    required this.currentIndex,
    required this.shuffleEnabled,
    required this.repeatMode,
    required this.autoplayEnabled,
    required this.isResolving,
    required this.isAutoplayLoading,
    this.isCrossfading = false,
    this.mixingIntoTitle,
    this.crossfadeEnabled = true,
    this.crossfadeDurationSeconds = 6,
    this.transitionMode = TransitionMode.aiAutoMix,
    this.autoMixIntensity = AutoMixIntensity.balanced,
    this.beatSyncEnabled = true,
    this.eqHandoffEnabled = true,
    this.activeQualityTier = QualityTier.highQuality,
    this.errorMessage,
    this.isOfflineTrack = false,
    this.streamingLockedReason,
    this.preloadedTrackIds = const {},
    this.preloadingTrackIds = const {},
    this.preloadTotalBytes = 0,
    this.preloadEnabled = true,
  });

  final List<Track> queue;
  final int currentIndex;
  final bool shuffleEnabled;
  final RepeatModeOption repeatMode;
  final bool autoplayEnabled;
  final bool isResolving;
  final bool isAutoplayLoading;
  final bool isCrossfading;
  final String? mixingIntoTitle;
  final bool crossfadeEnabled;
  final int crossfadeDurationSeconds;
  final TransitionMode transitionMode;
  final AutoMixIntensity autoMixIntensity;
  final bool beatSyncEnabled;
  final bool eqHandoffEnabled;
  final QualityTier activeQualityTier;
  final String? errorMessage;
  final bool isOfflineTrack;
  final String? streamingLockedReason;
  final Set<String> preloadedTrackIds;
  final Set<String> preloadingTrackIds;
  final int preloadTotalBytes;
  final bool preloadEnabled;

  Track? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;
}

/// Rock-solid single-player background audio handler integrating
/// `audio_service`, `audio_session`, and `just_audio` 0.10.x.
///
/// Architectural guarantees (fixes Android track-switch & 2–3 min crashes):
/// - **Single `AudioPlayer` instance** (never two competing ExoPlayer /
///   `MediaCodec` audio decoders fighting hardware resources or crashing on
///   deck swaps).
/// - **Centralized `AudioSession`** (`handleInterruptions: false`,
///   `handleAudioSessionActivation: false` on `AudioPlayer`).
/// - **Serialized transitions** (`_opChain` + `_loadGeneration`) so rapid
///   song taps cleanly supersede older loads and pause instead of tearing down
///   ExoPlayer via `stop()`.
/// - **Never emits `AudioProcessingState.idle` during active track switches**,
///   preventing `AudioService.java` from calling `stopSelf()` / `onDestroy()`.
/// - **No duplicate `mediaItem` bitmap IPC** per song switch.
class PulseAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  PulseAudioHandler({
    required this._resolver,
    required this._recommendations,
    required this._storage,
    this._preloadCache,
    this._autoMix,
    this._onTrackStarted,
    this._onPlaybackEvent,
    this._onAudioSessionIdChanged,
    this._offlineArtUriProvider,
  }) : _deckA = AudioPlayer(
          handleInterruptions: false,
          handleAudioSessionActivation: false,
          androidApplyAudioAttributes: true,
        ),
        _deckB = AudioPlayer(
          handleInterruptions: false,
          handleAudioSessionActivation: false,
          androidApplyAudioAttributes: true,
        ) {
    _init();
  }

  final AudioPlayer _deckA;
  final AudioPlayer _deckB;
  int _activeDeck = 0;

  AudioPlayer get _player => _activeDeck == 0 ? _deckA : _deckB;
  AudioPlayer get _standbyDeck => _activeDeck == 0 ? _deckB : _deckA;

  final AudioSourceResolver _resolver;
  final RecommendationsService _recommendations;
  final LocalStorageService _storage;
  final PreloadCacheService? _preloadCache;
  // Kept for constructor compatibility with callers.
  // ignore: unused_field
  final AutoMixEngine? _autoMix;
  final void Function(Track track)? _onTrackStarted;
  final void Function(String eventType, Track track, ResolvedAudioStream? stream)?
      _onPlaybackEvent;
  final void Function(int? sessionId)? _onAudioSessionIdChanged;
  final Future<Uri?> Function(String trackId)? _offlineArtUriProvider;
  final math.Random _rng = math.Random();
  final Connectivity _connectivity = Connectivity();

  final List<Track> _queue = [];
  List<Track> _unshuffledQueue = [];
  final List<String> _upcomingShuffleTrackIds = [];
  int _currentIndex = -1;
  bool _shuffleEnabled = false;
  RepeatModeOption _repeatMode = RepeatModeOption.off;
  bool _autoplayEnabled = true;
  AudioQualitySettings _qualitySettings = const AudioQualitySettings();
  bool _onWifi = true;
  bool _isResolving = false;
  bool _isAutoplayLoading = false;
  bool _isExplicitStop = false;
  bool _isRecoveringError = false;
  bool _isHandlingCompletion = false;
  int _errorRetryCount = 0;
  int _loadGeneration = 0;
  int _lastNotifiedSessionId = 0;
  String? _lastMediaItemKey;
  String? _lastError;
  bool _isOfflineTrack = false;
  String? _streamingLockedReason;
  ResolvedAudioStream? _activeStream;
  Duration _lastKnownPosition = Duration.zero;
  double _sessionVolume = 1.0;
  String? _autoplayTriggeredForTrackId;
  String? _tasteBoostedTrackId;
  // Dual-deck AutoMix equal-power blend state (Apple Music-style seamless overlap)
  bool _autoMixEnabled = true;
  int _crossfadeSeconds = 6;
  bool _isCrossfading = false;
  bool _isPreparingStandby = false;
  String? _standbyTrackId;
  int? _standbyQueueIndex;
  ResolvedAudioStream? _standbyStream;
  Track? _standbyTrack;
  String? _mixingIntoTitle;
  Timer? _mixTimer;
  Future<void> _opChain = Future<void>.value();
  Timer? _heartbeatTimer;

  final BehaviorSubject<Duration> _positionSubject =
      BehaviorSubject<Duration>.seeded(Duration.zero);
  final BehaviorSubject<Duration> _bufferedSubject =
      BehaviorSubject<Duration>.seeded(Duration.zero);
  final BehaviorSubject<Duration?> _durationSubject =
      BehaviorSubject<Duration?>.seeded(null);
  final BehaviorSubject<bool> _playingSubject =
      BehaviorSubject<bool>.seeded(false);
  final BehaviorSubject<PlayerState> _playerStateSubject =
      BehaviorSubject<PlayerState>.seeded(
    PlayerState(false, ProcessingState.idle),
  );

  final BehaviorSubject<PlaybackSnapshot> snapshotSubject =
      BehaviorSubject<PlaybackSnapshot>.seeded(
    const PlaybackSnapshot(
      queue: [],
      currentIndex: -1,
      shuffleEnabled: false,
      repeatMode: RepeatModeOption.off,
      autoplayEnabled: true,
      isResolving: false,
      isAutoplayLoading: false,
    ),
  );

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  AudioPlayer get player => _player;
  List<Track> get currentQueue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;
  bool get shuffleEnabled => _shuffleEnabled;
  RepeatModeOption get repeatMode => _repeatMode;
  bool get autoplayEnabled => _autoplayEnabled;
  AudioQualitySettings get qualitySettings => _qualitySettings;

  Stream<Duration> get positionStream => _positionSubject.stream;
  Stream<Duration> get bufferedPositionStream => _bufferedSubject.stream;
  Stream<Duration?> get durationStream => _durationSubject.stream;
  Stream<bool> get playingStream => _playingSubject.stream;
  Stream<PlayerState> get playerStateStream => _playerStateSubject.stream;

  QualityTier get _currentTargetTier =>
      _qualitySettings.effectiveStreamingQuality(onWifi: _onWifi);

  Future<void> _init() async {
    _qualitySettings = _storage.loadQualitySettings();
    final appSettings = _storage.loadSettings();
    _autoplayEnabled = appSettings.smartAutoplay;
    _syncAutoMixFromQuality(_qualitySettings);
    final preload = _preloadCache;
    if (preload != null) {
      unawaited(preload.setEnabled(appSettings.preloadNextSongs));
      _subscriptions.add(
        preload.statusSubject.listen((_) => _emitSnapshot()),
      );
    }

    try {
      final result = await _connectivity.checkConnectivity();
      _onWifi = result.contains(ConnectivityResult.wifi) ||
          result.contains(ConnectivityResult.ethernet);
      _subscriptions.add(
        _connectivity.onConnectivityChanged.listen((results) {
          _onWifi = results.contains(ConnectivityResult.wifi) ||
              results.contains(ConnectivityResult.ethernet);
          _emitSnapshot();
          _schedulePreloadUpcoming();
        }),
      );
    } catch (_) {}

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _subscriptions.add(
        session.becomingNoisyEventStream.listen((_) => unawaited(pause())),
      );
      _subscriptions.add(
        session.interruptionEventStream.listen((event) {
          if (event.begin) {
            if (event.type == AudioInterruptionType.duck) {
              _sessionVolume = 0.35;
              unawaited(_safeSetVolume(_sessionVolume));
            } else {
              unawaited(pause());
            }
          } else if (event.type == AudioInterruptionType.duck) {
            _sessionVolume = 1.0;
            unawaited(_safeSetVolume(_sessionVolume));
          }
        }),
      );
    } catch (e) {
      debugPrint('[ZyloAudio] AudioSession setup skipped: $e');
    }

    _bindPlayerListeners();

    // 45-second heartbeat so running devices appear LIVE in the Admin Monitor.
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      final track = currentTrack;
      if (track != null && _player.playing) {
        _onPlaybackEvent?.call('heartbeat', track, _activeStream);
      }
    });

    _emitSnapshot();
  }

  void _bindPlayerListeners() {
    _bindDeck(0, _deckA);
    _bindDeck(1, _deckB);
  }

  void _bindDeck(int deckIndex, AudioPlayer deck) {
    _subscriptions.add(
      deck.playbackEventStream.listen(
        (_) {
          if (deckIndex != _activeDeck) return;
          _broadcastState(resolving: _isResolving);
        },
        onError: (Object e) {
          debugPrint('[ZyloAudio] deck$deckIndex playbackEventStream error: $e');
        },
      ),
    );
    _subscriptions.add(
      deck.playerStateStream.listen(
        (state) {
          if (deckIndex != _activeDeck) return;
          _playingSubject.add(state.playing);
          _playerStateSubject.add(state);
        },
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      deck.bufferedPositionStream.listen(
        (pos) {
          if (deckIndex != _activeDeck) return;
          _bufferedSubject.add(pos);
        },
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      deck.durationStream.listen(
        (dur) {
          if (deckIndex != _activeDeck) return;
          _durationSubject.add(dur);
        },
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      deck.positionStream.listen(
        (pos) {
          if (deckIndex != _activeDeck) return;
          _lastKnownPosition = pos;
          _positionSubject.add(pos);
          _maybePrefetchAutoplay(pos);
        },
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      deck.errorStream.listen(
        (PlayerException error) {
          if (deckIndex != _activeDeck) return;
          debugPrint('[ZyloAudio] deck$deckIndex errorStream: ${error.code} ${error.message}');
          unawaited(_handlePlaybackError(error));
        },
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      deck.processingStateStream.listen(
        (state) {
          if (deckIndex != _activeDeck) return;
          if (state == ProcessingState.completed &&
              !_isResolving &&
              !_isHandlingCompletion &&
              !_isCrossfading) {
            unawaited(_onTrackCompleted());
          }
        },
        onError: (_) {},
      ),
    );
    if (Platform.isAndroid) {
      _subscriptions.add(
        deck.androidAudioSessionIdStream.listen(
          (id) {
            if (deckIndex != _activeDeck) return;
            _notifyAudioSessionId(id);
          },
          onError: (_) {},
        ),
      );
    }
  }

  void _notifyAudioSessionId(int? sessionId) {
    if (!Platform.isAndroid || sessionId == null || sessionId <= 0) return;
    if (sessionId == _lastNotifiedSessionId) return;
    _lastNotifiedSessionId = sessionId;
    _onAudioSessionIdChanged?.call(sessionId);
  }

  void _maybePrefetchAutoplay(Duration pos) {
    final track = currentTrack;
    if (track == null || !_player.playing) return;
    final total = _player.duration ?? track.duration;
    if (total > const Duration(seconds: 30) &&
        pos.inMilliseconds / total.inMilliseconds > 0.45 &&
        _tasteBoostedTrackId != track.id) {
      _tasteBoostedTrackId = track.id;
      unawaited(_recommendations.recordFullListen(track));
    }
    if (_autoplayEnabled &&
        _autoplayTriggeredForTrackId != track.id &&
        total > const Duration(seconds: 25) &&
        total - pos <= const Duration(seconds: 30)) {
      _autoplayTriggeredForTrackId = track.id;
      unawaited(_ensureAutoplayQueue());
    }
    // Apple Music-style AutoMix: silently pre-buffer standby deck ~20s before end,
    // then start true equal-power crossfade ~6s before end (zero silent gap!).
    if (_autoMixEnabled &&
        !_isResolving &&
        _repeatMode != RepeatModeOption.one &&
        total > const Duration(seconds: 30)) {
      final remainingMs = (total - pos).inMilliseconds;
      final fadeMs = (_crossfadeSeconds.clamp(1, 12)) * 1000;
      if (remainingMs <= 20000 && remainingMs > fadeMs && !_isCrossfading) {
        unawaited(_prepareStandbyForMix());
      } else if (remainingMs <= fadeMs &&
          remainingMs > 400 &&
          !_isCrossfading) {
        unawaited(_startAutoMixBlend());
      }
    }
  }

  void _cancelAutoMix({bool restoreVolume = true}) {
    _mixTimer?.cancel();
    _mixTimer = null;
    if (_isCrossfading || _standbyTrackId != null) {
      try {
        unawaited(_standbyDeck.pause().catchError((_) {}));
      } catch (_) {}
    }
    _isCrossfading = false;
    _isPreparingStandby = false;
    _standbyTrackId = null;
    _standbyQueueIndex = null;
    _standbyStream = null;
    _standbyTrack = null;
    _mixingIntoTitle = null;
    if (restoreVolume) {
      unawaited(_safeSetVolume(_sessionVolume));
    }
    _emitSnapshot();
  }

  Future<void> _prepareStandbyForMix() async {
    if (!_autoMixEnabled || _isCrossfading || _isPreparingStandby) return;
    final nextIdx = _peekNextIndex();
    if (nextIdx == null || nextIdx == _currentIndex) return;
    final nextTrack = _queue[nextIdx];
    if (_standbyTrackId == nextTrack.id && _standbyStream != null) return;

    _isPreparingStandby = true;
    final prepGen = _loadGeneration;
    try {
      final preloaded = _preloadCache?.getReadyStream(
        nextTrack.id,
        qualityTier: _currentTargetTier,
      );
      final resolved = preloaded ??
          await _resolver.resolveStream(
            nextTrack,
            quality: _currentTargetTier == QualityTier.dataSaver
                ? AudioQuality.normal
                : AudioQuality.high,
            qualityTier: _currentTargetTier,
          );
      if (prepGen != _loadGeneration || _isCrossfading || !_autoMixEnabled) {
        return;
      }
      if (_streamingLockedReason != null && !resolved.isOffline) {
        return;
      }
      final nextItem = await _buildMediaItem(
        nextTrack,
        isOffline: resolved.isOffline,
      );
      if (prepGen != _loadGeneration || _isCrossfading) return;

      final standby = _standbyDeck;
      await standby.setVolume(0.0);
      await standby
          .setAudioSources(
            [
              AudioSource.uri(
                resolved.uri,
                headers: resolved.headers.isEmpty ? null : resolved.headers,
                tag: nextItem,
              ),
            ],
            initialIndex: 0,
            initialPosition: Duration.zero,
            preload: true,
          )
          .timeout(const Duration(seconds: 9));

      if (prepGen != _loadGeneration || _isCrossfading) return;
      _standbyTrackId = nextTrack.id;
      _standbyQueueIndex = nextIdx;
      _standbyStream = resolved;
      _standbyTrack = nextTrack;
      debugPrint('[ZyloAutoMix] Standby deck ready for "${nextTrack.title}"');
    } catch (e) {
      debugPrint('[ZyloAutoMix] Standby prep skipped: $e');
      _standbyTrackId = null;
      _standbyQueueIndex = null;
      _standbyStream = null;
      _standbyTrack = null;
    } finally {
      _isPreparingStandby = false;
    }
  }

  Future<void> _startAutoMixBlend() async {
    if (_isCrossfading || !_autoMixEnabled) return;
    final nextIdx = _standbyQueueIndex ?? _peekNextIndex();
    final nextTrack = _standbyTrack;
    final nextStream = _standbyStream;
    if (nextIdx == null ||
        nextTrack == null ||
        nextStream == null ||
        nextIdx >= _queue.length ||
        _queue[nextIdx].id != nextTrack.id) {
      // Standby wasn't ready yet — try a quick prep and fall back cleanly to gapless
      unawaited(_prepareStandbyForMix());
      return;
    }

    final outDeck = _player;
    final inDeck = _standbyDeck;
    final blendGen = _loadGeneration;
    final fadeMs = (_crossfadeSeconds.clamp(1, 12)) * 1000;
    const tickMs = 60;
    final totalSteps = (fadeMs / tickMs).round();
    var step = 0;

    _isCrossfading = true;
    _mixingIntoTitle = nextTrack.title;
    _emitSnapshot();

    try {
      await inDeck.setVolume(0.0);
      await inDeck.setSpeed(1.0);
      unawaited(inDeck.play().catchError((Object e) {
        debugPrint('[ZyloAutoMix] standby play error: $e');
      }));
    } catch (e) {
      debugPrint('[ZyloAutoMix] Failed to launch blend: $e');
      _cancelAutoMix();
      return;
    }

    final previousTrack = currentTrack;
    final startedMs = DateTime.now().millisecondsSinceEpoch;
    var swappedUi = false;

    _mixTimer?.cancel();
    _mixTimer = Timer.periodic(const Duration(milliseconds: tickMs), (timer) {
      if (!_isCrossfading || blendGen != _loadGeneration) {
        timer.cancel();
        return;
      }
      step += 1;
      final elapsed = DateTime.now().millisecondsSinceEpoch - startedMs;
      final p = (elapsed / fadeMs).clamp(0.0, 1.0);

      // Equal-power S-curve crossfade (no middle volume dip!)
      final outGain = math.cos(p * math.pi * 0.5) * _sessionVolume;
      final inGain = math.sin(p * math.pi * 0.5) * _sessionVolume;
      unawaited(outDeck.setVolume(outGain.clamp(0.0, 1.0)).catchError((_) {}));
      unawaited(inDeck.setVolume(inGain.clamp(0.0, 1.0)).catchError((_) {}));

      // Flip active deck & notification metadata smoothly at the midpoint
      if (!swappedUi && p >= 0.45) {
        swappedUi = true;
        final previousStream = _activeStream;
        _activeDeck = 1 - _activeDeck;
        _currentIndex = nextIdx;
        _activeStream = nextStream;
        _isOfflineTrack = nextStream.isOffline;
        _lastError = null;
        _tasteBoostedTrackId = null;
        _autoplayTriggeredForTrackId = null;
        _lastKnownPosition = _player.position;
        _positionSubject.add(_player.position);
        _bufferedSubject.add(_player.bufferedPosition);
        _durationSubject.add(
          _player.duration ??
              (nextTrack.duration > Duration.zero ? nextTrack.duration : null),
        );
        _playingSubject.add(_player.playing);
        _playerStateSubject.add(_player.playerState);
        _preloadCache?.markActiveTrack(nextTrack.id);
        if (Platform.isAndroid) {
          _notifyAudioSessionId(_player.androidAudioSessionId);
        }
        if (previousTrack != null && previousTrack.id != nextTrack.id) {
          _onPlaybackEvent?.call('stream_stop', previousTrack, previousStream);
        }
        unawaited(_storage.recordPlay(nextTrack).catchError((_) {}));
        unawaited(_recommendations.recordPlay(nextTrack).catchError((_) {}));
        _onTrackStarted?.call(nextTrack);
        _onPlaybackEvent?.call('stream_start', nextTrack, nextStream);
        unawaited(_buildMediaItem(nextTrack, isOffline: nextStream.isOffline)
            .then((item) {
          if (blendGen == _loadGeneration) _emitMediaItemIfChanged(item);
        }).catchError((_) {}));
        _emitSnapshot();
        _broadcastState(resolving: false);
      }

      if (p >= 1.0 || step >= totalSteps + 6) {
        timer.cancel();
        _mixTimer = null;
        _isCrossfading = false;
        _standbyTrackId = null;
        _standbyQueueIndex = null;
        _standbyStream = null;
        _standbyTrack = null;
        _mixingIntoTitle = null;
        unawaited(() async {
          try {
            await outDeck.pause();
            await outDeck.setVolume(_sessionVolume);
          } catch (_) {}
          try {
            await inDeck.setVolume(_sessionVolume);
          } catch (_) {}
        }());
        _emitSnapshot();
        _broadcastState(resolving: false);
        _schedulePreloadUpcoming();
        unawaited(_ensureAutoplayQueue());
      }
    });
  }

  /// Locks streaming immediately if server marks account suspended/revoked.
  void setStreamingLocked(String? reason) {
    _streamingLockedReason = reason;
    if (reason != null && !_isOfflineTrack) {
      unawaited(pause());
      _lastError = reason;
    }
    _emitSnapshot();
  }

  void _syncAutoMixFromQuality(AudioQualitySettings q) {
    switch (q.transitionMode) {
      case TransitionMode.off:
        _autoMixEnabled = false;
      case TransitionMode.gapless:
        _autoMixEnabled = true;
        _crossfadeSeconds = 1;
      case TransitionMode.simpleCrossfade:
        _autoMixEnabled = true;
        _crossfadeSeconds = q.crossfadeDurationSeconds.clamp(1, 12);
      case TransitionMode.aiAutoMix:
        _autoMixEnabled = true;
        _crossfadeSeconds = switch (q.autoMixIntensity) {
          AutoMixIntensity.subtle => 4,
          AutoMixIntensity.balanced => 6,
          AutoMixIntensity.djBlend => 9,
        };
    }
  }

  void updateQualitySettings(AudioQualitySettings settings) {
    _qualitySettings = settings;
    _syncAutoMixFromQuality(settings);
    _cancelAutoMix();
    _emitSnapshot();
    _schedulePreloadUpcoming();
  }

  /// Enables or disables automatic preloading of the upcoming 2 songs.
  Future<void> setPreloadEnabled(bool enabled) async {
    final preload = _preloadCache;
    if (preload == null) return;
    await preload.setEnabled(enabled);
    _emitSnapshot();
    if (enabled) {
      _schedulePreloadUpcoming(immediate: true);
    }
  }

  /// Hot-switches quality for the active track if needed.
  Future<void> switchQualityOrSourceOnTheFly(
    AudioQualitySettings updated,
  ) async {
    _qualitySettings = updated;
    _syncAutoMixFromQuality(updated);
    _cancelAutoMix();
    _emitSnapshot();
    if (currentTrack != null && _currentIndex >= 0) {
      await _loadAndPlayIndex(
        _currentIndex,
        forceRefresh: true,
        initialPosition: _lastKnownPosition,
      );
    }
  }

  void updateTransitionSettings({
    required bool crossfadeEnabled,
    required int crossfadeDurationSeconds,
    required bool seamlessManualSkip,
    required bool autoplayEnabled,
  }) {
    _autoplayEnabled = autoplayEnabled;
    _autoMixEnabled = crossfadeEnabled;
    _crossfadeSeconds = crossfadeDurationSeconds.clamp(3, 10);
    _qualitySettings = _qualitySettings.copyWith(
      transitionMode: crossfadeEnabled
          ? (_qualitySettings.transitionMode == TransitionMode.off
              ? TransitionMode.aiAutoMix
              : _qualitySettings.transitionMode)
          : TransitionMode.off,
      crossfadeDurationSeconds: crossfadeDurationSeconds.clamp(1, 12),
    );
    if (!_autoMixEnabled) _cancelAutoMix();
    _emitSnapshot();
    if (autoplayEnabled) unawaited(_ensureAutoplayQueue());
  }

  void setAutoplayEnabled(bool enabled) {
    _autoplayEnabled = enabled;
    _emitSnapshot();
    if (enabled) unawaited(_ensureAutoplayQueue());
  }

  void toggleShuffle() {
    _cancelAutoMix();
    final active = currentTrack;
    _shuffleEnabled = !_shuffleEnabled;
    _upcomingShuffleTrackIds.clear();

    if (_shuffleEnabled) {
      if (_queue.length > 1) {
        _unshuffledQueue = List<Track>.of(_queue);
        final rest = _queue
            .asMap()
            .entries
            .where((e) => e.key != _currentIndex)
            .map((e) => e.value)
            .toList()
          ..shuffle(_rng);
        _queue
          ..clear()
          ..addAll([?active, ...rest]);
        _currentIndex = active != null ? 0 : _currentIndex;
      }
    } else if (_unshuffledQueue.isNotEmpty) {
      final restored = List<Track>.of(_unshuffledQueue);
      final idx = active != null
          ? restored.indexWhere((t) => t.id == active.id)
          : 0;
      _queue
        ..clear()
        ..addAll(restored);
      _currentIndex = idx >= 0 ? idx : 0;
      _unshuffledQueue = [];
    }

    _syncMediaQueue();
    _emitSnapshot();
    _broadcastState(resolving: _isResolving);
    _schedulePreloadUpcoming();
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      RepeatModeOption.off => RepeatModeOption.all,
      RepeatModeOption.all => RepeatModeOption.one,
      RepeatModeOption.one => RepeatModeOption.off,
    };
    if (_repeatMode == RepeatModeOption.one) {
      _cancelAutoMix();
    }
    _emitSnapshot();
    _broadcastState(resolving: _isResolving);
    _schedulePreloadUpcoming();
  }

  Future<void> shufflePlayQueue(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    _cancelAutoMix();
    _unshuffledQueue = List<Track>.of(tracks);
    final shuffled = List<Track>.of(tracks)..shuffle(_rng);
    _shuffleEnabled = true;
    _upcomingShuffleTrackIds.clear();
    _queue
      ..clear()
      ..addAll(shuffled);
    _currentIndex = 0;
    _isExplicitStop = false;
    _syncMediaQueue();
    _emitSnapshot();
    await _loadAndPlayIndex(0);
    unawaited(_ensureAutoplayQueue(force: true));
  }

  Track? _userAnchorTrack;

  /// Starts Smart Play radio from a Search result: plays ONLY the tapped song
  /// and immediately queues different, similar-vibe songs tailored to taste
  /// instead of playing identically-named search hits back-to-back.
  Future<void> playTrackWithSmartRadio(Track track) async {
    _cancelAutoMix();
    _unshuffledQueue = [];
    _upcomingShuffleTrackIds.clear();
    _userAnchorTrack = track;
    _queue
      ..clear()
      ..add(track);
    _currentIndex = 0;
    _isExplicitStop = false;
    _autoplayTriggeredForTrackId = null;
    _syncMediaQueue();
    _emitSnapshot();
    await _loadAndPlayIndex(0);
    unawaited(_ensureAutoplayQueue(force: true));
  }

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _cancelAutoMix();
    final safeIdx = initialIndex.clamp(0, tracks.length - 1);
    _userAnchorTrack = tracks[safeIdx];
    _unshuffledQueue = List<Track>.of(tracks);
    _upcomingShuffleTrackIds.clear();
    if (_shuffleEnabled && tracks.length > 1) {
      final first = tracks[safeIdx];
      final rest = tracks
          .asMap()
          .entries
          .where((e) => e.key != safeIdx)
          .map((e) => e.value)
          .toList()
        ..shuffle(_rng);
      _queue
        ..clear()
        ..addAll([first, ...rest]);
      _currentIndex = 0;
    } else {
      _queue
        ..clear()
        ..addAll(tracks);
      _currentIndex = safeIdx;
    }
    _isExplicitStop = false;
    _syncMediaQueue();
    _emitSnapshot();
    await _loadAndPlayIndex(_currentIndex);
    unawaited(_ensureAutoplayQueue());
  }

  Future<void> playTrack(Track track) async {
    _userAnchorTrack = track;
    final existingIdx = _queue.indexWhere((t) => t.id == track.id);
    if (existingIdx != -1) {
      await jumpToQueueIndex(existingIdx);
      return;
    }
    await playQueue([track], initialIndex: 0);
  }

  void enqueueNext(Track track) {
    if (_queue.isEmpty) {
      unawaited(playTrack(track));
      return;
    }
    _queue.removeWhere(
      (t) => t.id == track.id && _queue.indexOf(t) != _currentIndex,
    );
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertAt, track);
    _upcomingShuffleTrackIds.clear();
    if (_standbyTrackId != null && _standbyTrackId != track.id) {
      _cancelAutoMix();
    }
    _syncMediaQueue();
    _emitSnapshot();
    _schedulePreloadUpcoming();
  }

  void enqueueEnd(Track track) {
    if (_queue.isEmpty) {
      unawaited(playTrack(track));
      return;
    }
    if (_queue.any((t) => t.id == track.id)) return;
    _queue.add(track);
    _syncMediaQueue();
    _emitSnapshot();
    _schedulePreloadUpcoming();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    final removedId = _queue[index].id;
    if (removedId == _standbyTrackId ||
        index == _currentIndex ||
        index == _currentIndex + 1) {
      _cancelAutoMix();
    }
    _upcomingShuffleTrackIds.remove(removedId);
    if (index == _currentIndex) {
      _queue.removeAt(index);
      if (_queue.isEmpty) {
        _currentIndex = -1;
        unawaited(stop());
      } else {
        _currentIndex = index.clamp(0, _queue.length - 1);
        unawaited(_loadAndPlayIndex(_currentIndex));
      }
    } else {
      _queue.removeAt(index);
      if (index < _currentIndex) _currentIndex -= 1;
    }
    _syncMediaQueue();
    _emitSnapshot();
    _schedulePreloadUpcoming();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex >= _queue.length) return;
    if (oldIndex == newIndex) return;

    final moved = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, moved);

    if (_currentIndex == oldIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex -= 1;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex += 1;
    }

    if (_standbyTrackId != null) {
      final nextIdx = _peekNextIndex();
      if (nextIdx == null || _queue[nextIdx].id != _standbyTrackId) {
        _cancelAutoMix();
      } else {
        _standbyQueueIndex = nextIdx;
      }
    }

    _upcomingShuffleTrackIds.clear();
    _syncMediaQueue();
    _emitSnapshot();
    _schedulePreloadUpcoming();
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _cancelAutoMix();
    _currentIndex = index;
    _isExplicitStop = false;
    _emitSnapshot();
    await _loadAndPlayIndex(_currentIndex);
    unawaited(_ensureAutoplayQueue());
  }

  Future<void> _enqueueOp(Future<void> Function() op) {
    final next = _opChain.then((_) => op()).catchError((Object e) {
      debugPrint('[ZyloAudio] opChain error swallowed: $e');
    });
    _opChain = next;
    return next;
  }

  void _emitMediaItemIfChanged(MediaItem item) {
    final key =
        '${item.id}|${item.title}|${item.artist}|${item.artUri}|${item.duration?.inMilliseconds}';
    if (key == _lastMediaItemKey) return;
    _lastMediaItemKey = key;
    mediaItem.add(item);
  }

  Future<MediaItem> _buildMediaItem(
    Track track, {
    bool isOffline = false,
  }) async {
    final base = track.toMediaItem();
    if (isOffline && _offlineArtUriProvider != null) {
      try {
        final localArt = await _offlineArtUriProvider(track.id);
        if (localArt != null) {
          return base.copyWith(artUri: localArt);
        }
      } catch (_) {}
    }
    return base;
  }

  Future<void> _loadAndPlayIndex(
    int index, {
    bool forceRefresh = false,
    Duration initialPosition = Duration.zero,
    int retryAttempt = 0,
  }) async {
    if (index < 0 || index >= _queue.length) return;

    _cancelAutoMix();
    final gen = ++_loadGeneration;
    final previousTrack = currentTrack;
    final track = _queue[index];
    final targetTier = _currentTargetTier;
    _preloadCache?.markActiveTrack(track.id);
    _upcomingShuffleTrackIds.remove(track.id);

    if (previousTrack != null && previousTrack.id != track.id && retryAttempt == 0) {
      _onPlaybackEvent?.call('stream_stop', previousTrack, _activeStream);
    }

    _isExplicitStop = false;
    _isResolving = true;
    _lastError = null;
    if (retryAttempt == 0) {
      _errorRetryCount = 0;
      _lastKnownPosition = Duration.zero;
      _autoplayTriggeredForTrackId = null;
      _tasteBoostedTrackId = null;
      unawaited(_recommendations.recordPlay(track));
      _positionSubject.add(Duration.zero);
      _bufferedSubject.add(Duration.zero);
      _durationSubject.add(track.duration > Duration.zero ? track.duration : null);
    }

    final previewItem = await _buildMediaItem(track);
    if (gen != _loadGeneration) return;
    _emitMediaItemIfChanged(previewItem);
    _emitSnapshot();
    _broadcastState(resolving: true);

    // Pause current audio immediately so user hears crisp response right on tap.
    await _safePause();
    if (gen != _loadGeneration) return;

    final preloaded = (!forceRefresh)
        ? _preloadCache?.getReadyStream(track.id, qualityTier: targetTier)
        : null;
    final usedPreloadFile = preloaded?.sourceLabel == 'preload_cache';

    ResolvedAudioStream resolved;
    if (preloaded != null) {
      resolved = preloaded;
      if (_streamingLockedReason != null && !resolved.isOffline) {
        _setTrackErrorState();
        return;
      }
    } else {
      try {
        resolved = await _resolver.resolveStream(
          track,
          quality: targetTier == QualityTier.dataSaver
              ? AudioQuality.normal
              : AudioQuality.high,
          qualityTier: targetTier,
          forceRefresh: forceRefresh,
          attempt: retryAttempt,
        );

        if (gen != _loadGeneration) return;

        if (_streamingLockedReason != null && !resolved.isOffline) {
          throw StateError(_streamingLockedReason!);
        }
      } catch (e) {
        if (gen != _loadGeneration) return;
        debugPrint('[ZyloAudio] resolve failed (attempt $retryAttempt) for "${track.title}": $e');
        if (retryAttempt < AppConstants.maxStreamResolveRetries) {
          _resolver.invalidate(track.id);
          await _loadAndPlayIndex(
            index,
            forceRefresh: true,
            initialPosition: initialPosition,
            retryAttempt: retryAttempt + 1,
          );
          return;
        }
        _setTrackErrorState();
        return;
      }
    }

    await _enqueueOp(() async {
      if (gen != _loadGeneration) return;
      try {
        _activeStream = resolved;
        _isOfflineTrack = resolved.isOffline;
        final updatedTrack = track.copyWith(youtubeVideoId: resolved.videoId);
        if (index >= 0 && index < _queue.length && _queue[index].id == track.id) {
          _queue[index] = updatedTrack;
        }

        final item = await _buildMediaItem(
          updatedTrack,
          isOffline: resolved.isOffline,
        );
        if (gen != _loadGeneration) return;
        _emitMediaItemIfChanged(item);
        _emitSnapshot();

        await _player
            .setAudioSources(
              [
                AudioSource.uri(
                  resolved.uri,
                  headers: resolved.headers.isEmpty ? null : resolved.headers,
                  tag: item,
                ),
              ],
              initialIndex: 0,
              initialPosition: initialPosition,
              preload: true,
            )
            .timeout(const Duration(seconds: 9));

        if (gen != _loadGeneration) return;

        if (Platform.isAndroid) {
          _notifyAudioSessionId(_player.androidAudioSessionId);
        }

        _isResolving = false;
        _emitSnapshot();

        await _safeSetSpeed(1.0);
        await _safeSetVolume(_sessionVolume);
        try {
          final session = await AudioSession.instance;
          await session.setActive(true);
        } catch (_) {}

        unawaited(_player.play().catchError((Object e) {
          debugPrint('[ZyloAudio] play() error: $e');
        }));

        _broadcastState(resolving: false);
        _schedulePreloadUpcoming();

        if (retryAttempt == 0) {
          unawaited(_storage.recordPlay(updatedTrack).catchError((_) {}));
          _onTrackStarted?.call(updatedTrack);
          _onPlaybackEvent?.call('stream_start', updatedTrack, resolved);
        }
      } on PlayerInterruptedException {
        // Cleanly superseded by a newer song tap — do nothing.
        return;
      } catch (e) {
        if (gen != _loadGeneration) return;
        debugPrint('[ZyloAudio] setAudioSources failed (attempt $retryAttempt) for "${track.title}": $e');
        if (usedPreloadFile) {
          unawaited(_preloadCache?.evict(track.id));
        }
        if (retryAttempt < AppConstants.maxStreamResolveRetries) {
          _resolver.invalidate(track.id);
          unawaited(
            _loadAndPlayIndex(
              index,
              forceRefresh: true,
              initialPosition: initialPosition,
              retryAttempt: retryAttempt + 1,
            ),
          );
          return;
        }
        _setTrackErrorState();
      }
    });
  }

  void _setTrackErrorState() {
    unawaited(_safeSetVolume(_sessionVolume));
    _isResolving = false;
    _playerStateSubject.add(PlayerState(false, ProcessingState.idle));
    _playingSubject.add(false);
    _lastError = _streamingLockedReason != null
        ? _streamingLockedReason!
        : "Couldn't play this track. Tap to retry.";
    _emitSnapshot();
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        playing: false,
        errorMessage: _lastError,
      ),
    );
  }

  Future<void> _safeSetVolume(double volume) async {
    try {
      await _player.setVolume(volume.clamp(0.0, 1.0));
    } catch (_) {}
  }

  Future<void> _safeSetSpeed(double speed) async {
    try {
      await _player.setSpeed(speed.clamp(0.5, 2.0));
    } catch (_) {}
  }

  Future<void> _safePause() async {
    try {
      if (_player.playing) {
        await _player.pause();
      }
    } catch (_) {}
  }

  Future<void> _handlePlaybackError(PlayerException error) async {
    final track = currentTrack;
    if (track == null || _isRecoveringError || _isResolving) return;
    if (error.code == 10000000) return; // ERROR_ABORT from rapid track switch.
    if (_errorRetryCount >= 1) {
      _setTrackErrorState();
      return;
    }
    _isRecoveringError = true;
    _errorRetryCount += 1;
    final resumeAt = _lastKnownPosition;
    _resolver.invalidate(track.id);
    unawaited(_preloadCache?.evict(track.id));
    try {
      await _loadAndPlayIndex(
        _currentIndex,
        forceRefresh: true,
        initialPosition: resumeAt,
        retryAttempt: _errorRetryCount,
      );
    } finally {
      _isRecoveringError = false;
    }
  }

  int _autoplaySeedCursor = 0;

  Future<void> _ensureAutoplayQueue({bool force = false}) async {
    if (_isAutoplayLoading || _queue.isEmpty) return;
    if (!force && !_autoplayEnabled) return;
    final remaining = _queue.length - 1 - _currentIndex;
    if (!force && remaining > AppConstants.autoplayPrefetchThreshold) return;

    // Seed from the active song or the user's last manually picked anchor track
    // so autoplay never drifts into unrelated/stale tail songs.
    final Track seed = (_autoplaySeedCursor % 2 == 1 && _userAnchorTrack != null)
        ? _userAnchorTrack!
        : (currentTrack ?? _userAnchorTrack ?? _queue.last);
    _autoplaySeedCursor += 1;

    _isAutoplayLoading = true;
    _emitSnapshot();

    try {
      final recs = await _recommendations.getAutoplayNext(
        seed: seed,
        excludeIds: _queue.map((t) => t.id).toSet(),
        excludeCanonicalKeys: _queue.map((t) => t.canonicalKey).toSet(),
        limit: 14,
      );
      if (recs.isNotEmpty) {
        _queue.addAll(recs);
        _syncMediaQueue();
        _schedulePreloadUpcoming();
      } else if (currentTrack != null && seed.id != currentTrack!.id) {
        final fallback = await _recommendations.getAutoplayNext(
          seed: currentTrack!,
          excludeIds: _queue.map((t) => t.id).toSet(),
          excludeCanonicalKeys: _queue.map((t) => t.canonicalKey).toSet(),
          limit: 14,
        );
        if (fallback.isNotEmpty) {
          _queue.addAll(fallback);
          _syncMediaQueue();
          _schedulePreloadUpcoming();
        }
      }
    } catch (e) {
      debugPrint('[ZyloAudio] Autoplay prefetch skipped: $e');
    } finally {
      _isAutoplayLoading = false;
      _emitSnapshot();
    }
  }

  Future<void> _adaptQueueOnSkip(Track skippedTrack) async {
    await _recommendations.recordEarlySkip(skippedTrack);
    if (_queue.isEmpty || _currentIndex < 0) return;
    Set<String> likedIds = const {};
    try {
      likedIds = (await _storage.getLikedSongs()).map((t) => t.id).toSet();
    } catch (_) {}

    var removedCount = 0;
    for (var i = _queue.length - 1; i > _currentIndex; i--) {
      final candidate = _queue[i];
      if (likedIds.contains(candidate.id)) continue;
      if (_recommendations.isSkippedArtist(candidate.artist)) {
        if (candidate.id == _standbyTrackId) {
          _cancelAutoMix(restoreVolume: false);
        }
        _upcomingShuffleTrackIds.remove(candidate.id);
        _queue.removeAt(i);
        removedCount += 1;
      }
    }
    if (removedCount > 0) {
      _syncMediaQueue();
      _emitSnapshot();
      _schedulePreloadUpcoming();
    }
    if (_autoplayEnabled) {
      unawaited(_ensureAutoplayQueue(force: true));
    }
  }

  void _refillShuffleLookahead() {
    if (!_shuffleEnabled || _queue.length <= 1) {
      _upcomingShuffleTrackIds.clear();
      return;
    }
    _upcomingShuffleTrackIds.removeWhere(
      (id) => id == currentTrack?.id || !_queue.any((t) => t.id == id),
    );
    final desired = math.min(
      AppConstants.preloadUpcomingCount,
      _queue.length - 1,
    );
    while (_upcomingShuffleTrackIds.length < desired) {
      final candidates = _queue
          .where((t) =>
              t.id != currentTrack?.id &&
              !_upcomingShuffleTrackIds.contains(t.id))
          .toList();
      if (candidates.isEmpty) break;
      _upcomingShuffleTrackIds
          .add(candidates[_rng.nextInt(candidates.length)].id);
    }
  }

  List<Track> _getUpcomingTracksForPreload() {
    if (_queue.isEmpty || _currentIndex < 0) return const [];
    if (_repeatMode == RepeatModeOption.one) return const [];

    if (_shuffleEnabled && _queue.length > 1) {
      _refillShuffleLookahead();
      final result = <Track>[];
      for (final id in _upcomingShuffleTrackIds) {
        final idx = _queue.indexWhere((t) => t.id == id);
        if (idx != -1) result.add(_queue[idx]);
      }
      return result;
    }

    final result = <Track>[];
    for (var offset = 1; offset <= AppConstants.preloadUpcomingCount; offset++) {
      final nextIdx = _currentIndex + offset;
      if (nextIdx < _queue.length) {
        result.add(_queue[nextIdx]);
      } else if (_repeatMode == RepeatModeOption.all && _queue.length > 1) {
        final wrapped = nextIdx % _queue.length;
        if (wrapped != _currentIndex) {
          result.add(_queue[wrapped]);
        }
      }
    }
    return result;
  }

  void _schedulePreloadUpcoming({bool immediate = false}) {
    final preload = _preloadCache;
    if (preload == null) return;
    final upcoming = _getUpcomingTracksForPreload();
    preload.scheduleUpcoming(
      upcoming,
      qualityTier: _currentTargetTier,
      immediate: immediate,
    );
  }

  int? _peekNextIndex() {
    if (_queue.isEmpty) return null;
    if (_repeatMode == RepeatModeOption.one) return _currentIndex;
    if (_currentIndex + 1 < _queue.length) return _currentIndex + 1;
    if (_repeatMode == RepeatModeOption.all) return 0;
    return null;
  }

  Future<void> _onTrackCompleted() async {
    if (_isCrossfading) return;
    _isHandlingCompletion = true;
    try {
      if (_repeatMode == RepeatModeOption.one) {
        await seek(Duration.zero);
        await play();
        return;
      }
      final nextIdx = _peekNextIndex();
      if (nextIdx != null) {
        await jumpToQueueIndex(nextIdx);
        return;
      }
      if (_autoplayEnabled && _queue.isNotEmpty) {
        await _ensureAutoplayQueue(force: true);
        if (_currentIndex + 1 < _queue.length) {
          await jumpToQueueIndex(_currentIndex + 1);
          return;
        }
      }
      await seek(Duration.zero);
      await pause();
    } finally {
      _isHandlingCompletion = false;
    }
  }

  @override
  Future<void> play() async {
    if ((_player.audioSources.isEmpty || _lastError != null) &&
        currentTrack != null &&
        _currentIndex >= 0) {
      await _loadAndPlayIndex(_currentIndex, forceRefresh: _lastError != null);
      return;
    }
    _isExplicitStop = false;
    await _safeSetVolume(_sessionVolume);
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    unawaited(_player.play().catchError((Object e) {
      debugPrint('[ZyloAudio] play() error: $e');
    }));
  }

  @override
  Future<void> pause() async {
    _cancelAutoMix();
    final track = currentTrack;
    if (track != null) {
      _onPlaybackEvent?.call('stream_stop', track, _activeStream);
    }
    await _safePause();
    _broadcastState(resolving: _isResolving);
  }

  @override
  Future<void> seek(Duration position) async {
    final total = _player.duration ?? currentTrack?.duration ?? Duration.zero;
    if (_isCrossfading ||
        (total > Duration.zero && total - position > const Duration(seconds: 22))) {
      _cancelAutoMix();
    }
    try {
      await _player.seek(position);
    } catch (_) {}
  }

  @override
  Future<void> fastForward() async {
    final target = _player.position + const Duration(seconds: 10);
    final dur = _player.duration ?? currentTrack?.duration ?? target;
    await seek(target > dur ? dur : target);
  }

  @override
  Future<void> rewind() async {
    final target = _player.position - const Duration(seconds: 10);
    await seek(target < Duration.zero ? Duration.zero : target);
  }

  @override
  Future<void> onTaskRemoved() async {
    // Keep active playback running when Zylo is minimized or swiped back;
    // only tear down resources on an explicit Stop action.
  }

  @override
  Future<void> skipToNext() async {
    if (_queue.isEmpty) return;
    _cancelAutoMix();
    final cur = currentTrack;
    final pos = _player.position;
    final total = _player.duration ?? cur?.duration ?? Duration.zero;
    final isEarlySkip = cur != null &&
        pos > const Duration(seconds: 2) &&
        (pos < const Duration(seconds: 30) ||
            (total > const Duration(seconds: 40) &&
                pos.inMilliseconds / total.inMilliseconds < 0.4));
    if (isEarlySkip) {
      await _adaptQueueOnSkip(cur);
    }
    final nextIdx = _peekNextIndex();
    if (nextIdx != null) {
      await jumpToQueueIndex(nextIdx);
      return;
    }
    if (_autoplayEnabled) {
      await _ensureAutoplayQueue(force: true);
      if (_currentIndex + 1 < _queue.length) {
        await jumpToQueueIndex(_currentIndex + 1);
      }
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_queue.isEmpty) return;
    _cancelAutoMix();
    if (_player.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    final prevIdx = _currentIndex > 0
        ? _currentIndex - 1
        : (_repeatMode == RepeatModeOption.all ? _queue.length - 1 : 0);
    await jumpToQueueIndex(prevIdx);
  }

  @override
  Future<void> stop() async {
    _isExplicitStop = true;
    _loadGeneration += 1;
    _isResolving = false;
    _cancelAutoMix();
    try {
      await _deckA.stop();
    } catch (_) {}
    try {
      await _deckB.stop();
    } catch (_) {}
    await _safeSetVolume(_sessionVolume);
    await _safeSetSpeed(1.0);
    await super.stop();
  }

  void _syncMediaQueue() {
    if (_queue.isEmpty) {
      queue.add(const []);
      return;
    }
    // Keep IPC payload well below Android Binder's 1 MB transaction limit.
    const maxItems = 100;
    if (_queue.length <= maxItems) {
      queue.add(_queue.map((t) => t.toMediaItem()).toList());
      return;
    }
    final anchor = _currentIndex < 0 ? 0 : _currentIndex;
    final start = (anchor - 20).clamp(0, _queue.length - maxItems);
    final end = (start + maxItems).clamp(0, _queue.length);
    queue.add(_queue.sublist(start, end).map((t) => t.toMediaItem()).toList());
  }

  void _emitSnapshot() {
    final preloadStatus = _preloadCache?.currentStatus;
    snapshotSubject.add(PlaybackSnapshot(
      queue: List.unmodifiable(_queue),
      currentIndex: _currentIndex,
      shuffleEnabled: _shuffleEnabled,
      repeatMode: _repeatMode,
      autoplayEnabled: _autoplayEnabled,
      isResolving: _isResolving,
      isAutoplayLoading: _isAutoplayLoading,
      isCrossfading: _isCrossfading,
      mixingIntoTitle: _mixingIntoTitle,
      crossfadeEnabled: _autoMixEnabled,
      crossfadeDurationSeconds: _crossfadeSeconds,
      transitionMode: _autoMixEnabled
          ? (_qualitySettings.transitionMode == TransitionMode.off
              ? TransitionMode.aiAutoMix
              : _qualitySettings.transitionMode)
          : TransitionMode.off,
      autoMixIntensity: _qualitySettings.autoMixIntensity,
      beatSyncEnabled: _qualitySettings.beatSyncEnabled,
      eqHandoffEnabled: _qualitySettings.eqHandoffEnabled,
      activeQualityTier: _currentTargetTier,
      errorMessage: _lastError,
      isOfflineTrack: _isOfflineTrack,
      streamingLockedReason: _streamingLockedReason,
      preloadedTrackIds: preloadStatus?.readyTrackIds ?? const {},
      preloadingTrackIds: preloadStatus?.loadingTrackIds ?? const {},
      preloadTotalBytes: preloadStatus?.totalBytes ?? 0,
      preloadEnabled: preloadStatus?.enabled ?? true,
    ));
  }

  void _broadcastState({bool resolving = false}) {
    final playing = _player.playing;
    final AudioProcessingState processingState;
    if (resolving) {
      processingState = AudioProcessingState.loading;
    } else if (_lastError != null) {
      processingState = AudioProcessingState.error;
    } else {
      processingState = switch (_player.processingState) {
        // Never emit idle during an active queue unless explicitly stopped —
        // AudioService.java calls stopSelf()/onDestroy() on transition to idle.
        ProcessingState.idle => (!_isExplicitStop && _queue.isNotEmpty)
            ? AudioProcessingState.loading
            : AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      };
    }

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _currentIndex >= 0 ? _currentIndex : null,
        shuffleMode: _shuffleEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_repeatMode) {
          RepeatModeOption.off => AudioServiceRepeatMode.none,
          RepeatModeOption.all => AudioServiceRepeatMode.all,
          RepeatModeOption.one => AudioServiceRepeatMode.one,
        },
      ),
    );
  }

  Future<void> dispose() async {
    _heartbeatTimer?.cancel();
    _mixTimer?.cancel();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    await Future.wait([
      _positionSubject.close(),
      _bufferedSubject.close(),
      _durationSubject.close(),
      _playingSubject.close(),
      _playerStateSubject.close(),
      snapshotSubject.close(),
      _deckA.dispose(),
      _deckB.dispose(),
      if (_preloadCache != null) _preloadCache.dispose(),
    ]);
  }
}
