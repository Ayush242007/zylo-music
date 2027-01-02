import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../audio/equalizer_service.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';
import '../../models/audio_quality_settings.dart';
import '../../services/monitoring/usage_monitor_service.dart';
import '../../services/offline/offline_vault_service.dart';
import '../../services/update/ota_update_service.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/update_dialog.dart';
import 'admin_monitor_screen.dart';
import 'downloads_screen.dart';
import 'equalizer_screen.dart';
import 'playlist_import_export_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isTestingStream = false;
  String? _diagnosticResult;

  Future<void> _updateQuality(AudioQualitySettings next) async {
    final lib = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    await lib.updateQualitySettings(next);
    player.updateQualitySettings(next);
  }

  Future<void> _toggleSmartAutoplay(bool value) async {
    final lib = context.read<LibraryController>();
    final player = context.read<PlayerController>();
    await lib.updateSettings(lib.settings.copyWith(smartAutoplay: value));
    player.setAutoplayEnabled(value);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryController>();
    final vault = context.watch<OfflineVaultService>();
    final monitor = context.watch<UsageMonitorService>();
    final eq = context.watch<EqualizerService>();
    final settings = lib.settings;
    final q = lib.qualitySettings;
    final vaultMb = (vault.totalStorageBytes / (1024 * 1024)).toStringAsFixed(1);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Admin Device Monitor',
            icon: Icon(
              monitor.hasAdminSession
                  ? Icons.admin_panel_settings_rounded
                  : Icons.shield_outlined,
              color: monitor.hasAdminSession
                  ? const Color(0xFF7CE8A6)
                  : Colors.white70,
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AdminMonitorScreen(),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          // 1. Two-Tier Audio Quality (Settings Only)
          const _SectionHeader('Audio Quality'),
          _SettingsCard(
            children: [
              if (q.serverQualityCap != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.amber.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'Admin quality cap active: ${q.serverQualityCap!.label}',
                      style: const TextStyle(
                        color: Color(0xFFFFD180),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              SegmentedButton<QualityTier>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return PulseTheme.accent;
                    }
                    return PulseTheme.surfaceHighlight;
                  }),
                  foregroundColor: WidgetStateProperty.all(Colors.white),
                ),
                segments: const [
                  ButtonSegment(
                    value: QualityTier.highQuality,
                    label: Text('High Quality'),
                  ),
                  ButtonSegment(
                    value: QualityTier.dataSaver,
                    label: Text('Data Saver'),
                  ),
                ],
                selected: {q.streamingQuality},
                onSelectionChanged: (sel) => _updateQuality(
                  q.copyWith(streamingQuality: sel.first),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                q.streamingQuality.subtitle,
                style: const TextStyle(
                  color: PulseTheme.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.graphic_eq_rounded,
                  color: eq.enabled ? PulseTheme.accent : PulseTheme.accentSoft,
                ),
                title: const Text(
                  'Equalizer (10-Band)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  eq.enabled
                      ? '${eq.activePreset} • Limiter ON'
                      : 'Bypassed • Android 9+ DynamicsProcessing',
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const EqualizerScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.lock_rounded,
                  color: Color(0xFF7CE8A6),
                ),
                title: const Text(
                  'Offline Encrypted Vault',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${vault.downloads.length} tracks • $vaultMb MB encrypted',
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DownloadsScreen(),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // 2. Playlists Import / Export
          const _SectionHeader('Playlists'),
          _SettingsCard(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.import_export_rounded,
                  color: PulseTheme.accentSoft,
                ),
                title: const Text(
                  'Playlists Import / Export',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Import .xlsx, .csv, Apple Music .xml/.txt, .m3u8, .json or public playlist links; export backups.',
                  style: TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PlaylistImportExportScreen(),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // 3. Playback Transitions & AI AutoMix
          const _SectionHeader('Playback Transitions'),
          _SettingsCard(
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: TransitionMode.values.map((mode) {
                  final selected = q.transitionMode == mode;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(
                      mode.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : Colors.white70,
                      ),
                    ),
                    backgroundColor: PulseTheme.surfaceHighlight,
                    selectedColor: PulseTheme.accent,
                    onSelected: (_) => _updateQuality(
                      q.copyWith(transitionMode: mode),
                    ),
                  );
                }).toList(),
              ),
              if (q.transitionMode == TransitionMode.simpleCrossfade) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Crossfade Duration',
                      style: TextStyle(
                        color: PulseTheme.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      '${q.crossfadeDurationSeconds} s',
                      style: const TextStyle(
                        color: PulseTheme.accentSoft,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: PulseTheme.accent,
                    thumbColor: Colors.white,
                    inactiveTrackColor: PulseTheme.surfaceHighlight,
                  ),
                  child: Slider(
                    min: 1,
                    max: 12,
                    divisions: 11,
                    value: q.crossfadeDurationSeconds.toDouble(),
                    onChanged: (val) => _updateQuality(
                      q.copyWith(crossfadeDurationSeconds: val.round()),
                    ),
                  ),
                ),
              ],
              if (q.transitionMode == TransitionMode.aiAutoMix) ...[
                const SizedBox(height: 14),
                const Text(
                  'AutoMix Intensity',
                  style: TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<AutoMixIntensity>(
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return PulseTheme.accent;
                      }
                      return PulseTheme.surfaceHighlight;
                    }),
                    foregroundColor: WidgetStateProperty.all(Colors.white),
                  ),
                  segments: AutoMixIntensity.values
                      .map((i) => ButtonSegment(value: i, label: Text(i.label)))
                      .toList(),
                  selected: {q.autoMixIntensity},
                  onSelectionChanged: (sel) => _updateQuality(
                    q.copyWith(autoMixIntensity: sel.first),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: PulseTheme.accent,
                  title: const Text(
                    'Beat Sync',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Gently nudge tempo (±4%) when BPMs are within ±6 BPM during the overlap window.',
                    style: TextStyle(
                      color: PulseTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  value: q.beatSyncEnabled,
                  onChanged: (val) => _updateQuality(
                    q.copyWith(beatSyncEnabled: val),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: PulseTheme.accent,
                  title: const Text(
                    'EQ Handoff',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Swap low-end bass emphasis smoothly on Android so kick drums never clash.',
                    style: TextStyle(
                      color: PulseTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  value: q.eqHandoffEnabled,
                  onChanged: (val) => _updateQuality(
                    q.copyWith(eqHandoffEnabled: val),
                  ),
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: PulseTheme.accent,
                title: const Text(
                  'Smart Infinite Autoplay',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Automatically queues similar songs based on your listening history.',
                  style: TextStyle(color: PulseTheme.textSecondary, fontSize: 12.5),
                ),
                value: settings.smartAutoplay,
                onChanged: _toggleSmartAutoplay,
              ),
            ],
          ),

          const SizedBox(height: 24),

          // 4. Admin Device Monitor (password-protected)
          const _SectionHeader('Admin Device Monitor'),
          _SettingsCard(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  monitor.hasAdminSession
                      ? Icons.admin_panel_settings_rounded
                      : Icons.shield_outlined,
                  color: monitor.hasAdminSession
                      ? const Color(0xFF7CE8A6)
                      : PulseTheme.accentSoft,
                  size: 26,
                ),
                title: const Text(
                  'Live Device Monitor & Blocker',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  monitor.hasAdminSession
                      ? 'Unlocked • Tap to watch running devices & block'
                      : 'Admin password required • Anyone else can just listen normally',
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: PulseTheme.textTertiary,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AdminMonitorScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Text(
                'Connected to live monitor • Device ID: ${monitor.installationId.length > 8 ? monitor.installationId.substring(0, 8) : monitor.installationId}',
                style: const TextStyle(
                  color: PulseTheme.textTertiary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // 5. Storage & Diagnostics
          const _SectionHeader('Storage & Diagnostics'),
          _SettingsCard(
            children: [
              Builder(
                builder: (context) {
                  final player = context.watch<PlayerController>();
                  final readyCount = player.preloadedTrackIds.length;
                  final loadingCount = player.preloadingTrackIds.length;
                  final mb = (player.preloadTotalBytes / (1024 * 1024))
                      .toStringAsFixed(1);
                  final status = !settings.preloadNextSongs
                      ? 'Off • Songs load when tapped'
                      : loadingCount > 0
                          ? 'Preloading upcoming song… • $mb MB used'
                          : readyCount > 0
                              ? '$readyCount ready in memory • $mb MB (max 48 MB)'
                              : 'Ready • Preloads next 2 songs automatically';
                  return SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: PulseTheme.accent,
                    secondary: const Icon(
                      Icons.bolt_rounded,
                      color: Color(0xFF7CE8A6),
                    ),
                    title: const Text(
                      'Preload Next 2 Songs',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      status,
                      style: const TextStyle(
                        color: PulseTheme.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    value: settings.preloadNextSongs,
                    onChanged: (val) async {
                      await lib.updateSettings(
                        lib.settings.copyWith(preloadNextSongs: val),
                      );
                      await player.setPreloadEnabled(val);
                    },
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _isTestingStream
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: PulseTheme.accentSoft,
                        ),
                      )
                    : const Icon(
                        Icons.network_check_rounded,
                        color: PulseTheme.accentSoft,
                      ),
                title: const Text(
                  'Test Audio Connection',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _diagnosticResult ??
                      'Verifies automatic audio playback connectivity on this network.',
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                onTap: _isTestingStream
                    ? null
                    : () async {
                        setState(() {
                          _isTestingStream = true;
                          _diagnosticResult = 'Checking connection…';
                        });
                        final res = await lib.runStreamDiagnostics();
                        if (mounted) {
                          setState(() {
                            _isTestingStream = false;
                            _diagnosticResult = res;
                          });
                        }
                      },
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.cleaning_services_rounded,
                  color: PulseTheme.accentSoft,
                ),
                title: const Text(
                  'Clear Cached Metadata & Lyrics',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Clears cached searches, lyrics & preload memory. Liked songs, playlists & Offline Vault stay safe.',
                  style: TextStyle(color: PulseTheme.textSecondary, fontSize: 12.5),
                ),
                onTap: () async {
                  await lib.clearAllCaches();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Caches cleared')),
                    );
                  }
                },
              ),
            ],
          ),

          const SizedBox(height: 22),
          const _SectionHeader('App Updates'),
          Builder(
            builder: (context) {
              final ota = context.watch<OtaUpdateService>();
              return _SettingsCard(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      ota.hasUpdate
                          ? Icons.system_update_rounded
                          : Icons.verified_rounded,
                      color: ota.hasUpdate
                          ? PulseTheme.accent
                          : const Color(0xFF7CE8A6),
                    ),
                    title: Text(
                      ota.hasUpdate
                          ? 'Update Ready: v${ota.availableUpdate!.version}'
                          : 'Check for Updates',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      ota.isChecking
                          ? 'Checking GitHub Releases…'
                          : (ota.errorMessage ??
                              ota.statusMessage ??
                              (Platform.isIOS
                                  ? 'Installed: v${ota.currentVersion} • Checks GitHub for newer .ipa'
                                  : Platform.isMacOS
                                      ? 'Installed: v${ota.currentVersion} • Checks GitHub for newer .dmg'
                                      : 'Installed: v${ota.currentVersion} • Updates install inside Zylo')),
                      style: TextStyle(
                        color: ota.errorMessage != null
                            ? const Color(0xFFFF8A82)
                            : PulseTheme.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    trailing: ota.isChecking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: PulseTheme.accent,
                            ),
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: ota.isChecking
                        ? null
                        : () async {
                            final found = await ota.checkForUpdates(manual: true);
                            if (found != null && context.mounted) {
                              await showUpdateSheet(context, found);
                            } else if (context.mounted &&
                                ota.statusMessage != null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(ota.statusMessage!)),
                              );
                            }
                          },
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 28),
          const Center(
            child: Text(
              '${AppConstants.appName} Personal Player • v${AppConstants.appVersion}\n'
              'signed by ${AppConstants.creatorSignature}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: PulseTheme.textTertiary,
                fontSize: 12,
                height: 1.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: PulseTheme.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PulseTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PulseTheme.hairline, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
