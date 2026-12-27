import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../core/constants/app_constants.dart';
import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import 'audio_source_resolver.dart';

class PreloadCacheSnapshot {
  const PreloadCacheSnapshot({
    this.readyTrackIds = const {},
    this.loadingTrackIds = const {},
    this.totalBytes = 0,
    this.enabled = true,
  });

  final Set<String> readyTrackIds;
  final Set<String> loadingTrackIds;
  final int totalBytes;
  final bool enabled;

  int get readyCount => readyTrackIds.length;
  double get totalMegabytes => totalBytes / (1024 * 1024);
}

class _PreloadEntry {
  _PreloadEntry({
    required this.trackId,
    required this.qualityTier,
    required this.stream,
    this.localPath,
    this.byteSize = 0,
  });

  final String trackId;
  final QualityTier qualityTier;
  final ResolvedAudioStream stream;
  final String? localPath;
  final int byteSize;

  bool get hasLocalFile =>
      localPath != null && byteSize > 0 && File(localPath!).existsSync();

  bool get isUsableUrl => !stream.isExpired && stream.uri.toString().isNotEmpty;
}

/// Bounded in-app preload memory for the upcoming 2 tracks.
///
/// - Resolves stream URLs into RAM and downloads complete audio files
///   sequentially (next +1 first, then next +2) into a dedicated temp cache
///   directory (`zylo_preload/`) using atomic `.part` -> final renames.
/// - Serves ready files via `Uri.file(...)` straight from the OS page cache
///   for instant, zero-buffering switches without risking dual-ExoPlayer crashes
///   or large Dart heap spikes.
/// - Strictly protects the currently playing track's cached file from eviction
///   until playback moves away from it.
class PreloadCacheService {
  PreloadCacheService({
    required this._resolver,
    this.maxUpcomingTracks = AppConstants.preloadUpcomingCount,
    this.maxCacheBytes = AppConstants.preloadMaxCacheBytes,
    this.minValidAudioBytes = 32 * 1024,
    this.startupDelay = const Duration(milliseconds: 600),
    this.downloadTimeout = const Duration(seconds: 30),
    http.Client? httpClient,
    this._cacheDirOverride,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final AudioSourceResolver _resolver;
  final int maxUpcomingTracks;
  final int maxCacheBytes;
  final int minValidAudioBytes;
  final Duration startupDelay;
  final Duration downloadTimeout;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Directory? _cacheDirOverride;

  final LinkedHashMap<String, _PreloadEntry> _entries = LinkedHashMap();
  final BehaviorSubject<PreloadCacheSnapshot> statusSubject =
      BehaviorSubject<PreloadCacheSnapshot>.seeded(
    const PreloadCacheSnapshot(),
  );

  Directory? _cacheDir;
  bool _initialized = false;
  bool _enabled = true;
  bool _disposed = false;
  int _generation = 0;
  String? _activeTrackId;
  Set<String> _loadingTrackIds = <String>{};
  Timer? _delayTimer;
  Completer<void>? _cancelSignal;

  bool get enabled => _enabled;
  PreloadCacheSnapshot get currentStatus => statusSubject.value;

  Future<void> init() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    try {
      final base = _cacheDirOverride ?? await getTemporaryDirectory();
      final dir = Directory(p.join(base.path, 'zylo_preload'));
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      // Clean any stale leftover files from previous sessions so cache always
      // starts fresh and never silently eats storage.
      await _wipeDirectory(dir);
    } catch (e) {
      debugPrint('[ZyloPreload] Cache directory init skipped: $e');
    }
    _emitStatus();
  }

  /// Marks the currently playing track so its preloaded file cannot be evicted
  /// while ExoPlayer is reading from it.
  void markActiveTrack(String? trackId) {
    _activeTrackId = trackId;
    _emitStatus();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    if (!value) {
      _cancelPending();
      await clearCache(keepActiveTrack: true);
    } else {
      _emitStatus();
    }
  }

  /// Returns a preloaded local-file stream (zero buffering) if ready, or a
  /// still-valid cached HTTPS stream (zero resolve delay) if downloading/partial.
  ///
  /// Returns `null` on cache miss or quality-tier mismatch.
  ResolvedAudioStream? getReadyStream(
    String trackId, {
    required QualityTier qualityTier,
  }) {
    final entry = _entries[trackId];
    if (entry == null || entry.qualityTier != qualityTier) return null;

    // Move to most-recently-used position.
    _entries.remove(trackId);
    _entries[trackId] = entry;

    if (entry.hasLocalFile) {
      debugPrint('[ZyloPreload] INSTANT HIT (local file) for trackId=$trackId');
      return ResolvedAudioStream(
        uri: Uri.file(entry.localPath!),
        videoId: entry.stream.videoId,
        bitrateKbps: entry.stream.bitrateKbps,
        codec: entry.stream.codec,
        resolvedAt: entry.stream.resolvedAt,
        headers: const {},
        expiresAt: null,
        sourceLabel: 'preload_cache',
        mimeType: entry.stream.mimeType,
        // Keep isOffline=false so server access locks still apply to streamed tracks.
        isOffline: false,
      );
    }

    if (entry.isUsableUrl) {
      debugPrint('[ZyloPreload] URL HIT (zero resolve wait) for trackId=$trackId');
      return entry.stream;
    }

    _entries.remove(trackId);
    _emitStatus();
    return null;
  }

  /// True when the full audio file for [trackId] is ready in local memory.
  bool isTrackReady(String trackId, {QualityTier? qualityTier}) {
    final entry = _entries[trackId];
    if (entry == null) return false;
    if (qualityTier != null && entry.qualityTier != qualityTier) return false;
    return entry.hasLocalFile;
  }

  /// Schedules sequential preloading of up to [maxUpcomingTracks] upcoming tracks.
  ///
  /// Cancels any previous preload cycle if the queue order changes.
  void scheduleUpcoming(
    List<Track> upcomingTracks, {
    required QualityTier qualityTier,
    bool immediate = false,
  }) {
    if (_disposed) return;
    _cancelPending();

    if (!_enabled || upcomingTracks.isEmpty) {
      _pruneToKeep(_activeTrackId != null ? {_activeTrackId!} : const {});
      _emitStatus();
      return;
    }

    final targets = <Track>[];
    final seen = <String>{};
    for (final t in upcomingTracks) {
      if (t.id == _activeTrackId || !seen.add(t.id)) continue;
      targets.add(t);
      if (targets.length >= maxUpcomingTracks) break;
    }

    if (targets.isEmpty) {
      _emitStatus();
      return;
    }

    final keepIds = <String>{
      ?_activeTrackId,
      ...targets.map((t) => t.id),
    };
    _pruneToKeep(keepIds, requiredTier: qualityTier);

    final gen = ++_generation;
    final cancelSignal = Completer<void>();
    _cancelSignal = cancelSignal;

    void start() {
      if (_disposed || gen != _generation || cancelSignal.isCompleted) return;
      unawaited(
        _runPreloadCycle(
          gen: gen,
          cancelSignal: cancelSignal,
          targets: targets,
          qualityTier: qualityTier,
        ),
      );
    }

    if (immediate || startupDelay <= Duration.zero) {
      start();
    } else {
      _delayTimer = Timer(startupDelay, start);
    }
  }

  /// Evicts a single track (e.g., if ExoPlayer reports a read error on it).
  Future<void> evict(String trackId) async {
    final removed = _entries.remove(trackId);
    if (removed?.localPath != null) {
      await _deleteQuietly(removed!.localPath!);
    }
    _emitStatus();
  }

  /// Clears all preloaded audio files and in-memory resolved URLs.
  Future<void> clearCache({bool keepActiveTrack = false}) async {
    _cancelPending();
    final keepId = keepActiveTrack ? _activeTrackId : null;
    final toDelete = <String>[];
    final keysToRemove = <String>[];

    for (final entry in _entries.entries) {
      if (keepId != null && entry.key == keepId) continue;
      keysToRemove.add(entry.key);
      if (entry.value.localPath != null) {
        toDelete.add(entry.value.localPath!);
      }
    }
    for (final key in keysToRemove) {
      _entries.remove(key);
    }
    for (final path in toDelete) {
      await _deleteQuietly(path);
    }
    if (!keepActiveTrack && _cacheDir != null && _cacheDir!.existsSync()) {
      await _wipeDirectory(_cacheDir!);
    }
    _emitStatus();
  }

  void _cancelPending() {
    _generation += 1;
    _delayTimer?.cancel();
    _delayTimer = null;
    final signal = _cancelSignal;
    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }
    _cancelSignal = null;
    if (_loadingTrackIds.isNotEmpty) {
      _loadingTrackIds = <String>{};
      _emitStatus();
    }
  }

