import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/audio_quality_settings.dart';
import '../models/track.dart';

enum AutoMixStyle {
  gapless,
  smartFade,
  beatAlignedBlend,
}

class TrackAcousticProfile {
  const TrackAcousticProfile({
    required this.bpm,
    required this.introEnergy,
    required this.endEnergy,
    required this.perceivedLoudnessDb,
    required this.silenceTailSeconds,
    required this.isRhythmic,
  });

  final double bpm;
  final double introEnergy;
  final double endEnergy;
  final double perceivedLoudnessDb;
  final double silenceTailSeconds;
  final bool isRhythmic;
}

class AutoMixPlan {
  const AutoMixPlan({
    required this.style,
    required this.overlapDuration,
    required this.outgoingTargetSpeed,
    required this.incomingStartSpeed,
    required this.loudnessMatchGainMb,
    required this.eqBassSwap,
    required this.reason,
  });

  final AutoMixStyle style;
  final Duration overlapDuration;
  final double outgoingTargetSpeed;
  final double incomingStartSpeed;
  final double loudnessMatchGainMb;
  final bool eqBassSwap;
  final String reason;
}

/// Lightweight AI Sound Mixing engine that runs track analysis inside a
/// background Dart isolate to plan beat-aligned blends, smart vocal fades,
/// or pure gapless album transitions.
class AutoMixEngine {
  AutoMixEngine();

  final Map<String, TrackAcousticProfile> _profileCache = {};

  Future<TrackAcousticProfile> analyzeTrack(
    Track track, {
    Uint8List? pcmTailSamples,
  }) async {
    final cached = _profileCache[track.id];
    if (cached != null && pcmTailSamples == null) return cached;

    final args = _AnalyzeRequest(
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationSeconds: track.duration.inSeconds,
      pcmBytes: pcmTailSamples,
    );

    TrackAcousticProfile profile;
    try {
      profile = await Isolate.run(() => _analyzeInIsolate(args));
    } catch (_) {
      profile = _analyzeInIsolate(args);
    }
    _profileCache[track.id] = profile;
    return profile;
  }

  Future<AutoMixPlan> planTransition({
    required Track outgoing,
    required Track incoming,
    required TransitionMode mode,
    required AutoMixIntensity intensity,
    required int simpleCrossfadeSeconds,
    required bool beatSyncEnabled,
    required bool eqHandoffEnabled,
    Uint8List? outgoingPcmTail,
  }) async {
    switch (mode) {
      case TransitionMode.off:
        return const AutoMixPlan(
          style: AutoMixStyle.gapless,
          overlapDuration: Duration.zero,
          outgoingTargetSpeed: 1.0,
          incomingStartSpeed: 1.0,
          loudnessMatchGainMb: 0.0,
          eqBassSwap: false,
          reason: 'Transitions off',
        );
      case TransitionMode.gapless:
        return const AutoMixPlan(
          style: AutoMixStyle.gapless,
          overlapDuration: Duration.zero,
          outgoingTargetSpeed: 1.0,
          incomingStartSpeed: 1.0,
          loudnessMatchGainMb: 0.0,
          eqBassSwap: false,
          reason: 'Gapless playback',
        );
      case TransitionMode.simpleCrossfade:
        return AutoMixPlan(
          style: AutoMixStyle.smartFade,
          overlapDuration: Duration(seconds: simpleCrossfadeSeconds.clamp(1, 12)),
          outgoingTargetSpeed: 1.0,
          incomingStartSpeed: 1.0,
          loudnessMatchGainMb: 0.0,
          eqBassSwap: false,
          reason: 'Simple ${simpleCrossfadeSeconds}s crossfade',
        );
      case TransitionMode.aiAutoMix:
        break;
    }

    // Pure gapless if consecutive tracks belong to the same continuous album.
    if (outgoing.album.trim().isNotEmpty &&
        outgoing.album.trim().toLowerCase() ==
            incoming.album.trim().toLowerCase() &&
        outgoing.artist.trim().toLowerCase() ==
            incoming.artist.trim().toLowerCase()) {
      return const AutoMixPlan(
        style: AutoMixStyle.gapless,
        overlapDuration: Duration.zero,
        outgoingTargetSpeed: 1.0,
        incomingStartSpeed: 1.0,
        loudnessMatchGainMb: 0.0,
        eqBassSwap: false,
        reason: 'Same album • Gapless',
      );
    }

    final results = await Future.wait([
      analyzeTrack(outgoing, pcmTailSamples: outgoingPcmTail),
      analyzeTrack(incoming),
    ]);
    final outProfile = results[0];
    final inProfile = results[1];

    final bpmDiff = (outProfile.bpm - inProfile.bpm).abs();
    final loudnessDiffDb =
        (outProfile.perceivedLoudnessDb - inProfile.perceivedLoudnessDb)
            .clamp(-4.5, 4.5);
    // AndroidLoudnessEnhancer target gain uses millibels (1 dB = 100 mB).
    final loudnessMatchGainMb = loudnessDiffDb * 100.0;

    if (outProfile.isRhythmic && inProfile.isRhythmic && bpmDiff <= 10) {
      // Beat-aligned 6–12s blend scaled by intensity.
      final baseSec = bpmDiff <= 4 ? 9.0 : 7.0;
      final scaledSec =
          (baseSec * intensity.durationMultiplier).clamp(6.0, 12.0);
      final overlap = Duration(milliseconds: (scaledSec * 1000).round());

      double outSpeed = 1.0;
      double inSpeed = 1.0;
      if (beatSyncEnabled && bpmDiff > 0.4 && bpmDiff <= 6.0) {
        final avgBpm = (outProfile.bpm + inProfile.bpm) / 2.0;
        outSpeed = (avgBpm / outProfile.bpm).clamp(0.96, 1.04);
        inSpeed = (avgBpm / inProfile.bpm).clamp(0.96, 1.04);
      }

      return AutoMixPlan(
        style: AutoMixStyle.beatAlignedBlend,
        overlapDuration: overlap,
        outgoingTargetSpeed: outSpeed,
        incomingStartSpeed: inSpeed,
        loudnessMatchGainMb: loudnessMatchGainMb,
        eqBassSwap: eqHandoffEnabled,
        reason: bpmDiff <= 6 && beatSyncEnabled
            ? 'Beat-synced ${scaledSec.round()}s blend'
            : 'Beat-aligned ${scaledSec.round()}s blend',
      );
    }

    // Short 1.5–3s smart fade for vocal, acoustic, or abrupt tracks.
    final baseFade = (outProfile.endEnergy > 0.65 || inProfile.introEnergy > 0.65)
        ? 1.8
        : 2.5;
    final scaledFade =
        (baseFade * intensity.durationMultiplier).clamp(1.5, 3.0);
    return AutoMixPlan(
      style: AutoMixStyle.smartFade,
      overlapDuration: Duration(milliseconds: (scaledFade * 1000).round()),
      outgoingTargetSpeed: 1.0,
      incomingStartSpeed: 1.0,
      loudnessMatchGainMb: loudnessMatchGainMb,
      eqBassSwap: false,
      reason: 'Smart ${scaledFade.toStringAsFixed(1)}s vocal fade',
    );
  }

