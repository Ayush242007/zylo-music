import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/pulse_theme.dart';

/// Transparent first-run Personal Use & Monitoring Consent screen.
/// Explains exactly what minimal telemetry is logged (no IMEI, contacts, phone).
class ConsentScreen extends StatelessWidget {
  const ConsentScreen({
    super.key,
    required this.onAccept,
  });

  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 36, 26, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFF6054),
                      PulseTheme.accent,
                      Color(0xFFCE26B2),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.music_note_rounded,
                  color: Colors.white,
                  size: 34,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Welcome to Zylo',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Personal Music Player • signed by ${AppConstants.creatorSignature}',
                style: TextStyle(
                  color: PulseTheme.accentSoft,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Personal Use & Privacy Notice',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              const _Bullet(
                Icons.verified_user_outlined,
                'Zylo is strictly for non-commercial, personal listening.',
              ),
              const _Bullet(
                Icons.analytics_outlined,
                'When signed in to the optional monitoring server, Zylo logs session telemetry (account/invite ID, random install UUID, device model/OS, play counts, timestamps, hashed IP/country, and quality tier) to detect commercial misuse.',
              ),
              const _Bullet(
                Icons.shield_outlined,
                'We never access IMEI, contacts, phone numbers, SMS, or external files.',
              ),
              const _Bullet(
                Icons.lock_outline_rounded,
                'Offline downloads stay AES-256-CTR encrypted inside Zylo\'s private app vault.',
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: PulseTheme.accent,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: onAccept,
                  child: const Text(
                    'I Understand & Continue',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Center(
                child: Text(
                  'Watermark: ${AppConstants.creatorSignature}',
                  style: TextStyle(
                    color: PulseTheme.textTertiary,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: PulseTheme.accentSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: PulseTheme.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
