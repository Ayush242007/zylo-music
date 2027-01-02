import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'audio/auto_mix_engine.dart';
import 'audio/equalizer_service.dart';
import 'audio/pulse_audio_handler.dart';
import 'core/constants/app_constants.dart';
import 'core/theme/pulse_theme.dart';
import 'services/lyrics/lyrics_service.dart';
import 'services/metadata/metadata_service.dart';
import 'services/monitoring/usage_monitor_service.dart';
import 'services/offline/offline_vault_service.dart';
import 'services/recommendations/recommendations_service.dart';
import 'services/storage/local_storage_service.dart';
import 'services/stream_resolver/audio_source_resolver.dart';
import 'services/stream_resolver/hybrid_audio_resolver.dart';
import 'services/stream_resolver/preload_cache_service.dart';
import 'services/update/ota_update_service.dart';
import 'services/widget/home_widget_service.dart';
import 'state/library_controller.dart';
import 'state/player_controller.dart';
import 'ui/screens/access_paused_screen.dart';
import 'ui/screens/admin_monitor_screen.dart';
import 'ui/screens/consent_screen.dart';
import 'ui/screens/main_shell.dart';
import 'ui/screens/now_playing_screen.dart';
import 'ui/widgets/update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const sysChannel = MethodChannel('zylo/system');
  FlutterError.onError = (details) {
    debugPrint('[ZyloFlutterError] ${details.exceptionAsString()}');
    if (Platform.isAndroid) {
      unawaited(
        sysChannel
            .invokeMethod<void>('recordDartError', {
              'message': '${details.exceptionAsString()}\n${details.stack ?? ''}',
            })
            .catchError((_) {}),
      );
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[ZyloAsyncError] $error');
    if (Platform.isAndroid) {
      unawaited(
        sysChannel
            .invokeMethod<void>('recordDartError', {
              'message': '$error\n$stack',
            })
            .catchError((_) {}),
      );
    }
    return true;
  };

  if (!Platform.isMacOS) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  final storage = LocalStorageService();
  await storage.init();

  final metadata = MetadataService(storage: storage);
  final lyricsService = LyricsService(storage: storage);

  final equalizer = EqualizerService();
  await equalizer.init();

  final monitor = UsageMonitorService(storage: storage);
  unawaited(monitor.init());

  final vault = OfflineVaultService(
    storage: storage,
    lyricsService: lyricsService,
    onDownloadLogged: (track, qualityTier) {
      unawaited(
        monitor.logEvent(
          eventType: 'download',
          track: track,
          qualityTier: qualityTier,
          source: 'offline_vault',
          isOffline: true,
        ),
      );
    },
  );
  await vault.init();

  final streamResolver = HybridAudioResolver(
    offlineResolver: vault.resolveOfflineStream,
  );
  metadata.attachResolvers(
    saavn: streamResolver.saavnResolver,
    youtube: streamResolver.youtubeResolver,
  );
  final preloadCache = PreloadCacheService(resolver: streamResolver);
  await preloadCache.init();

  final recommendations = RecommendationsService(
    metadata: metadata,
    streamResolver: streamResolver,
    storage: storage,
  );

  final libraryController = LibraryController(
    storage: storage,
    metadata: metadata,
    recommendations: recommendations,
    streamResolver: streamResolver,
    preloadCache: preloadCache,
  );

  final autoMixEngine = AutoMixEngine();
  var notifPermissionAsked = false;

  final audioHandler = await AudioService.init(
    builder: () => PulseAudioHandler(
      resolver: streamResolver,
      recommendations: recommendations,
      storage: storage,
      preloadCache: preloadCache,
      autoMix: autoMixEngine,
      onTrackStarted: (_) {
        unawaited(libraryController.refreshRecentlyPlayed().catchError((_) {}));
        if (Platform.isAndroid && !notifPermissionAsked) {
          notifPermissionAsked = true;
          unawaited(_requestNotificationPermissionSafely());
        }
      },
      onPlaybackEvent: monitor.logPlaybackEvent,
      onAudioSessionIdChanged: (sessionId) {
        unawaited(equalizer.attachSessionId(sessionId));
      },
      offlineArtUriProvider: vault.getNotificationArtUri,
    ),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.pulse.music.pulse.audio',
      androidNotificationChannelName: '${AppConstants.appName} Playback',
      androidNotificationIcon: 'drawable/ic_stat_zylo',
      androidNotificationClickStartsActivity: true,
      // Downscale cover art for the Android notification / MediaMetadataCompat
      // so switching songs never pushes multi-MB 1000x1000 bitmaps over Binder.
      artDownscaleWidth: 192,
      artDownscaleHeight: 192,
      // Keep notification control bar visible even after pressing Pause
      // (ongoing MUST be false when stopForegroundOnPause is false).
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidShowNotificationBadge: false,
      notificationColor: PulseTheme.accent,
    ),
  );

  final playerController = PlayerController(
    handler: audioHandler,
    lyricsService: lyricsService,
  );

  // Wire server-enforced quality caps & device block callbacks.
  monitor.onQualityCapChanged = (cap) {
    unawaited(
      libraryController.applyServerQualityCap(cap).then((_) {
        audioHandler.updateQualitySettings(libraryController.qualitySettings);
      }).catchError((_) {}),
    );
  };
  monitor.onLockStateChanged = (reason) {
    playerController.setStreamingLocked(reason);
  };

  // Tapping the notification opens Now Playing if a track is active.
  var isOpeningNowPlaying = false;
  AudioService.notificationClicked.listen((clicked) {
    if (clicked && playerController.hasTrack && !isOpeningNowPlaying) {
      final ctx = ZyloApp.navKey.currentContext;
      if (ctx != null) {
        isOpeningNowPlaying = true;
        NowPlayingScreen.show(ctx).whenComplete(() {
          isOpeningNowPlaying = false;
        });
      }
    }
  });

  final homeWidgetService = HomeWidgetService(
    audioHandler: audioHandler,
    onOpenNowPlaying: () {
      if (playerController.hasTrack && !isOpeningNowPlaying) {
        final ctx = ZyloApp.navKey.currentContext;
        if (ctx != null) {
          isOpeningNowPlaying = true;
          NowPlayingScreen.show(ctx).whenComplete(() {
            isOpeningNowPlaying = false;
          });
        }
      }
    },
  );
  unawaited(homeWidgetService.init());

  final otaUpdateService = OtaUpdateService();
  unawaited(otaUpdateService.init());

  unawaited(
    libraryController.initialize().then((_) {
      audioHandler.updateQualitySettings(libraryController.qualitySettings);
    }),
  );

  // Silent non-blocking update check against GitHub Releases (APK / IPA / DMG)
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    unawaited(
      Future<void>.delayed(const Duration(seconds: 3)).then((_) async {
        final update = await otaUpdateService.checkForUpdates(manual: false);
        if (update != null) {
          final ctx = ZyloApp.navKey.currentContext;
          if (ctx != null && ctx.mounted) {
            await showUpdateSheet(ctx, update);
          }
        }
      }),
    );
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: libraryController),
        ChangeNotifierProvider.value(value: playerController),
        ChangeNotifierProvider.value(value: vault),
        ChangeNotifierProvider.value(value: monitor),
        ChangeNotifierProvider.value(value: equalizer),
        ChangeNotifierProvider.value(value: otaUpdateService),
        Provider<MetadataService>.value(value: metadata),
        Provider<AudioSourceResolver>.value(value: streamResolver),
      ],
      child: const ZyloApp(),
    ),
  );
}

