import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.tagName,
    required this.title,
    required this.notes,
    required this.downloadUrl,
    required this.assetName,
    required this.sizeBytes,
    this.publishedAt,
  });

  final String version;
  final String tagName;
  final String title;
  final String notes;
  final String downloadUrl;
  final String assetName;
  final int sizeBytes;
  final DateTime? publishedAt;

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// Checks GitHub Releases for newer Zylo APK builds, downloads with live
/// progress inside app cache, and launches Android's in-place installer.
///
/// Uses zero secrets / tokens — reads public releases from:
/// `https://api.github.com/repos/Ayush242007/zylo-music/releases/latest`
class OtaUpdateService extends ChangeNotifier {
  static const MethodChannel _sysChannel = MethodChannel('zylo/system');

  String _currentVersion = AppConstants.appVersion;
  int _currentBuild = 0;

  bool _isChecking = false;
  bool _isDownloading = false;
  double _downloadProgress = 0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _statusMessage;
  String? _errorMessage;
  AppUpdateInfo? _availableUpdate;
  http.Client? _downloadClient;
  bool _cancelRequested = false;

  String get currentVersion => _currentVersion;
  int get currentBuild => _currentBuild;
  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  bool get hasUpdate => _availableUpdate != null;

  Future<void> init() async {
    if (Platform.isAndroid) {
      try {
        final info = await _sysChannel.invokeMapMethod<String, dynamic>(
          'getAppVersion',
        );
        if (info != null) {
          final name = info['versionName'] as String?;
          final code = info['versionCode'] as int?;
          if (name != null && name.isNotEmpty) _currentVersion = name;
          if (code != null) _currentBuild = code;
        }
      } catch (_) {}
    }
    unawaited(_cleanupOldUpdateApks());
    notifyListeners();
  }

  /// Cleans up leftover update APKs from previous successful installs.
  Future<void> _cleanupOldUpdateApks() async {
    if (!Platform.isAndroid) return;
    try {
      final cache = await getTemporaryDirectory();
      final dir = Directory('${cache.path}/updates');
      if (await dir.exists()) {
        final entries = await dir.list().toList();
        for (final entry in entries) {
          if (entry is File && entry.path.endsWith('.apk')) {
            final stat = await entry.stat();
            if (DateTime.now().difference(stat.modified).inHours >= 6) {
              await entry.delete().catchError((_) => entry);
            }
          }
        }
      }
    } catch (_) {}
  }

