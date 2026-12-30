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
      final masterKey = await _ensureMasterKey();
      const maxAttempts = 3;
      Object? lastFailure;
      String? resolvedMimeType;
      List<int>? finalNonce;
      Mac? finalMac;
      var processedBytes = 0;
      var succeeded = false;

      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        if (_cancelFlags[track.id] == true) {
          throw StateError('Cancelled');
        }
        try {
          if (await outFile.exists()) {
            await outFile.delete();
          }
          sink = null;
          client?.close();
          client = http.Client();

          final resolved = await resolver.resolveStream(
            track,
            quality: tier == QualityTier.dataSaver
                ? AudioQuality.normal
                : AudioQuality.high,
            qualityTier: tier,
            forceRefresh: attempt > 0,
            attempt: attempt,
          );

          final urlLower = resolved.uri.toString().toLowerCase();
          final mimeLower = (resolved.mimeType ?? '').toLowerCase();
          if (urlLower.contains('.m3u8') || mimeLower.contains('mpegurl')) {
            throw StateError('HLS playlist is not directly downloadable');
          }

          final headers = <String, String>{
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',
            'Accept': '*/*',
            ...resolved.headers,
          };

          final rng = Random.secure();
          final nonce = List<int>.generate(16, (_) => rng.nextInt(256));
          final macSink = await _hmac.newMacSink(secretKey: masterKey);
          sink = outFile.openWrite(mode: FileMode.write);
          processedBytes = 0;
          final pending = <int>[];
          var blockIndex = 0;
          var lastNotifyMs = 0;

          Future<void> writeChunk(List<int> data, int totalHint) async {
            pending.addAll(data);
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
              sink!.add(encrypted.cipherText);
              macSink.add(encrypted.cipherText);
              processedBytes += alignedLen;

              final nowMs = DateTime.now().millisecondsSinceEpoch;
              if (nowMs - lastNotifyMs >= 180) {
                lastNotifyMs = nowMs;
                final progress = totalHint > 0
                    ? (processedBytes / totalHint).clamp(0.0, 0.99)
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

          final request = http.Request('GET', resolved.uri);
          request.headers.addAll(headers);
          final streamed = await client.send(request).timeout(
                const Duration(seconds: 18),
              );

          final contentType =
              (streamed.headers['content-type'] ?? '').toLowerCase();
          if (contentType.contains('mpegurl') ||
              contentType.contains('text/html') ||
              contentType.contains('text/plain')) {
            throw StateError('Non-audio response ($contentType)');
          }

          if (streamed.statusCode == 200 || streamed.statusCode == 206) {
            final totalBytes = streamed.contentLength ?? 0;
            await for (final chunk in streamed.stream.timeout(
              const Duration(seconds: 22),
            )) {
              if (_cancelFlags[track.id] == true) {
                throw StateError('Cancelled');
              }
              await writeChunk(chunk, totalBytes);
            }
          } else if (streamed.statusCode == 403 ||
              streamed.statusCode == 416 ||
              streamed.statusCode == 503) {
            // Chunked Range fallback (bypasses single-GET throttling/403 on googlevideo.com).
            const chunkSize = 512 * 1024;
            var offset = 0;
            var totalSize = 0;
            while (true) {
              if (_cancelFlags[track.id] == true) {
                throw StateError('Cancelled');
              }
              final rangeReq = http.Request('GET', resolved.uri);
              rangeReq.headers.addAll(headers);
              rangeReq.headers['Range'] =
                  'bytes=$offset-${offset + chunkSize - 1}';
              final rResp = await client.send(rangeReq).timeout(
                    const Duration(seconds: 18),
                  );
              if (rResp.statusCode != 200 && rResp.statusCode != 206) {
                throw StateError('Download failed (HTTP ${rResp.statusCode})');
              }
              final cRange = rResp.headers['content-range'] ?? '';
              final slashIdx = cRange.indexOf('/');
              if (slashIdx != -1) {
                totalSize =
                    int.tryParse(cRange.substring(slashIdx + 1).trim()) ??
                        totalSize;
              }
              final bytes = await rResp.stream
                  .toBytes()
                  .timeout(const Duration(seconds: 22));
              if (bytes.isEmpty) break;
              await writeChunk(bytes, totalSize);
              offset += bytes.length;
              if (rResp.statusCode == 200 ||
                  (totalSize > 0 && offset >= totalSize) ||
                  bytes.length < chunkSize) {
                break;
              }
            }
          } else {
            throw StateError('Download failed (HTTP ${streamed.statusCode})');
          }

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

          // Reject tiny/corrupted responses (error bodies, empty streams, stub files).
          if (processedBytes < 16384) {
            throw StateError('Incomplete audio ($processedBytes bytes)');
          }

          await sink.flush();
          await sink.close();
          sink = null;
          macSink.close();
          finalMac = await macSink.mac();
          finalNonce = nonce;
          resolvedMimeType = resolved.mimeType ?? 'audio/mp4';
          succeeded = true;
          break;
        } catch (e) {
          if (_cancelFlags[track.id] == true) rethrow;
          lastFailure = e;
          debugPrint(
            '[ZyloDownload] Attempt ${attempt + 1}/$maxAttempts failed for "${track.title}": $e',
          );
          try {
            await sink?.close();
          } catch (_) {}
          sink = null;
          resolver.invalidate(track.id);
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }

      if (!succeeded || finalNonce == null || finalMac == null) {
        throw lastFailure ?? StateError('All download attempts failed');
      }

      // Cache encrypted artwork & LRCLIB lyrics for Airplane Mode playback.
      final artPath = await _downloadEncryptedArt(track, safeId, masterKey);
      unawaited(_lyricsService.fetchLyrics(track));

      final entry = OfflineTrackEntry(
        track: track,
        filePath: outPath,
        nonceBase64: base64Encode(finalNonce),
        hmacBase64: base64Encode(finalMac.bytes),
        sizeBytes: processedBytes,
        mimeType: resolvedMimeType ?? 'audio/mp4',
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
      debugPrint('[ZyloDownload] Final failure for "${track.title}": $e');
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