  Future<void> _runPreloadCycle({
    required int gen,
    required Completer<void> cancelSignal,
    required List<Track> targets,
    required QualityTier qualityTier,
  }) async {
    if (!_initialized) {
      await init();
    }
    if (_disposed || gen != _generation || cancelSignal.isCompleted) return;

    for (final track in targets) {
      if (_disposed || gen != _generation || cancelSignal.isCompleted) break;

      final existing = _entries[track.id];
      if (existing != null &&
          existing.qualityTier == qualityTier &&
          existing.hasLocalFile) {
        continue;
      }

      _loadingTrackIds = {..._loadingTrackIds, track.id};
      _emitStatus();

      try {
        await _preloadSingleTrack(
          track: track,
          qualityTier: qualityTier,
          gen: gen,
          cancelSignal: cancelSignal,
        );
      } catch (e) {
        debugPrint('[ZyloPreload] Skipped "${track.title}": $e');
      } finally {
        if (gen == _generation) {
          _loadingTrackIds = {..._loadingTrackIds}..remove(track.id);
          _emitStatus();
        }
      }
    }
  }

  Future<void> _preloadSingleTrack({
    required Track track,
    required QualityTier qualityTier,
    required int gen,
    required Completer<void> cancelSignal,
  }) async {
    // 1. Reuse existing non-expired URL or resolve silently.
    ResolvedAudioStream? stream;
    final existing = _entries[track.id];
    if (existing != null &&
        existing.qualityTier == qualityTier &&
        existing.isUsableUrl) {
      stream = existing.stream;
    } else {
      stream = await _resolver.resolveStream(
        track,
        quality: qualityTier == QualityTier.dataSaver
            ? AudioQuality.normal
            : AudioQuality.high,
        qualityTier: qualityTier,
        forceRefresh: false,
        attempt: 0,
      );
    }

    if (_disposed || gen != _generation || cancelSignal.isCompleted) return;

    // Offline vault tracks are already stored locally.
    if (stream.isOffline || stream.uri.scheme == 'file') {
      return;
    }

    // Store resolved URL in memory immediately so skip is already fast even
    // while audio bytes are still downloading.
    _entries[track.id] = _PreloadEntry(
      trackId: track.id,
      qualityTier: qualityTier,
      stream: stream,
    );

    final dir = _cacheDir;
    if (dir == null || !dir.existsSync()) return;

    final ext = _pickExtension(stream);
    final safeId = _sanitizeFileName('${track.id}_${qualityTier.name}');
    final finalPath = p.join(dir.path, '$safeId.$ext');
    final partPath = '$finalPath.part';
    final partFile = File(partPath);

    IOSink? sink;
    StreamSubscription<List<int>>? sub;
    var received = 0;

    try {
      final request = http.Request('GET', stream.uri);
      stream.headers.forEach((k, v) => request.headers[k] = v);

      final response = await _httpClient.send(request).timeout(
            const Duration(seconds: 10),
          );

      if (_disposed || gen != _generation || cancelSignal.isCompleted) {
        return;
      }

      if (response.statusCode != 200 && response.statusCode != 206) {
        debugPrint(
          '[ZyloPreload] HTTP ${response.statusCode} for "${track.title}"',
        );
        return;
      }

      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html') ||
          contentType.contains('application/json')) {
        debugPrint(
          '[ZyloPreload] Unexpected content-type "$contentType" for "${track.title}"',
        );
        return;
      }

      final expectedLength = response.contentLength;
      if (expectedLength != null && expectedLength > maxCacheBytes) {
        debugPrint(
          '[ZyloPreload] File too large ($expectedLength bytes) for "${track.title}"',
        );
        return;
      }

      sink = partFile.openWrite();
      final done = Completer<void>();
      var timedOut = false;
      final timeoutTimer = Timer(downloadTimeout, () {
        timedOut = true;
        unawaited(sub?.cancel());
        if (!done.isCompleted) {
          done.completeError(TimeoutException('Preload download timed out'));
        }
      });

      sub = response.stream.listen(
        (chunk) {
          if (_disposed ||
              gen != _generation ||
              cancelSignal.isCompleted ||
              timedOut) {
            unawaited(sub?.cancel());
            if (!done.isCompleted) done.complete();
            return;
          }
          received += chunk.length;
          if (received > maxCacheBytes) {
            unawaited(sub?.cancel());
            if (!done.isCompleted) {
              done.completeError(StateError('Preload file exceeded byte cap'));
            }
            return;
          }
          sink?.add(chunk);
        },
        onError: (Object err) {
          if (!done.isCompleted) done.completeError(err);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );

      cancelSignal.future.then((_) {
        unawaited(sub?.cancel());
        if (!done.isCompleted) done.complete();
      });

      try {
        await done.future;
      } finally {
        timeoutTimer.cancel();
      }

      await sub.cancel();
      sub = null;
      await sink.flush();
      await sink.close();
      sink = null;

      if (_disposed || gen != _generation || cancelSignal.isCompleted) {
        await _deleteQuietly(partPath);
        return;
      }

      if (received < minValidAudioBytes) {
        await _deleteQuietly(partPath);
        return;
      }

      if (expectedLength != null &&
          expectedLength > 0 &&
          received < expectedLength) {
        await _deleteQuietly(partPath);
        return;
      }

      final finalFile = File(finalPath);
      if (finalFile.existsSync()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);

      _entries[track.id] = _PreloadEntry(
        trackId: track.id,
        qualityTier: qualityTier,
        stream: stream,
        localPath: finalPath,
        byteSize: received,
      );

      _enforceByteBudget(protectedIds: {
        ?_activeTrackId,
        track.id,
      });

      debugPrint(
        '[ZyloPreload] Ready (${(received / (1024 * 1024)).toStringAsFixed(1)} MB) "${track.title}"',
      );
      _emitStatus();
    } catch (e) {
      debugPrint('[ZyloPreload] Download aborted for "${track.title}": $e');
      await _deleteQuietly(partPath);
    } finally {
      try {
        await sub?.cancel();
      } catch (_) {}
      try {
        await sink?.close();
      } catch (_) {}
    }
  }

