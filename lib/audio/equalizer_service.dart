import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class EqPreset {
  const EqPreset(this.name, this.gains);
  final String name;
  final List<double> gains;
}

/// 10-band Android DynamicsProcessing equalizer facade (API 28+).
/// Safely no-ops on iOS or unsupported Android devices.
class EqualizerService extends ChangeNotifier {
  EqualizerService();

  static const MethodChannel _channel = MethodChannel('zylo/equalizer');
  static const String _prefEnabled = 'zylo_eq_enabled_v1';
  static const String _prefGains = 'zylo_eq_gains_v1';
  static const String _prefPreset = 'zylo_eq_preset_v1';

  static const List<int> centerFrequenciesHz = [
    32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];

  static const List<String> frequencyLabels = [
    '32', '64', '125', '250', '500', '1k', '2k', '4k', '8k', '16k',
  ];

  static const List<EqPreset> presets = [
    EqPreset('Flat', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    EqPreset('Bass Boost', [5.5, 5.0, 3.8, 2.0, 0.5, 0, 0, 0.5, 1.0, 1.0]),
    EqPreset('Vocal Clarity', [-1.5, -1.0, 0, 1.0, 2.5, 3.8, 3.5, 2.0, 0.5, 0]),
    EqPreset('Pop Punch', [2.5, 3.0, 1.5, 0, -0.5, 0.5, 2.0, 3.0, 2.5, 2.0]),
    EqPreset('Late Night', [3.0, 2.0, 0.5, 0, -1.0, -0.5, 0.5, 1.5, 2.0, 1.5]),
    EqPreset('Electronic', [4.5, 4.0, 1.5, -1.0, -1.5, 0.5, 2.0, 3.5, 4.0, 3.5]),
    EqPreset('Rock', [3.5, 2.5, 1.0, -1.0, -1.5, 0.5, 2.5, 3.5, 3.5, 3.0]),
  ];

  bool _supported = false;
  bool _enabled = false;
  String _activePreset = 'Flat';
  List<double> _gains = List<double>.filled(10, 0.0);
  int _activeSessionId = 0;

  bool get isSupported => _supported;
  bool get enabled => _enabled;
  String get activePreset => _activePreset;
  List<double> get gains => List<double>.unmodifiable(_gains);

  double get inputHeadroomDb {
    final maxBoost = _gains.fold<double>(0.0, (m, g) => g > m ? g : m);
    return maxBoost > 0 ? -(maxBoost + 0.8) : 0.0;
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefEnabled) ?? false;
      _activePreset = prefs.getString(_prefPreset) ?? 'Flat';
      final rawGains = prefs.getString(_prefGains);
      if (rawGains != null && rawGains.isNotEmpty) {
        final decoded = jsonDecode(rawGains);
        if (decoded is List && decoded.length == 10) {
          _gains = decoded
              .map((v) => ((v as num?)?.toDouble() ?? 0.0).clamp(-8.0, 8.0))
              .toList();
        }
      }
    } catch (_) {}

    if (Platform.isAndroid) {
      try {
        _supported = await _channel.invokeMethod<bool>('isSupported') ?? false;
      } catch (_) {
        _supported = false;
      }
    }
    notifyListeners();
  }

  Future<void> attachSessionId(int? sessionId) async {
    if (!Platform.isAndroid || !_supported || sessionId == null || sessionId <= 0) {
      return;
    }
    if (sessionId == _activeSessionId && !_enabled) {
      return;
    }
    _activeSessionId = sessionId;
    if (!_enabled) {
      // Defer creating native DynamicsProcessing until user enables EQ.
      return;
    }
    try {
      await _channel.invokeMethod<bool>('attachSession', {
        'sessionId': sessionId,
        'enabled': _enabled,
        'gains': _gains,
      });
    } catch (e) {
      debugPrint('[ZyloEq] attachSession skipped: $e');
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    unawaited(_persist());
    if (!Platform.isAndroid || !_supported) return;
    try {
      if (value && _activeSessionId > 0) {
        await _channel.invokeMethod<bool>('attachSession', {
          'sessionId': _activeSessionId,
          'enabled': true,
          'gains': _gains,
        });
      } else {
        await _channel.invokeMethod<bool>('setEnabled', {'enabled': value});
      }
    } catch (e) {
      debugPrint('[ZyloEq] setEnabled skipped: $e');
    }
  }

  Future<void> setBandGain(int index, double db) async {
    if (index < 0 || index >= 10) return;
    _gains[index] = db.clamp(-8.0, 8.0);
    _activePreset = 'Custom';
    notifyListeners();
    unawaited(_persist());
    if (!Platform.isAndroid || !_supported) return;
    try {
      await _channel.invokeMethod<bool>('setGains', {'gains': _gains});
    } catch (e) {
      debugPrint('[ZyloEq] setGains skipped: $e');
    }
  }

  Future<void> applyPreset(EqPreset preset) async {
    _gains = preset.gains.map((g) => g.clamp(-8.0, 8.0)).toList();
    _activePreset = preset.name;
    notifyListeners();
    unawaited(_persist());
    if (!Platform.isAndroid || !_supported) return;
    try {
      await _channel.invokeMethod<bool>('setGains', {'gains': _gains});
    } catch (e) {
      debugPrint('[ZyloEq] applyPreset skipped: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefEnabled, _enabled);
      await prefs.setString(_prefPreset, _activePreset);
      await prefs.setString(_prefGains, jsonEncode(_gains));
    } catch (_) {}
  }
}