  /// Checks GitHub Releases API for a newer build for the current platform
  /// (`.apk` on Android, `.ipa` on iOS, `.dmg` on macOS).
  Future<AppUpdateInfo?> checkForUpdates({bool manual = false}) async {
    if (_isChecking || _isDownloading) return _availableUpdate;
    _isChecking = true;
    _errorMessage = null;
    if (manual) _statusMessage = 'Checking for updates…';
    notifyListeners();

    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/${AppConstants.githubRepo}/releases/latest',
      );
      final ua = Platform.isIOS
          ? 'ZyloIOSUpdater/${AppConstants.appVersion}'
          : Platform.isMacOS
              ? 'ZyloMacUpdater/${AppConstants.appVersion}'
              : 'ZyloAndroidUpdater/${AppConstants.appVersion}';
      final res = await http
          .get(
            uri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': ua,
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 404) {
        _availableUpdate = null;
        if (manual) _statusMessage = 'No published releases yet.';
        return null;
      }
      if (res.statusCode != 200) {
        if (manual) _errorMessage = "Couldn't check for updates right now.";
        return null;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] as String? ?? '').trim();
      final remoteVersion = _normalizeVersion(tagName);
      if (remoteVersion.isEmpty) {
        if (manual) _statusMessage = 'You are up to date.';
        return null;
      }

      final desiredExt = Platform.isIOS
          ? '.ipa'
          : Platform.isMacOS
              ? '.dmg'
              : '.apk';
      final assets = (data['assets'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final matchingAsset = assets.firstWhere(
        (a) => (a['name'] as String? ?? '').toLowerCase().endsWith(desiredExt),
        orElse: () => <String, dynamic>{},
      );
      final fallbackReleaseUrl = (data['html_url'] as String? ?? '').trim();
      final assetUrl =
          (matchingAsset['browser_download_url'] as String? ?? '').trim();
      final dlUrl = assetUrl.isNotEmpty
          ? assetUrl
          : (Platform.isAndroid ? '' : fallbackReleaseUrl);
      if (dlUrl.isEmpty) {
        _availableUpdate = null;
        if (manual) {
          _statusMessage = 'Latest release has no $desiredExt attached.';
        }
        return null;
      }

      final isNewer = compareVersions(remoteVersion, _currentVersion) > 0;
      if (!isNewer) {
        _availableUpdate = null;
        if (manual) {
          _statusMessage = 'You are on the latest version (v$_currentVersion).';
        }
        return null;
      }

      final prefs = await SharedPreferences.getInstance();
      final skipped = prefs.getString(AppConstants.prefSkippedUpdateVersion);
      if (!manual && skipped == remoteVersion) {
        return null;
      }

      final info = AppUpdateInfo(
        version: remoteVersion,
        tagName: tagName,
        title: (data['name'] as String? ?? '').trim().isNotEmpty
            ? (data['name'] as String).trim()
            : 'Zylo v$remoteVersion',
        notes: (data['body'] as String? ?? '').trim(),
        downloadUrl: dlUrl,
        assetName: (matchingAsset['name'] as String? ??
                'Zylo-v$remoteVersion$desiredExt')
            .trim(),
        sizeBytes: (matchingAsset['size'] as num?)?.toInt() ?? 0,
        publishedAt: DateTime.tryParse(data['published_at'] as String? ?? ''),
      );

      _availableUpdate = info;
      _statusMessage = 'Update v$remoteVersion is available!';
      return info;
    } catch (e) {
      debugPrint('[ZyloOTA] Check failed: $e');
      if (manual) _errorMessage = 'No internet connection or update check failed.';
      return null;
    } finally {
      _isChecking = false;
      notifyListeners();
    }
  }

  /// Opens the platform update download link externally on iOS/macOS.
  Future<bool> openExternalUpdate(AppUpdateInfo info) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [info.downloadUrl]);
        return true;
      }
      if (Platform.isIOS) {
        const widgetChannel = MethodChannel('com.zylo.music/widget');
        final ok = await widgetChannel.invokeMethod<bool>(
          'openExternalUrl',
          {'url': info.downloadUrl},
        );
        return ok ?? false;
      }
    } catch (e) {
      debugPrint('[ZyloOTA] openExternalUpdate failed: $e');
    }
    return false;
  }

  Future<void> skipVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefSkippedUpdateVersion, version);
    _availableUpdate = null;
    _statusMessage = null;
    notifyListeners();
  }

  void cancelDownload() {
    if (!_isDownloading) return;
    _cancelRequested = true;
    _downloadClient?.close();
  }

  /// Downloads the APK directly into `cache/updates/` and launches Android's
  /// in-place package installer. Returns:
  /// - `'STARTED'` when Android installer opened
  /// - `'PERMISSION_REQUIRED'` when user needs to allow "Install unknown apps"
  /// - `'CANCELLED'` if cancelled
  /// - `'ERROR'` if something failed (check [errorMessage])
  Future<String> downloadAndInstall(AppUpdateInfo info) async {
    if (!Platform.isAndroid || _isDownloading) return 'ERROR';
    _isDownloading = true;
    _cancelRequested = false;
    _downloadProgress = 0;
    _downloadedBytes = 0;
    _totalBytes = info.sizeBytes;
    _errorMessage = null;
    _statusMessage = 'Downloading v${info.version}…';
    notifyListeners();

    File? targetFile;
    final client = http.Client();
    _downloadClient = client;

    try {
      final cache = await getTemporaryDirectory();
      final updatesDir = Directory('${cache.path}/updates');
      if (!await updatesDir.exists()) {
        await updatesDir.create(recursive: true);
      }
      final safeName = info.assetName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      targetFile = File('${updatesDir.path}/$safeName');

      // Reuse already-downloaded file if size matches exactly.
      if (await targetFile.exists() &&
          info.sizeBytes > 0 &&
          await targetFile.length() == info.sizeBytes) {
        _downloadProgress = 1;
        _downloadedBytes = info.sizeBytes;
        _statusMessage = 'Launching installer…';
        notifyListeners();
        return await _launchInstaller(targetFile.path);
      }

      final request = http.Request('GET', Uri.parse(info.downloadUrl))
        ..headers['User-Agent'] = 'ZyloAndroidUpdater/${AppConstants.appVersion}';
      final streamed = await client.send(request).timeout(const Duration(seconds: 30));

      if (streamed.statusCode != 200) {
        _errorMessage = 'Download failed (HTTP ${streamed.statusCode}).';
        return 'ERROR';
      }

      final contentLength = streamed.contentLength ?? info.sizeBytes;
      _totalBytes = contentLength > 0 ? contentLength : info.sizeBytes;

      final sink = targetFile.openWrite();
      var received = 0;
      var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

      await for (final chunk in streamed.stream) {
        if (_cancelRequested) {
          await sink.close();
          if (await targetFile.exists()) await targetFile.delete().catchError((_) => targetFile!);
          _statusMessage = 'Download cancelled.';
          return 'CANCELLED';
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds >= 90) {
          lastNotify = now;
          _downloadedBytes = received;
          if (_totalBytes > 0) {
            _downloadProgress = (received / _totalBytes).clamp(0.0, 1.0);
          }
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();

      if (received < 1024 * 1024) {
        _errorMessage = 'Downloaded file is incomplete. Please retry.';
        if (await targetFile.exists()) await targetFile.delete().catchError((_) => targetFile!);
        return 'ERROR';
      }

      _downloadedBytes = received;
      _downloadProgress = 1.0;
      _statusMessage = 'Opening installer…';
      notifyListeners();

      return await _launchInstaller(targetFile.path);
    } catch (e) {
      if (_cancelRequested) {
        _statusMessage = 'Download cancelled.';
        return 'CANCELLED';
      }
      debugPrint('[ZyloOTA] Download error: $e');
      _errorMessage = 'Update download failed. Check your connection and try again.';
      return 'ERROR';
    } finally {
      client.close();
      _downloadClient = null;
      _isDownloading = false;
      notifyListeners();
    }
  }

  Future<String> _launchInstaller(String apkPath) async {
    try {
      final result = await _sysChannel.invokeMethod<String>(
        'installApk',
        {'path': apkPath},
      );
      if (result == 'PERMISSION_REQUIRED') {
        _statusMessage = 'Allow "Install unknown apps" for Zylo, then tap Update Now again.';
        return 'PERMISSION_REQUIRED';
      }
      _statusMessage = 'Tap Install to finish updating Zylo.';
      return 'STARTED';
    } on PlatformException catch (e) {
      _errorMessage = e.message ?? 'Could not open Android installer.';
      return 'ERROR';
    }
  }

  static String _normalizeVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final base = cleaned.split('+').first.split('-').first.trim();
    return RegExp(r'^\d+(\.\d+){0,2}$').hasMatch(base) ? base : '';
  }

  static int compareVersions(String a, String b) {
    final pa = _normalizeVersion(a).split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final pb = _normalizeVersion(b).split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}