  void _pruneToKeep(Set<String> keepIds, {QualityTier? requiredTier}) {
    final removeKeys = <String>[];
    for (final entry in _entries.entries) {
      final isActive = entry.key == _activeTrackId;
      if (isActive) continue;
      final wrongTier =
          requiredTier != null && entry.value.qualityTier != requiredTier;
      if (!keepIds.contains(entry.key) || wrongTier) {
        removeKeys.add(entry.key);
      }
    }
    for (final key in removeKeys) {
      final removed = _entries.remove(key);
      if (removed?.localPath != null) {
        unawaited(_deleteQuietly(removed!.localPath!));
      }
    }
  }

  void _enforceByteBudget({required Set<String> protectedIds}) {
    var total = _totalLocalBytes();
    if (total <= maxCacheBytes) return;

    final keys = List<String>.of(_entries.keys);
    for (final key in keys) {
      if (total <= maxCacheBytes) break;
      if (protectedIds.contains(key)) continue;
      final entry = _entries[key];
      if (entry == null) continue;
      if (entry.localPath != null) {
        total -= entry.byteSize;
        unawaited(_deleteQuietly(entry.localPath!));
      }
      _entries.remove(key);
    }
  }

  int _totalLocalBytes() {
    var sum = 0;
    for (final entry in _entries.values) {
      if (entry.hasLocalFile) {
        sum += entry.byteSize;
      }
    }
    return sum;
  }

  void _emitStatus() {
    if (_disposed || statusSubject.isClosed) return;
    final ready = <String>{};
    var bytes = 0;
    for (final entry in _entries.values) {
      if (entry.hasLocalFile) {
        ready.add(entry.trackId);
        bytes += entry.byteSize;
      }
    }
    statusSubject.add(PreloadCacheSnapshot(
      readyTrackIds: ready,
      loadingTrackIds: Set.unmodifiable(_loadingTrackIds),
      totalBytes: bytes,
      enabled: _enabled,
    ));
  }

  String _pickExtension(ResolvedAudioStream stream) {
    final mime = (stream.mimeType ?? '').toLowerCase();
    final codec = stream.codec.toLowerCase();
    if (mime.contains('webm') || codec.contains('opus')) return 'webm';
    if (mime.contains('mp3') || codec.contains('mp3')) return 'mp3';
    if (mime.contains('ogg')) return 'ogg';
    return 'm4a';
  }

  String _sanitizeFileName(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }

  Future<void> _wipeDirectory(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    _cancelPending();
    await statusSubject.close();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}
