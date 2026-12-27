import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';
import '../../services/monitoring/usage_monitor_service.dart';

/// In-app Admin Device Monitor protected by a server-verified admin password
/// (salted scrypt hash stored on the backend — never hardcoded in the APK).
class AdminMonitorScreen extends StatefulWidget {
  const AdminMonitorScreen({super.key});

  @override
  State<AdminMonitorScreen> createState() => _AdminMonitorScreenState();
}

class _AdminMonitorScreenState extends State<AdminMonitorScreen> {
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _isBusy = false;
  bool _showAlerts = false;
  String? _error;
  Timer? _autoRefreshTimer;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _devices = const [];
  List<Map<String, dynamic>> _alerts = const [];

  @override
  void initState() {
    super.initState();
    final monitor = context.read<UsageMonitorService>();
    if (monitor.hasAdminSession) {
      unawaited(_loadAll());
      _startAutoRefresh();
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        if (mounted && context.read<UsageMonitorService>().hasAdminSession) {
          unawaited(_loadAll(silent: true));
        }
      },
    );
  }

  Future<void> _unlock() async {
    final pw = _passwordCtrl.text.trim();
    if (pw.isEmpty) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final monitor = context.read<UsageMonitorService>();
    final err = await monitor.adminLogin(pw);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isBusy = false;
        _error = err;
      });
      return;
    }
    _passwordCtrl.clear();
    setState(() => _isBusy = false);
    await _loadAll();
    _startAutoRefresh();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isBusy = true);
    final monitor = context.read<UsageMonitorService>();
    try {
      final results = await Future.wait([
        monitor.fetchAdminDevices(),
        monitor.fetchAdminAlerts(),
      ]);
      if (!mounted) return;
      final devicesResp = results[0];
      final alertsResp = results[1];
      setState(() {
        _summary =
            (devicesResp['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
        _devices = ((devicesResp['devices'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList();
        _alerts = ((alertsResp['alerts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList();
        _error = null;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _error = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _confirmToggleBlock(Map<String, dynamic> device) async {
    final id = (device['installation_id'] ?? '').toString();
    final model = (device['device_model'] ?? 'Device').toString();
    final currentlyBlocked = device['blocked'] == true;
    final reasonCtrl = TextEditingController(
      text: currentlyBlocked
          ? ''
          : 'This device has been blocked by Admin — Contact ${AppConstants.creatorSignature}',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PulseTheme.surfaceElevated,
        title: Text(currentlyBlocked ? 'Unblock $model?' : 'Block $model?'),
        content: currentlyBlocked
            ? const Text(
                'This device will immediately be allowed to stream music again.',
              )
            : TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Message shown on blocked device',
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  currentlyBlocked ? const Color(0xFF30D158) : PulseTheme.accent,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(currentlyBlocked ? 'Unblock' : 'Block Device'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final monitor = context.read<UsageMonitorService>();
    try {
      await monitor.setDeviceBlocked(
        id,
        blocked: !currentlyBlocked,
        reason: reasonCtrl.text.trim(),
      );
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e')),
        );
      }
    }
  }

  Future<void> _setQualityCap(String id, String? cap) async {
    final monitor = context.read<UsageMonitorService>();
    try {
      await monitor.setDeviceQualityCap(id, cap);
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e')),
        );
      }
    }
  }

  Future<void> _deleteDevice(String id, String model) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PulseTheme.surfaceElevated,
        title: Text('Remove $model?'),
        content: const Text(
          'Removes this device from the monitor list. If it opens Zylo again, it will re-register automatically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PulseTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<UsageMonitorService>().deleteAdminDevice(id);
    await _loadAll();
  }

  Future<void> _showChangePasswordDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PulseTheme.surfaceElevated,
        title: const Text('Change Admin Password'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New password (min 6 chars)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PulseTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final err =
        await context.read<UsageMonitorService>().changeAdminPassword(ctrl.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err ?? 'Admin password updated! All older sessions locked.'),
      ),
    );
  }

  String _formatAgo(num? ms) {
    if (ms == null || ms <= 0) return 'never';
    final diffSec =
        ((DateTime.now().millisecondsSinceEpoch - ms.toInt()) / 1000).round();
    if (diffSec < 10) return 'just now';
    if (diffSec < 60) return '${diffSec}s ago';
    if (diffSec < 3600) return '${(diffSec / 60).round()}m ago';
    if (diffSec < 86400) return '${(diffSec / 3600).round()}h ago';
    return '${(diffSec / 86400).round()}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final monitor = context.watch<UsageMonitorService>();

    if (!monitor.hasAdminSession) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin Device Monitor')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: PulseTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: PulseTheme.glassBorder, width: 0.8),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.admin_panel_settings_rounded,
                      size: 48,
                      color: PulseTheme.accent,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Admin Access Only',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Enter your admin password to watch all running devices live and block/control any device.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: PulseTheme.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _passwordCtrl,
                      obscureText: true,
                      onSubmitted: (_) => _unlock(),
                      decoration: const InputDecoration(
                        labelText: 'Admin Password',
                        prefixIcon: Icon(Icons.lock_outline_rounded),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFF6B81),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: PulseTheme.accent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isBusy ? null : _unlock,
                      child: _isBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Unlock Monitor',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '${AppConstants.appName} • signed by ${AppConstants.creatorSignature}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: PulseTheme.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final liveNow = _summary['live_now'] ?? 0;
    final playingNow = _summary['playing_now'] ?? 0;
    final totalDevices = _summary['total_devices'] ?? _devices.length;
    final blockedCount = _summary['blocked_count'] ?? 0;
    final openAlerts = _summary['open_alerts'] ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Live Device Monitor',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadAll,
          ),
          IconButton(
            tooltip: 'Change Admin Password',
            icon: const Icon(Icons.password_rounded),
            onPressed: _showChangePasswordDialog,
          ),
          IconButton(
            tooltip: 'Lock Admin Panel',
            icon: const Icon(Icons.lock_rounded),
            onPressed: () {
              _autoRefreshTimer?.cancel();
              monitor.adminLogout();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: PulseTheme.accent,
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            // Summary grid
            Row(
              children: [
                _StatChip(
                  label: 'Live',
                  value: '$liveNow',
                  color: const Color(0xFF30D158),
                ),
                const SizedBox(width: 8),
                _StatChip(
                  label: 'Playing',
                  value: '$playingNow',
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                _StatChip(
                  label: 'Total',
                  value: '$totalDevices',
                  color: PulseTheme.textSecondary,
                ),
                const SizedBox(width: 8),
                _StatChip(
                  label: 'Blocked',
                  value: '$blockedCount',
                  color: PulseTheme.accent,
                ),
              ],
            ),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return PulseTheme.accent;
                  }
                  return PulseTheme.surfaceElevated;
                }),
                foregroundColor: WidgetStateProperty.all(Colors.white),
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text('Devices ($totalDevices)'),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('Alerts ($openAlerts)'),
                ),
              ],
              selected: {_showAlerts},
              onSelectionChanged: (sel) =>
                  setState(() => _showAlerts = sel.first),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF6B81), fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 14),
            if (!_showAlerts) ...[
              if (_devices.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'No devices registered yet. Open Zylo on any phone to watch it appear here live.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: PulseTheme.textSecondary),
                    ),
                  ),
                )
              else
                ..._devices.map(_buildDeviceCard),
            ] else ...[
              if (_alerts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'No commercial-use alerts triggered.',
                      style: TextStyle(color: PulseTheme.textSecondary),
                    ),
                  ),
                )
              else
                ..._alerts.map(_buildAlertCard),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceCard(Map<String, dynamic> d) {
    final id = (d['installation_id'] ?? '').toString();
    final model = (d['device_model'] ?? 'Android Device').toString();
    final os = (d['os_version'] ?? '').toString();
    final blocked = d['blocked'] == true;
    final isLive = d['is_live'] == true;
    final isPlaying = d['is_playing'] == true;
    final track = (d['current_track'] ?? '').toString();
    final artist = (d['current_artist'] ?? '').toString();
    final quality = (d['quality_tier'] ?? '').toString();
    final cap = d['max_quality_override']?.toString();
    final risk = (d['risk_score'] ?? 'Normal').toString();
    final todayMin = d['today_minutes'] ?? 0;
    final todayDl = d['today_downloads'] ?? 0;
    final lastSeen = d['last_seen_ms'] as num?;
    final shortId = id.length > 8 ? id.substring(0, 8) : id;

    final dotColor = blocked
        ? PulseTheme.accent
        : (isLive ? const Color(0xFF30D158) : Colors.white30);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PulseTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: blocked
              ? PulseTheme.accent.withValues(alpha: 0.45)
              : (isLive
                  ? const Color(0xFF30D158).withValues(alpha: 0.35)
                  : PulseTheme.hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: blocked
                      ? PulseTheme.accent.withValues(alpha: 0.22)
                      : (risk == 'Normal'
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.amber.withValues(alpha: 0.2)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  blocked ? 'BLOCKED' : (isLive ? 'LIVE' : risk),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: blocked
                        ? const Color(0xFFFF8A9A)
                        : (isLive ? const Color(0xFF7CE8A6) : Colors.white70),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            track.isNotEmpty
                ? '${isPlaying ? "Playing" : "Last"}: $track${artist.isNotEmpty ? " — $artist" : ""}${quality.isNotEmpty ? " • $quality" : ""}'
                : 'Idle • no active track yet',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          const SizedBox(height: 3),
          Text(
            '$os • $todayMin min today • $todayDl dl • ${_formatAgo(lastSeen)} • #$shortId',
            style: const TextStyle(
              color: PulseTheme.textSecondary,
              fontSize: 11.5,
            ),
          ),
          if (cap != null && cap.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Quality Cap: $cap',
              style: const TextStyle(
                color: Color(0xFFFFD180),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor:
                        blocked ? const Color(0xFF7CE8A6) : const Color(0xFFFF6B81),
                    side: BorderSide(
                      color: blocked
                          ? const Color(0xFF7CE8A6).withValues(alpha: 0.4)
                          : PulseTheme.accent.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: Icon(
                    blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                    size: 16,
                  ),
                  label: Text(blocked ? 'Unblock' : 'Block'),
                  onPressed: () => _confirmToggleBlock(d),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Quality Cap',
                color: PulseTheme.surfaceElevated,
                onSelected: (val) => _setQualityCap(id, val == 'none' ? null : val),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'none', child: Text('No Cap')),
                  PopupMenuItem(value: 'data_saver', child: Text('Cap: Data Saver')),
                  PopupMenuItem(value: 'high_quality', child: Text('Cap: High Quality')),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: PulseTheme.glassBorder),
                  ),
                  child: const Icon(Icons.speed_rounded, size: 18),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Remove device',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: Colors.white54,
                ),
                onPressed: () => _deleteDevice(id, model),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlertCard(Map<String, dynamic> a) {
    final id = (a['id'] ?? '').toString();
    final resolved = a['resolved'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PulseTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PulseTheme.hairline),
      ),
      child: Row(
        children: [
          Icon(
            resolved ? Icons.check_circle_outline : Icons.warning_amber_rounded,
            color: resolved ? const Color(0xFF7CE8A6) : Colors.amber,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (a['device_model'] ?? 'Device').toString(),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  (a['reason'] ?? '').toString(),
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          if (!resolved)
            TextButton(
              onPressed: () async {
                await context.read<UsageMonitorService>().resolveAdminAlert(id);
                await _loadAll();
              },
              child: const Text('Clear'),
            ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: PulseTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PulseTheme.hairline),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: PulseTheme.textSecondary,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