Future<void> _requestNotificationPermissionSafely() async {
  try {
    final status = await Permission.notification.status;
    if (status.isDenied) {
      await Permission.notification.request();
    }
  } catch (e) {
    debugPrint('[Zylo] Notification permission prompt skipped: $e');
  }
}

class ZyloApp extends StatelessWidget {
  const ZyloApp({super.key});

  static final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final monitor = context.watch<UsageMonitorService>();

    final Widget rootScreen;
    if (!library.hasAcceptedMonitoringConsent) {
      rootScreen = ConsentScreen(
        onAccept: () => library.acceptMonitoringConsent(),
      );
    } else if (monitor.isAccessPaused) {
      rootScreen = AccessPausedScreen(
        reason: monitor.lockMessage ??
            'This device has been blocked by the administrator.',
        onSignOut: () => monitor.refreshDeviceStatus(),
        onOpenAdmin: () => navKey.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) => const AdminMonitorScreen(),
          ),
        ),
      );
    } else {
      rootScreen = const MainShell();
    }

    return MaterialApp(
      navigatorKey: navKey,
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: PulseTheme.darkTheme(),
      scrollBehavior: Platform.isIOS
          ? const ScrollBehavior().copyWith(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
            )
          : null,
      home: rootScreen,
    );
  }
}
