import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/app_settings.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import '../lyrics/lyrics_service.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';
import 'vault_proxy_server.dart';

class OfflineTrackEntry {
  const OfflineTrackEntry({
    required this.track,
    required this.filePath,
    required this.nonceBase64,
    required this.hmacBase64,
    required this.sizeBytes,
    required this.mimeType,
    required this.qualityLabel,
    required this.downloadedAt,
    this.artFilePath,
  });

  final Track track;
  final String filePath;
  final String nonceBase64;
  final String hmacBase64;
  final int sizeBytes;
  final String mimeType;
  final String qualityLabel;
  final DateTime downloadedAt;
  final String? artFilePath;

  Map<String, dynamic> toJson() => {
        'track': track.toJson(),
        'filePath': filePath,
        'nonceBase64': nonceBase64,
        'hmacBase64': hmacBase64,
        'sizeBytes': sizeBytes,
        'mimeType': mimeType,
        'qualityLabel': qualityLabel,
        'downloadedAt': downloadedAt.millisecondsSinceEpoch,
        'artFilePath': artFilePath,
      };

  factory OfflineTrackEntry.fromJson(Map<String, dynamic> json) {
    return OfflineTrackEntry(
      track: Track.fromJson(json['track'] as Map<String, dynamic>),
      filePath: (json['filePath'] ?? '').toString(),
      nonceBase64: (json['nonceBase64'] ?? '').toString(),
      hmacBase64: (json['hmacBase64'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] as int?) ?? 0,
      mimeType: (json['mimeType'] ?? 'audio/mp4').toString(),
      qualityLabel: (json['qualityLabel'] ?? 'Offline Audio').toString(),
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['downloadedAt'] as int?) ?? 0,
      ),
      artFilePath: json['artFilePath']?.toString(),
    );
  }
}

class DownloadTaskState {
  const DownloadTaskState({
    required this.track,
    required this.progress,
    required this.status,
    this.errorMessage,
  });

  final Track track;
  final double progress;
  final String status; // queued, downloading, encrypting, failed
  final String? errorMessage;
}

/// App-locked encrypted offline downloads vault.
///
/// Security architecture:
/// - Stored strictly inside `getApplicationSupportDirectory()/offline_vault/`
///   with a `.nomedia` marker file and opaque `<trackId>.pulse` filenames.
/// - Encrypted on-the-fly with **AES-256-CTR** (unique random 16-byte nonce per track)
///   and an **HMAC-SHA256** integrity tag stored in the manifest.
/// - 256-bit vault master key stored in `flutter_secure_storage` v11 using default
///   `AndroidOptions()` (RSA OAEP + AES-GCM; never deprecated `encryptedSharedPreferences`).
/// - Played exclusively via [VaultProxyServer] on `127.0.0.1` loopback with token auth.
class OfflineVaultService extends ChangeNotifier {
  OfflineVaultService({
    required this._storage,
    required this._lyricsService,
    this._onDownloadLogged,
  });

  static const String _masterKeyStorageKey = 'zylo_vault_master_key_v1';
  static const String _manifestCacheKey = 'zylo_offline_vault_manifest_v1';

  final LocalStorageService _storage;
  final LyricsService _lyricsService;
  final void Function(Track track, String qualityTier)? _onDownloadLogged;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Connectivity _connectivity = Connectivity();
  final AesCtr _cipher = AesCtr.with256bits(macAlgorithm: MacAlgorithm.empty);
  final Hmac _hmac = Hmac.sha256();

  SecretKey? _masterKey;
  Directory? _vaultDir;
  VaultProxyServer? _proxy;

  final Map<String, OfflineTrackEntry> _entries = {};
  final Map<String, DownloadTaskState> _activeTasks = {};
  final Map<String, bool> _cancelFlags = {};

  List<OfflineTrackEntry> get downloads {
    final list = _entries.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return list;
  }

  List<DownloadTaskState> get activeTasks => _activeTasks.values.toList();

  int get totalStorageBytes =>
      _entries.values.fold<int>(0, (sum, e) => sum + e.sizeBytes);

