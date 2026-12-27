import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../services/offline/offline_vault_service.dart';
import '../../services/stream_resolver/audio_source_resolver.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_art.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final vault = context.watch<OfflineVaultService>();
    final lib = context.watch<LibraryController>();
    final player = context.read<PlayerController>();
    final resolver = context.read<AudioSourceResolver>();
    final downloads = vault.downloads;
    final tasks = vault.activeTasks;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Offline Vault',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (downloads.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Clear All Downloads?'),
                    content: const Text(
                      'All encrypted offline tracks inside Zylo\'s private vault will be deleted.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFFF453A),
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Clear All'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await vault.clearAllDownloads();
                }
              },
              child: const Text(
                'Clear All',
                style: TextStyle(color: Color(0xFFFF453A)),
              ),
            ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          // Vault storage & Wi-Fi toggle summary
          Container(
            margin: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: PulseTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: PulseTheme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.lock_rounded,
                      color: PulseTheme.accentSoft,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${downloads.length} encrypted tracks • ${_formatBytes(vault.totalStorageBytes)}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'AES-256-CTR encrypted in app-private storage (.pulse). Only playable inside Zylo.',
                  style: TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                const Divider(height: 20),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: PulseTheme.accent,
                  title: const Text(
                    'Download on Wi-Fi Only',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  value: lib.qualitySettings.wifiOnlyDownloads,
                  onChanged: (value) async {
                    final next = lib.qualitySettings.copyWith(
                      wifiOnlyDownloads: value,
                    );
                    await lib.updateQualitySettings(next);
                    player.updateQualitySettings(next);
                  },
                ),
              ],
            ),
          ),

          if (tasks.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                'ACTIVE & FAILED',
                style: TextStyle(
                  color: PulseTheme.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            ...tasks.map((task) {
              final failed = task.status == 'failed';
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: AlbumArt(
                  url: task.track.highResArtworkUrl,
                  size: 48,
                  borderRadius: 9,
                ),
                title: Text(
                  task.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: failed
                    ? Text(
                        task.errorMessage ?? 'Download failed',
                        style: const TextStyle(
                          color: Color(0xFFFF8A80),
                          fontSize: 12,
                        ),
                      )
                    : LinearProgressIndicator(
                        value: task.progress > 0 ? task.progress : null,
                        color: PulseTheme.accent,
                        backgroundColor: Colors.white12,
                      ),
                trailing: failed
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded),
                            onPressed: () => vault.downloadTrack(
                              task.track,
                              resolver: resolver,
                              qualitySettings: lib.qualitySettings,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () =>
                                vault.dismissFailedTask(task.track.id),
                          ),
                        ],
                      )
                    : IconButton(
                        icon: const Icon(Icons.cancel_outlined),
                        onPressed: () => vault.cancelDownload(task.track.id),
                      ),
              );
            }),
            const Divider(height: 20),
          ],

          if (downloads.isEmpty && tasks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64, horizontal: 32),
              child: Center(
                child: Text(
                  'No offline tracks yet.\nTap ⋯ on any song and pick "Download Encrypted".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PulseTheme.textSecondary, height: 1.5),
                ),
              ),
            )
          else
            ...List.generate(downloads.length, (i) {
              final entry = downloads[i];
              return ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                leading: AlbumArt(
                  url: entry.track.highResArtworkUrl,
                  size: 52,
                  borderRadius: 10,
                ),
                title: Text(
                  entry.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${entry.track.artist} • ${entry.qualityLabel} • ${_formatBytes(entry.sizeBytes)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
                trailing: IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFFF453A),
                  ),
                  onPressed: () => vault.deleteDownload(entry.track.id),
                ),
                onTap: () => player.playQueue(
                  downloads.map((d) => d.track).toList(),
                  initialIndex: i,
                ),
              );
            }),
        ],
      ),
    );
  }
}
