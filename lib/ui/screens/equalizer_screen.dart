import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../audio/equalizer_service.dart';
import '../../core/theme/pulse_theme.dart';

/// Clean dark 10-band DynamicsProcessing Equalizer screen (Android API 28+).
class EqualizerScreen extends StatelessWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eq = context.watch<EqualizerService>();
    final isApple = Platform.isIOS || Platform.isMacOS;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Equalizer',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Switch(
              activeThumbColor: PulseTheme.accent,
              value: eq.enabled,
              onChanged: eq.isSupported ? eq.setEnabled : null,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          if (!eq.isSupported)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: PulseTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PulseTheme.hairline),
              ),
              child: Text(
                isApple
                    ? "On ${Platform.isIOS ? 'iPhone' : 'Mac'}, Apple's AVPlayer does not expose a live 10-band EQ tap for streamed HTTPS tracks. Use your system audio / AirPods EQ settings for tuning — Zylo's built-in 10-band DynamicsProcessing EQ runs natively on Android 9+."
                    : '10-band DynamicsProcessing EQ requires Android 9 (API 28) or newer.',
                style: const TextStyle(
                  color: PulseTheme.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),

          // Status & Headroom badge
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PulseTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PulseTheme.hairline),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  color: eq.enabled ? PulseTheme.accent : PulseTheme.textTertiary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eq.enabled ? '${eq.activePreset} • Active' : 'Bypassed',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Limiter ON • Headroom: ${eq.inputHeadroomDb.toStringAsFixed(1)} dB',
                        style: const TextStyle(
                          color: PulseTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: eq.isSupported
                      ? () => eq.applyPreset(EqualizerService.presets.first)
                      : null,
                  child: const Text('Reset'),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const Text(
            'PRESETS',
            style: TextStyle(
              color: PulseTheme.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: EqualizerService.presets.map((preset) {
              final selected = eq.activePreset == preset.name;
              return ChoiceChip(
                selected: selected,
                showCheckmark: false,
                selectedColor: PulseTheme.accent,
                backgroundColor: PulseTheme.surfaceElevated,
                label: Text(
                  preset.name,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : Colors.white70,
                  ),
                ),
                onSelected: eq.isSupported ? (_) => eq.applyPreset(preset) : null,
              );
            }).toList(),
          ),

          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
            decoration: BoxDecoration(
              color: PulseTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: PulseTheme.hairline),
            ),
            child: SizedBox(
              height: 250,
              child: Row(
                children: List.generate(10, (i) {
                  final gain = eq.gains[i];
                  return Expanded(
                    child: Column(
                      children: [
                        Text(
                          gain > 0
                              ? '+${gain.toStringAsFixed(0)}'
                              : gain.toStringAsFixed(0),
                          style: TextStyle(
                            color: eq.enabled
                                ? PulseTheme.accentSoft
                                : PulseTheme.textTertiary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                activeTrackColor: eq.enabled
                                    ? PulseTheme.accent
                                    : Colors.white24,
                                inactiveTrackColor: Colors.white12,
                                thumbColor:
                                    eq.enabled ? Colors.white : Colors.white38,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 12,
                                ),
                              ),
                              child: Slider(
                                min: -8.0,
                                max: 8.0,
                                value: gain,
                                onChanged: (eq.isSupported && eq.enabled)
                                    ? (v) => eq.setBandGain(i, v)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          EqualizerService.frequencyLabels[i],
                          style: const TextStyle(
                            color: PulseTheme.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