  bool isDownloaded(String trackId) => _entries.containsKey(trackId);
  bool isDownloading(String trackId) => _activeTasks.containsKey(trackId);

  OfflineTrackEntry? getEntry(String trackId) => _entries[trackId];

  Future<void> init() async {
    final supportDir = await getApplicationSupportDirectory();
    _vaultDir = Directory(p.join(supportDir.path, 'offline_vault'));
    if (!await _vaultDir!.exists()) {
      await _vaultDir!.create(recursive: true);
    }

    // Prevent gallery/media scanners from indexing encrypted vault files.
    final nomedia = File(p.join(_vaultDir!.path, '.nomedia'));
    if (!await nomedia.exists()) {
      await nomedia.writeAsBytes(const []);
    }

    await _loadManifest();

    _proxy = VaultProxyServer(
      masterKeyProvider: _ensureMasterKey,
      descriptorProvider: (trackId) async {
        final entry = _entries[trackId];
        if (entry == null) return null;
        return VaultTrackDescriptor(
          trackId: entry.track.id,
          filePath: entry.filePath,
          nonce: base64Decode(entry.nonceBase64),
          totalBytes: entry.sizeBytes,
          mimeType: entry.mimeType,
        );
      },
    );
    await _proxy!.start();
  }

  Future<SecretKey> _ensureMasterKey() async {
    if (_masterKey != null) return _masterKey!;
    final existingB64 = await _secureStorage.read(
      key: _masterKeyStorageKey,
      aOptions: const AndroidOptions(),
    );
    if (existingB64 != null && existingB64.isNotEmpty) {
      _masterKey = SecretKey(base64Decode(existingB64));
      return _masterKey!;
    }
    final rng = Random.secure();
    final raw = List<int>.generate(32, (_) => rng.nextInt(256));
    await _secureStorage.write(
      key: _masterKeyStorageKey,
      value: base64Encode(raw),
      aOptions: const AndroidOptions(),
    );
    _masterKey = SecretKey(raw);
    return _masterKey!;
  }

  /// Resolves an offline track into a loopback-proxied [ResolvedAudioStream]
  /// if it exists inside the vault (for Airplane Mode / zero-data playback).
  Future<ResolvedAudioStream?> resolveOfflineStream(String trackId) async {
    final entry = _entries[trackId];
    if (entry == null) return null;
    final file = File(entry.filePath);
    if (!await file.exists()) {
      _entries.remove(trackId);
      await _saveManifest();
      notifyListeners();
      return null;
    }
    final proxy = _proxy;
    if (proxy == null) await init();
    final uri = await _proxy!.buildTrackUri(trackId);
    return ResolvedAudioStream(
      uri: uri,
      videoId: trackId,
      bitrateKbps: 320,
      codec: 'AAC',
      mimeType: entry.mimeType,
      resolvedAt: entry.downloadedAt,
      isOffline: true,
      headers: const {},
      sourceLabel: 'offline_vault',
    );
  }

  /// Returns a cached non-encrypted thumbnail `file://` URI for Android
  /// System UI notification artwork when playing encrypted offline tracks.
  Future<Uri?> getNotificationArtUri(String trackId) async {
    final entry = _entries[trackId];
    if (entry == null || _vaultDir == null) return null;
    final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final thumbFile = File(p.join(_vaultDir!.path, '$safeId.notif.jpg'));
    if (await thumbFile.exists()) {
      return thumbFile.uri;
    }
    return null;
  }

