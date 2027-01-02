import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/pulse_theme.dart';
import '../../services/update/ota_update_service.dart';

/// Sleek Apple Music–inspired bottom sheet for in-app Zylo updates.
Future<void> showUpdateSheet(
  BuildContext context,
  AppUpdateInfo update,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _UpdateSheet(update: update),
  );
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet({required this.update});

  final AppUpdateInfo update;

  String _fmtMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final ota = context.watch<OtaUpdateService>();
    final downloading = ota.isDownloading;
    final progress = ota.downloadProgress;
    final total = ota.totalBytes > 0 ? ota.totalBytes : update.sizeBytes;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(
        22,
        14,
        22,
        22 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: const Color(0xF51A1A22),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.65),
            blurRadius: 36,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFF375F), Color(0xFFFA2D48)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.system_update_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Update Available',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'v${ota.currentVersion} → v${update.version}'
                      '${update.formattedSize.isNotEmpty ? ' • ${update.formattedSize}' : ''}',
                      style: const TextStyle(
                        color: PulseTheme.accentSoft,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (update.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              "What's New",
              style: TextStyle(
                color: PulseTheme.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Text(
                  update.notes,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ],
          if (ota.errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFF453A).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFFF453A).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                ota.errorMessage!,
                style: const TextStyle(
                  color: Color(0xFFFF8A82),
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
          if (downloading) ...[
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: total > 0 ? progress : null,
                minHeight: 7,
                backgroundColor: Colors.white12,
                color: PulseTheme.accent,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  total > 0
                      ? '${_fmtMb(ota.downloadedBytes)} / ${_fmtMb(total)} MB'
                      : 'Downloading…',
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                Text(
                  total > 0 ? '${(progress * 100).round()}%' : '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ] else if (ota.statusMessage != null &&
              ota.statusMessage!.contains('Allow')) ...[
            const SizedBox(height: 12),
            Text(
              ota.statusMessage!,
              style: const TextStyle(
                color: Color(0xFFFFD180),
                fontSize: 12.5,
              ),
            ),
          ],
          const SizedBox(height: 20),
          if (downloading)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Colors.white24),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: ota.cancelDownload,
                child: const Text('Cancel Download'),
              ),
            )
          else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: PulseTheme.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  if (Platform.isAndroid) {
                    final res = await ota.downloadAndInstall(update);
                    if (res == 'STARTED' && context.mounted) {
                      Navigator.of(context).pop();
                    }
                  } else {
                    final opened = await ota.openExternalUpdate(update);
                    if (!opened) {
                      await Clipboard.setData(
                        ClipboardData(text: update.downloadUrl),
                      );
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            opened
                                ? 'Opening ${update.assetName} download…'
                                : 'Download link copied to clipboard!',
                          ),
                        ),
                      );
                      Navigator.of(context).pop();
                    }
                  }
                },
                icon: Icon(
                  Platform.isAndroid
                      ? Icons.download_rounded
                      : Icons.open_in_new_rounded,
                  size: 20,
                ),
                label: Text(
                  Platform.isIOS
                      ? 'Download .IPA'
                      : Platform.isMacOS
                          ? 'Download .DMG'
                          : 'Update Now',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                  ),
                ),
              ),
            ),
            if (!Platform.isAndroid) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: update.downloadUrl),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Download link copied!'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: const Text('Copy Download Link'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Later',
                      style: TextStyle(color: PulseTheme.textSecondary),
                    ),
                  ),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () async {
                      await ota.skipVersion(update.version);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    child: const Text(
                      'Skip Version',
                      style: TextStyle(color: PulseTheme.textTertiary),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