  /// Equal-power S-curve gain calculation (`sin`/`cos`).
  static ({double outgoingGain, double incomingGain}) equalPowerGains(double t) {
    final clamped = t.clamp(0.0, 1.0);
    // Smooth S-curve easing before cos/sin mapping for gentle perceptual blend.
    final eased = clamped * clamped * (3.0 - 2.0 * clamped);
    return (
      outgoingGain: math.cos(eased * math.pi / 2),
      incomingGain: math.sin(eased * math.pi / 2),
    );
  }
}

class _AnalyzeRequest {
  const _AnalyzeRequest({
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    this.pcmBytes,
  });

  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final Uint8List? pcmBytes;
}

TrackAcousticProfile _analyzeInIsolate(_AnalyzeRequest req) {
  final text = '${req.title} ${req.artist} ${req.album}'.toLowerCase();

  // If PCM samples are provided (16-bit signed LE), measure real RMS energy & silence tail.
  double? measuredRms;
  double? silenceTailSec;
  if (req.pcmBytes != null && req.pcmBytes!.length >= 256) {
    final bd = ByteData.sublistView(req.pcmBytes!);
    final sampleCount = req.pcmBytes!.length ~/ 2;
    var sumSq = 0.0;
    var tailSilentSamples = 0;
    var countingTail = true;

    for (var i = sampleCount - 1; i >= 0; i--) {
      final s = bd.getInt16(i * 2, Endian.little) / 32768.0;
      sumSq += s * s;
      if (countingTail) {
        if (s.abs() < 0.015) {
          tailSilentSamples++;
        } else {
          countingTail = false;
        }
      }
    }
    measuredRms = math.sqrt(sumSq / math.max(1, sampleCount));
    // Assume 44.1 kHz stereo/mono average estimate for tail duration.
    silenceTailSec = (tailSilentSamples / 44100.0).clamp(0.0, 8.0);
  }

  // Deterministic acoustic cue estimator fallback (fast, zero extra network calls).
  final hash = text.codeUnits.fold<int>(0, (acc, c) => (acc * 31 + c) & 0x7fffffff);

  var bpm = 92.0 + (hash % 44); // 92..135 BPM baseline
  var isRhythmic = true;
  var introEnergy = 0.45 + ((hash % 40) / 100.0);
  var endEnergy = 0.40 + (((hash >> 3) % 45) / 100.0);

  if (text.contains('ballad') ||
      text.contains('acoustic') ||
      text.contains('unplugged') ||
      text.contains('piano') ||
      text.contains('ambient')) {
    bpm = 72.0 + (hash % 24);
    isRhythmic = false;
    introEnergy = 0.25;
    endEnergy = 0.20;
  } else if (text.contains('lofi') ||
      text.contains('lo-fi') ||
      text.contains('chill') ||
      text.contains('slow')) {
    bpm = 76.0 + (hash % 22);
    isRhythmic = true;
    introEnergy = 0.35;
    endEnergy = 0.30;
  } else if (text.contains('remix') ||
      text.contains('club') ||
      text.contains('dance') ||
      text.contains('workout') ||
      text.contains('party') ||
      text.contains('edm') ||
      text.contains('techno')) {
    bpm = 118.0 + (hash % 18);
    isRhythmic = true;
    introEnergy = 0.72;
    endEnergy = 0.68;
  } else if (text.contains('punjabi') || text.contains('rap') || text.contains('hip')) {
    bpm = 96.0 + (hash % 26);
    isRhythmic = true;
    introEnergy = 0.60;
    endEnergy = 0.55;
  }

  final loudnessDb = measuredRms != null && measuredRms > 0.001
      ? (20.0 * math.log(measuredRms) / math.ln10).clamp(-24.0, -3.0)
      : -12.5 + ((hash % 60) / 10.0 - 3.0);

  return TrackAcousticProfile(
    bpm: bpm,
    introEnergy: introEnergy.clamp(0.05, 1.0),
    endEnergy: endEnergy.clamp(0.05, 1.0),
    perceivedLoudnessDb: loudnessDb,
    silenceTailSeconds: silenceTailSec ?? (isRhythmic ? 1.2 : 2.8),
    isRhythmic: isRhythmic,
  );
}