  Future<void> downloadTrack(
    Track track, {
    required AudioSourceResolver resolver,
    required AudioQualitySettings qualitySettings,
  }) async {
    if (_activeTasks.containsKey(track.id)) return;

    // Respect "Download on Wi-Fi Only" toggle.
    if (qualitySettings.wifiOnlyDownloads) {
      final conn = await _connectivity.checkConnectivity();
      final onWifi = conn.contains(ConnectivityResult.wifi) ||
          conn.contains(ConnectivityResult.ethernet);
      if (!onWifi) {
        _activeTasks[track.id] = DownloadTaskState(
          track: track,
          progress: 0,
          status: 'failed',
          errorMessage: 'Waiting for Wi-Fi (enabled in Downloads settings)',
        );
        notifyListeners();
        return;
      }
    }

    _cancelFlags[track.id] = false;
    _activeTasks[track.id] = DownloadTaskState(
      track: track,
      progress: 0,
      status: 'downloading',
    );
    notifyListeners();

    final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final outPath = p.join(_vaultDir!.path, '$safeId.pulse');
    final outFile = File(outPath);
    IOSink? sink;
    http.Client? client;

    try {
      final tier = qualitySettings.effectiveDownloadQuality;
      final resolved = await resolver.resolveStream(
        track,
        quality: tier == QualityTier.dataSaver
            ? AudioQuality.normal
            : AudioQuality.high,
        qualityTier: tier,
        forceRefresh: true,
      );

      final masterKey = await _ensureMasterKey();
      final rng = Random.secure();
      final nonce = List<int>.generate(16, (_) => rng.nextInt(256));

      client = http.Client();
      final request = http.Request('GET', resolved.uri);
      resolved.headers.forEach((k, v) => request.headers[k] = v);
      final streamed = await client.send(request).timeout(
            const Duration(seconds: 15),
          );
      if (streamed.statusCode != 200 && streamed.statusCode != 206) {
        throw StateError('Download failed (HTTP ${streamed.statusCode})');
      }

      final totalBytes = streamed.contentLength ?? 0;
      sink = outFile.openWrite(mode: FileMode.write);

      var processedBytes = 0;
      final macSink = await _hmac.newMacSink(secretKey: masterKey);
      // Buffer to 64KB-aligned AES-CTR chunks & throttle UI ticks to ~180ms.
      final pending = <int>[];
      var blockIndex = 0;
      var lastNotifyMs = 0;

      await for (final chunk in streamed.stream) {
        if (_cancelFlags[track.id] == true) {
          throw StateError('Cancelled');
        }
        pending.addAll(chunk);
        final alignedLen = (pending.length ~/ 65536) * 65536;
        if (alignedLen > 0) {
          final slice = Uint8List.fromList(pending.sublist(0, alignedLen));
          pending.removeRange(0, alignedLen);
          final counter = computeCtrCounterAtBlock(nonce, blockIndex);
          blockIndex += alignedLen ~/ 16;
          final encrypted = await _cipher.encrypt(
            slice,
            secretKey: masterKey,
            nonce: counter,
          );
          sink.add(encrypted.cipherText);
          macSink.add(encrypted.cipherText);
          processedBytes += alignedLen;

          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastNotifyMs >= 180) {
            lastNotifyMs = nowMs;
            final progress = totalBytes > 0
                ? (processedBytes / totalBytes).clamp(0.0, 0.99)
                : 0.5;
            _activeTasks[track.id] = DownloadTaskState(
              track: track,
              progress: progress,
              status: 'encrypting',
            );
            notifyListeners();
          }
        }
      }

      // Encrypt remaining trailing bytes (< 16 bytes).
      if (pending.isNotEmpty) {
        final counter = computeCtrCounterAtBlock(nonce, blockIndex);
        final encrypted = await _cipher.encrypt(
          Uint8List.fromList(pending),
          secretKey: masterKey,
          nonce: counter,
        );
        sink.add(encrypted.cipherText);
        macSink.add(encrypted.cipherText);
        processedBytes += pending.length;
      }

      await sink.flush();
      await sink.close();
      sink = null;
      macSink.close();
      final mac = await macSink.mac();

      // Cache encrypted artwork & LRCLIB lyrics for Airplane Mode playback.
      final artPath = await _downloadEncryptedArt(track, safeId, masterKey);
      unawaited(_lyricsService.fetchLyrics(track));

      final entry = OfflineTrackEntry(
        track: track,
        filePath: outPath,
        nonceBase64: base64Encode(nonce),
        hmacBase64: base64Encode(mac.bytes),
        sizeBytes: processedBytes,
        mimeType: resolved.mimeType ?? 'audio/mp4',
        qualityLabel: 'Offline • Encrypted',
        downloadedAt: DateTime.now(),
        artFilePath: artPath,
      );

      _entries[track.id] = entry;
      _activeTasks.remove(track.id);
      _cancelFlags.remove(track.id);
      await _saveManifest();
      _onDownloadLogged?.call(track, tier.key);
      notifyListeners();
    } catch (e) {
      try {
        await sink?.close();
        if (await outFile.exists()) await outFile.delete();
      } catch (_) {}

      final wasCancelled = _cancelFlags[track.id] == true;
      _cancelFlags.remove(track.id);
      if (wasCancelled) {
        _activeTasks.remove(track.id);
      } else {
        _activeTasks[track.id] = DownloadTaskState(
          track: track,
          progress: 0,
          status: 'failed',
          errorMessage: 'Download failed. Please try again.',
        );
      }
      notifyListeners();
    } finally {
      client?.close();
    }
  }

  Future<String?> _downloadEncryptedArt(
    Track track,
    String safeId,
    SecretKey masterKey,
  ) async {
    final url = track.highResArtworkUrl;
    if (url.isEmpty || _vaultDir == null) return null;
    try {
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
      // Non-encrypted thumbnail strictly for Android notification System UI artUri.
      try {
        final notifThumb = File(p.join(_vaultDir!.path, '$safeId.notif.jpg'));
        await notifThumb.writeAsBytes(resp.bodyBytes);
      } catch (_) {}
      final nonce = List<int>.generate(16, (_) => Random.secure().nextInt(256));
      final enc = await _cipher.encrypt(
        resp.bodyBytes,
        secretKey: masterKey,
        nonce: nonce,
      );
      final path = p.join(_vaultDir!.path, '$safeId.art.pulse');
      await File(path).writeAsBytes([...nonce, ...enc.cipherText]);
      return path;
    } catch (_) {
      return null;
    }
  }

  void cancelDownload(String trackId) {
    _cancelFlags[trackId] = true;
    _activeTasks.remove(trackId);
    notifyListeners();
  }

  void dismissFailedTask(String trackId) {
    _activeTasks.remove(trackId);
    notifyListeners();
  }

  Future<void> deleteDownload(String trackId) async {
    final entry = _entries.remove(trackId);
    if (entry != null) {
      try {
        final f = File(entry.filePath);
        if (await f.exists()) await f.delete();
        if (entry.artFilePath != null) {
          final af = File(entry.artFilePath!);
          if (await af.exists()) await af.delete();
        }
      } catch (_) {}
      await _saveManifest();
      notifyListeners();
    }
  }

  Future<void> clearAllDownloads() async {
    for (final id in _activeTasks.keys.toList()) {
      _cancelFlags[id] = true;
    }
    _activeTasks.clear();
    for (final entry in _entries.values) {
      try {
        final f = File(entry.filePath);
        if (await f.exists()) await f.delete();
        if (entry.artFilePath != null) {
          final af = File(entry.artFilePath!);
          if (await af.exists()) await af.delete();
        }
      } catch (_) {}
    }
    _entries.clear();
    await _saveManifest();
    notifyListeners();
  }

  Future<void> _loadManifest() async {
    final raw = await _storage.getJsonCache(_manifestCacheKey);
    if (raw is! List) return;
    _entries.clear();
    for (final item in raw.whereType<Map<String, dynamic>>()) {
      try {
        final entry = OfflineTrackEntry.fromJson(item);
        if (await File(entry.filePath).exists()) {
          _entries[entry.track.id] = entry;
        }
      } catch (_) {}
    }
  }

  Future<void> _saveManifest() async {
    await _storage.setJsonCache(
      _manifestCacheKey,
      _entries.values.map((e) => e.toJson()).toList(),
      const Duration(days: 3650),
    );
  }

  @override
  void dispose() {
    unawaited(_proxy?.stop());
    super.dispose();
  }
}
