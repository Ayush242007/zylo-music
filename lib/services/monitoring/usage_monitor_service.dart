import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../models/audio_quality_settings.dart';
import '../../models/track.dart';
import '../storage/local_storage_service.dart';
import '../stream_resolver/audio_source_resolver.dart';

/// Live personal-use device monitoring and admin block service backed by our
/// deployed Google Cloud Run + Firestore Enterprise API.
///
/// Security & Privacy:
/// - **Zero hardcoded admin password** inside the app: admin password is verified
///   server-side against a salted `scrypt` hash in Firestore.
/// - Normal listeners require **no sign-in** — every installation automatically
///   reports a random installation UUID (stored in `flutter_secure_storage`),
///   device model/OS, and active track title/quality (never IMEI/contacts/phone).
/// - Only an admin with the password receives a short-lived signed session token
///   (stored in secure storage) to watch live devices and block/cap any device.
class UsageMonitorService extends ChangeNotifier {
  UsageMonitorService({required this._storage});

  static const String _defaultMonitorUrl =
      'https://zylo-monitor-127194092598.asia-southeast1.run.app';
  static const String _monitorUrlOverride =
      String.fromEnvironment('ZYLO_MONITOR_URL');

  static const String _installIdKey = 'zylo_installation_id_v1';
  static const String _adminTokenKey = 'zylo_admin_session_token_v1';
  static const String _pendingQueueCacheKey = 'zylo_pending_monitor_events_v1';

  final LocalStorageService _storage;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  final http.Client _client = http.Client();

  bool _initialized = false;
  String _installationId = '';
  String _deviceModel = 'Android Device';
  String _osVersion = '';
  String _accountStatus = 'active';
  QualityTier? _maxQualityOverride;
  String? _lockMessage;
  String? _adminToken;
  bool _flushing = false;

  void Function(QualityTier? cap)? onQualityCapChanged;
  void Function(String? lockReason)? onLockStateChanged;

  String get apiBaseUrl {
    final override = _monitorUrlOverride.trim();
    final url = override.isNotEmpty ? override : _defaultMonitorUrl;
    return url.replaceAll(RegExp(r'/+$'), '');
  }

  bool get isConfigured => apiBaseUrl.isNotEmpty;
  bool get hasAdminSession => _adminToken != null && _adminToken!.isNotEmpty;
  String get installationId => _installationId;
  String get accountStatus => _accountStatus;
  QualityTier? get maxQualityOverride => _maxQualityOverride;
  String? get lockMessage => _lockMessage;
  bool get isAccessPaused =>
      _accountStatus == 'suspended' || _accountStatus == 'revoked';

  // Legacy compatibility getters kept harmlessly for any callers.
  bool get isSupabaseReady => false;
  bool get isSignedIn => false;
  String? get userEmail => null;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _installationId = await _loadOrCreateInstallationId();
    _adminToken = await _secureStorage.read(
      key: _adminTokenKey,
      aOptions: const AndroidOptions(),
    );
    await _loadSafeDeviceInfo();
    notifyListeners();

