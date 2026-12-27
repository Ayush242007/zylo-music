import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';

/// Clean lockout screen shown when the admin marks an account suspended or revoked.
class AccessPausedScreen extends StatelessWidget {
  const AccessPausedScreen({
    super.key,
    required this.reason,
    required this.onSignOut,
    this.onOpenAdmin,
  });

  final String reason;
  final VoidCallback onSignOut;
  final VoidCallback? onOpenAdmin;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.block_rounded,
                  size: 64,
                  color: PulseTheme.accent,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Device Blocked by Admin',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Text(
                  reason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: PulseTheme.textSecondary,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: PulseTheme.accent,
                  ),
                  onPressed: onSignOut,
                  child: const Text('Check Status Again'),
                ),
                if (onOpenAdmin != null) ...[
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: onOpenAdmin,
                    child: const Text(
                      'Admin Unlock',
                      style: TextStyle(color: PulseTheme.textSecondary),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const Text(
                  'Zylo • by ${AppConstants.creatorSignature}',
                  style: TextStyle(
                    color: PulseTheme.textTertiary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
