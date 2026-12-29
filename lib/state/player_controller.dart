import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';

import '../audio/pulse_audio_handler.dart';
import '../core/utils/color_extractor.dart';
import '../models/audio_quality_settings.dart';
import '../models/lyric_line.dart';
import '../models/track.dart';
import '../services/lyrics/lyrics_service.dart';

/// Reactive UI facade around [PulseAudioHandler], ambient album-art colors,
/// and live LRCLIB synced lyrics.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this._handler,
    required this._lyricsService,
  }) {
    _bind();
  }

  final PulseAudioHandler _handler;
  final LyricsService _lyricsService;

  final List<StreamSubscription<dynamic>> _subs = [];

  PlaybackSnapshot _snapshot = const PlaybackSnapshot(
    queue: [],
    currentIndex: -1,
    shuffleEnabled: false,
    repeatMode: RepeatModeOption.off,
    autoplayEnabled: true,
    isResolving: false,
    isAutoplayLoading: false,
  );

  bool _isPlaying = false;
  ProcessingState _processingState = ProcessingState.idle;
  Duration _position = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  Duration _duration = Duration.zero;

  List<Color> _ambientColors = ColorExtractor.defaultPalette;
  String? _lastPaletteTrackId;

  LyricsResult _lyrics = const LyricsResult();
  bool _isLyricsLoading = false;
  String? _lastLyricsTrackId;

  // Getters
  PlaybackSnapshot get snapshot => _snapshot;
  List<Track> get queue => _snapshot.queue;
  int get currentIndex => _snapshot.currentIndex;
  Track? get currentTrack => _snapshot.currentTrack;
  bool get hasTrack => currentTrack != null;
  bool get isPlaying => _isPlaying;
  bool get isLoading {
    if (_snapshot.isResolving) return true;
    if (_snapshot.errorMessage != null) return false;
    return _processingState == ProcessingState.loading ||
        _processingState == ProcessingState.buffering;
  }
  bool get shuffleEnabled => _snapshot.shuffleEnabled;
  RepeatModeOption get repeatMode => _snapshot.repeatMode;
  bool get autoplayEnabled => _snapshot.autoplayEnabled;
  bool get isAutoplayLoading => _snapshot.isAutoplayLoading;
  bool get isCrossfading => _snapshot.isCrossfading;
  String? get mixingIntoTitle => _snapshot.mixingIntoTitle;
  bool get crossfadeEnabled => _snapshot.crossfadeEnabled;
  int get crossfadeDurationSeconds => _snapshot.crossfadeDurationSeconds;
  TransitionMode get transitionMode => _snapshot.transitionMode;
  AutoMixIntensity get autoMixIntensity => _snapshot.autoMixIntensity;
  bool get beatSyncEnabled => _snapshot.beatSyncEnabled;
  bool get eqHandoffEnabled => _snapshot.eqHandoffEnabled;
  QualityTier get activeQualityTier => _snapshot.activeQualityTier;
  String? get errorMessage => _snapshot.errorMessage;
  bool get isOfflineTrack => _snapshot.isOfflineTrack;
  String? get streamingLockedReason => _snapshot.streamingLockedReason;
  Set<String> get preloadedTrackIds => _snapshot.preloadedTrackIds;
  Set<String> get preloadingTrackIds => _snapshot.preloadingTrackIds;
  int get preloadTotalBytes => _snapshot.preloadTotalBytes;
  bool get preloadEnabled => _snapshot.preloadEnabled;
  AudioQualitySettings get qualitySettings => _handler.qualitySettings;

  DateTime _lastPositionNotify = DateTime.fromMillisecondsSinceEpoch(0);

  Duration get position => _position;
  Duration get bufferedPosition => _bufferedPosition;
  Duration get duration {
    if (_duration > Duration.zero) return _duration;
    return currentTrack?.duration ?? Duration.zero;
  }

  List<Color> get ambientColors => _ambientColors;
  LyricsResult get lyrics => _lyrics;
  bool get isLyricsLoading => _isLyricsLoading;

  void _bind() {
    _subs.add(
      _handler.snapshotSubject.listen((snap) {
        final previousId = _snapshot.currentTrack?.id;
        _snapshot = snap;
        final nextTrack = snap.currentTrack;
        if (nextTrack != null && nextTrack.id != previousId) {
          _onActiveTrackChanged(nextTrack);
        }
        notifyListeners();
      }),
    );

    _subs.add(
      _handler.playerStateStream.listen((state) {
        _isPlaying = state.playing;
        _processingState = state.processingState;
        notifyListeners();
      }),
    );

    _subs.add(
      _handler.positionStream.listen((pos) {
        _position = pos;
        final now = DateTime.now();
        if (pos == Duration.zero ||
            now.difference(_lastPositionNotify).inMilliseconds >= 180) {
          _lastPositionNotify = now;
          notifyListeners();
        }
      }),
    );

    _subs.add(
      _handler.bufferedPositionStream.listen((pos) {
        _bufferedPosition = pos;
        notifyListeners();
      }),
    );

    _subs.add(
      _handler.durationStream.listen((dur) {
        if (dur != null && dur > Duration.zero) {
          _duration = dur;
          notifyListeners();
        }
      }),
    );
  }

  void _onActiveTrackChanged(Track track) {
    _duration = track.duration;
    _position = Duration.zero;

    if (_lastPaletteTrackId != track.id) {
      _lastPaletteTrackId = track.id;
      final cachedPalette = ColorExtractor.getCached(track.highResArtworkUrl);
      if (cachedPalette != null) {
        _ambientColors = cachedPalette;
      } else {
        unawaited(_extractPalette(track));
      }
    }

    if (_lastLyricsTrackId != track.id) {
      _lastLyricsTrackId = track.id;
      unawaited(_loadLyrics(track));
    }
  }

  Future<void> _extractPalette(Track track) async {
    final palette = await ColorExtractor.extractFromUrl(track.highResArtworkUrl);
    if (_lastPaletteTrackId == track.id) {
      _ambientColors = palette;
      notifyListeners();
    }
  }

  Future<void> _loadLyrics(Track track) async {
    _isLyricsLoading = true;
    _lyrics = const LyricsResult();
    notifyListeners();

    final result = await _lyricsService.fetchLyrics(track);
    if (_lastLyricsTrackId == track.id) {
      _lyrics = result;
      _isLyricsLoading = false;
      notifyListeners();
    }
  }

  Future<void> retryLyrics() async {
    final track = currentTrack;
    if (track == null) return;
    _lastLyricsTrackId = track.id;
    await _loadLyrics(track);
  }

  // Controls
  Future<void> playTrack(Track track) => _handler.playTrack(track);

  Future<void> playFromSearch(Track track) =>
      _handler.playTrackWithSmartRadio(track);

  Future<void> shufflePlayQueue(List<Track> tracks) =>
      _handler.shufflePlayQueue(tracks);

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) =>
      _handler.playQueue(tracks, initialIndex: initialIndex);

  Future<void> togglePlayPause() =>
      _isPlaying ? _handler.pause() : _handler.play();

  Future<void> play() => _handler.play();
  Future<void> pause() => _handler.pause();
  Future<void> skipNext() => _handler.skipToNext();
  Future<void> skipPrevious() => _handler.skipToPrevious();
  Future<void> seek(Duration position) => _handler.seek(position);

  void toggleShuffle() => _handler.toggleShuffle();
  void cycleRepeatMode() => _handler.cycleRepeatMode();
  void setAutoplayEnabled(bool enabled) => _handler.setAutoplayEnabled(enabled);
  Future<void> setPreloadEnabled(bool enabled) =>
      _handler.setPreloadEnabled(enabled);
  void updateTransitionSettings({
    required bool crossfadeEnabled,
    required int crossfadeDurationSeconds,
    required bool seamlessManualSkip,
    required bool autoplayEnabled,
  }) =>
      _handler.updateTransitionSettings(
        crossfadeEnabled: crossfadeEnabled,
        crossfadeDurationSeconds: crossfadeDurationSeconds,
        seamlessManualSkip: seamlessManualSkip,
        autoplayEnabled: autoplayEnabled,
      );

  void updateQualitySettings(AudioQualitySettings settings) =>
      _handler.updateQualitySettings(settings);

  Future<void> switchQualityOrSourceOnTheFly(AudioQualitySettings settings) =>
      _handler.switchQualityOrSourceOnTheFly(settings);

  void setStreamingLocked(String? reason) =>
      _handler.setStreamingLocked(reason);

  void enqueueNext(Track track) => _handler.enqueueNext(track);
  void enqueueEnd(Track track) => _handler.enqueueEnd(track);
  void removeFromQueue(int index) => _handler.removeFromQueue(index);
  void reorderQueue(int oldIndex, int newIndex) =>
      _handler.reorderQueue(oldIndex, newIndex);
  Future<void> jumpToQueueIndex(int index) => _handler.jumpToQueueIndex(index);

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }
}