    // Immediately register device & check if admin blocked it.
    unawaited(logEvent(eventType: 'app_open'));
    unawaited(flushQueue());
  }

  Future<String> _loadOrCreateInstallationId() async {
    final existing = await _secureStorage.read(
      key: _installIdKey,
      aOptions: const AndroidOptions(),
    );
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await _secureStorage.write(
      key: _installIdKey,
      value: created,
      aOptions: const AndroidOptions(),
    );
    return created;
  }

  Future<void> _loadSafeDeviceInfo() async {
    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        _deviceModel = '${info.manufacturer} ${info.model}'.trim();
        _osVersion = 'Android ${info.version.release}';
      } else if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        _deviceModel = info.utsname.machine;
        _osVersion = 'iOS ${info.systemVersion}';
      } else if (Platform.isMacOS) {
        final info = await _deviceInfo.macOsInfo;
        _deviceModel = info.model;
        _osVersion = 'macOS ${info.osRelease}';
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Public Device Heartbeat (No User Login Required)
  // ---------------------------------------------------------------------------

  void logPlaybackEvent(
    String eventType,
    Track track,
    ResolvedAudioStream? stream,
  ) {
    unawaited(
      logEvent(
        eventType: eventType,
        track: track,
        qualityTier: (stream != null && stream.bitrateKbps <= 128)
            ? 'data_saver'
            : 'high_quality',
        source: stream?.sourceLabel ?? 'auto',
        isOffline: stream?.isOffline ?? false,
      ),
    );
  }

  Future<void> logEvent({
    required String eventType,
    Track? track,
    String qualityTier = 'high_quality',
    String source = 'auto',
    bool isOffline = false,
  }) async {
    if (_installationId.isEmpty) {
      _installationId = await _loadOrCreateInstallationId();
    }

    final payload = <String, dynamic>{
      'installation_id': _installationId,
      'device_model': _deviceModel,
      'os_version': _osVersion,
      'app_version': AppConstants.appVersion,
      'event_type': eventType,
      'track_id': track?.id ?? '',
      'track_title': track?.title ?? '',
      'artist': track?.artist ?? '',
      'quality_tier': qualityTier,
      'source': source,
      'is_offline': isOffline,
    };

    try {
      final resp = await _client
          .post(
            Uri.parse('$apiBaseUrl/api/heartbeat'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = jsonDecode(resp.body);
        _applyServerResponse(data);
        unawaited(flushQueue());
      } else {
        await _enqueueOfflineEvent(payload);
      }
    } catch (_) {
      await _enqueueOfflineEvent(payload);
    }
  }

  /// Actively re-checks block status (used on "Check Again" button on blocked screen).
  Future<void> refreshDeviceStatus() => logEvent(eventType: 'app_open');

  void _applyServerResponse(dynamic data) {
    if (data is! Map) return;
    final blocked = data['blocked'] == true;
    final status =
        blocked ? 'suspended' : (data['status'] ?? 'active').toString();
    final capKey = data['max_quality_override']?.toString();
    final message =
        data['block_reason']?.toString() ?? data['message']?.toString();

    final nextCap = capKey != null && capKey.isNotEmpty
        ? QualityTier.fromKey(capKey)
        : null;

    var changed = false;
    if (status != _accountStatus) {
      _accountStatus = status;
      changed = true;
    }
    if (nextCap != _maxQualityOverride) {
      _maxQualityOverride = nextCap;
      onQualityCapChanged?.call(nextCap);
      changed = true;
    }

    final pauseReason = (status == 'suspended' || status == 'revoked')
        ? (message ?? 'This device has been blocked by Admin.')
        : null;
    if (pauseReason != _lockMessage) {
      _lockMessage = pauseReason;
      onLockStateChanged?.call(pauseReason);
      changed = true;
    }

    if (changed) notifyListeners();
  }

  Future<void> _enqueueOfflineEvent(Map<String, dynamic> event) async {
    final existing = await _storage.getJsonCache(_pendingQueueCacheKey);
    final list = existing is List
        ? existing.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    list.add(event);
    if (list.length > 200) {
      list.removeRange(0, list.length - 200);
    }
    await _storage.setJsonCache(
      _pendingQueueCacheKey,
      list,
      const Duration(days: 30),
    );
  }

  Future<void> flushQueue() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final raw = await _storage.getJsonCache(_pendingQueueCacheKey);
      if (raw is! List || raw.isEmpty) return;
      final remaining = <Map<String, dynamic>>[];
      for (final item in raw.whereType<Map<String, dynamic>>()) {
        try {
          final resp = await _client
              .post(
                Uri.parse('$apiBaseUrl/api/heartbeat'),
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode(item),
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode >= 200 && resp.statusCode < 300) {
            _applyServerResponse(jsonDecode(resp.body));
          } else {
            remaining.add(item);
          }
        } catch (_) {
          remaining.add(item);
          break; // Stop draining on offline error.
        }
      }
      await _storage.setJsonCache(
        _pendingQueueCacheKey,
        remaining,
        const Duration(days: 30),
      );
    } finally {
      _flushing = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Admin Password Unlock & Device Control Endpoints
  // ---------------------------------------------------------------------------

  Map<String, String> get _adminHeaders => {
        'Content-Type': 'application/json',
        if (_adminToken != null && _adminToken!.isNotEmpty)
          'Authorization': 'Bearer $_adminToken',
      };

  Future<String?> adminLogin(String password) async {
    try {
      final resp = await _client
          .post(
            Uri.parse('$apiBaseUrl/api/admin/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'password': password}),
          )
          .timeout(const Duration(seconds: 10));
      final data = jsonDecode(resp.body);
      if (resp.statusCode == 200 && data is Map && data['token'] != null) {
        _adminToken = data['token'].toString();
        await _secureStorage.write(
          key: _adminTokenKey,
          value: _adminToken,
          aOptions: const AndroidOptions(),
        );
        notifyListeners();
        return null;
      }
      return (data is Map ? data['error']?.toString() : null) ??
          'Incorrect admin password.';
    } catch (_) {
      return 'Could not reach monitor server. Check your internet.';
    }
  }

  Future<void> adminLogout() async {
    _adminToken = null;
    await _secureStorage.delete(
      key: _adminTokenKey,
      aOptions: const AndroidOptions(),
    );
    notifyListeners();
  }

  Future<Map<String, dynamic>> fetchAdminDevices() async {
    final resp = await _client
        .get(
          Uri.parse('$apiBaseUrl/api/admin/devices'),
          headers: _adminHeaders,
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await adminLogout();
      throw StateError('Admin session expired. Enter password again.');
    }
    if (resp.statusCode != 200) {
      throw StateError('Failed to load devices (HTTP ${resp.statusCode}).');
    }
    return (jsonDecode(resp.body) as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> fetchAdminAlerts() async {
    final resp = await _client
        .get(
          Uri.parse('$apiBaseUrl/api/admin/alerts'),
          headers: _adminHeaders,
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await adminLogout();
      throw StateError('Admin session expired. Enter password again.');
    }
    if (resp.statusCode != 200) {
      throw StateError('Failed to load alerts (HTTP ${resp.statusCode}).');
    }
    return (jsonDecode(resp.body) as Map).cast<String, dynamic>();
  }

  Future<void> setDeviceBlocked(
    String installationId, {
    required bool blocked,
    String? reason,
  }) async {
    final resp = await _client
        .post(
          Uri.parse(
            '$apiBaseUrl/api/admin/devices/${Uri.encodeComponent(installationId)}/block',
          ),
          headers: _adminHeaders,
          body: jsonEncode({
            'blocked': blocked,
            if (reason != null && reason.isNotEmpty) 'reason': reason,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await adminLogout();
      throw StateError('Admin session expired.');
    }
    if (resp.statusCode != 200) {
      throw StateError('Could not update block status.');
    }
    // If admin blocked/unblocked THIS device, reflect immediately.
    if (installationId == _installationId) {
      unawaited(refreshDeviceStatus());
    }
  }

  Future<void> setDeviceQualityCap(String installationId, String? cap) async {
    final resp = await _client
        .post(
          Uri.parse(
            '$apiBaseUrl/api/admin/devices/${Uri.encodeComponent(installationId)}/cap',
          ),
          headers: _adminHeaders,
          body: jsonEncode({'max_quality_override': cap}),
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await adminLogout();
      throw StateError('Admin session expired.');
    }
    if (resp.statusCode != 200) {
      throw StateError('Could not update quality cap.');
    }
    if (installationId == _installationId) {
      unawaited(refreshDeviceStatus());
    }
  }

  Future<void> deleteAdminDevice(String installationId) async {
    final resp = await _client
        .delete(
          Uri.parse(
            '$apiBaseUrl/api/admin/devices/${Uri.encodeComponent(installationId)}',
          ),
          headers: _adminHeaders,
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await adminLogout();
      throw StateError('Admin session expired.');
    }
  }

  Future<void> resolveAdminAlert(String alertId) async {
    await _client
        .post(
          Uri.parse(
            '$apiBaseUrl/api/admin/alerts/${Uri.encodeComponent(alertId)}/resolve',
          ),
          headers: _adminHeaders,
        )
        .timeout(const Duration(seconds: 10));
  }

  Future<String?> changeAdminPassword(String newPassword) async {
    final trimmed = newPassword.trim();
    if (trimmed.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    try {
      final resp = await _client
          .post(
            Uri.parse('$apiBaseUrl/api/admin/password'),
            headers: _adminHeaders,
            body: jsonEncode({'new_password': trimmed}),
          )
          .timeout(const Duration(seconds: 10));
      final data = jsonDecode(resp.body);
      if (resp.statusCode == 200 && data is Map && data['token'] != null) {
        _adminToken = data['token'].toString();
        await _secureStorage.write(
          key: _adminTokenKey,
          value: _adminToken,
          aOptions: const AndroidOptions(),
        );
        notifyListeners();
        return null;
      }
      return (data is Map ? data['error']?.toString() : null) ??
          'Failed to change password.';
    } catch (_) {
      return 'Network error while updating password.';
    }
  }

  Future<void> signOut() async => refreshDeviceStatus();
}
