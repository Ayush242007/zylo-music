# Keep Zylo app classes and native channel handlers
-keep class com.pulse.music.pulse.** { *; }

# Keep audio_service, audio_session, and just_audio classes intact
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-keep class com.ryanheise.just_audio.** { *; }

# Keep Media3 / ExoPlayer extractors, audio renderers, and data sources
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**

# Keep AndroidX MediaSession / MediaCompat classes used by audio_service
-keep class android.support.v4.media.** { *; }
-keep class androidx.media.** { *; }

# Keep sqflite and secure storage plugins
-keep class com.tekartik.sqflite.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class dev.dint.cryptography_flutter.** { *; }

# Keep NewPipeExtractor and Rhino JS interpreter classes intact
-keep class org.schabi.newpipe.** { *; }
-keep class org.mozilla.** { *; }
-dontwarn org.mozilla.**
-dontwarn org.schabi.newpipe.**
