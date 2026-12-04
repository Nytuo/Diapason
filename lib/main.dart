import 'package:diapason/services/album_colors_prefs.dart';
import 'package:diapason/screens/onboarding/onboarding_prefs.dart';
import 'package:diapason/screens/onboarding/onboarding_screen.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/tagger_settings_screen.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/screens/discord_settings_screen.dart';
import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/services/no_network_guard.dart';
import 'package:diapason/screens/plugins_settings_screen.dart';
import 'package:diapason/services/plugins/plugins.dart';
import 'package:diapason/services/sidecar/youtube_library_import.dart';
import 'dart:async';
import 'dart:io' hide Platform;
import 'package:diapason/utils/isar_availability.dart';
import 'package:diapason/utils/platform.dart';
import 'dart:math';
import 'dart:ui';

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:background_downloader/background_downloader.dart';
import 'package:collection/collection.dart';
import 'package:diapason/color_schemes.g.dart';
import 'package:diapason/components/Buttons/cta_medium.dart';
import 'package:diapason/gen/assets.gen.dart';
import 'package:diapason/hive_registrar.g.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/models/library_shortcut.dart';
import 'package:diapason/models/playback_event.dart';
import 'package:diapason/services/shortcuts/shortcut_service.dart';
import 'package:diapason/services/shortcuts/widget_sync_service.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/utils/tv_focus.dart';
import 'package:diapason/services/stats/stats_service.dart';
import 'package:diapason/services/analytics_service.dart';
import 'package:diapason/screens/analytics_settings_screen.dart';
import 'package:diapason/components/mobile_ambient_theme.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:diapason/services/lyrics/lrclib_client.dart';
import 'package:diapason/services/lyrics/word_synced_lyrics_client.dart';
import 'package:diapason/services/automix/track_analysis_service.dart';
import 'package:diapason/services/lyrics/lyrics_sources.dart';
import 'package:diapason/services/cast/cast_service.dart';
import 'package:diapason/services/transfer/desktop_transfer_service.dart';
import 'package:diapason/services/transfer/import_service.dart';
import 'package:diapason/services/discovery/auto_radio_service.dart';
import 'package:diapason/services/discovery/discovery_service.dart';
import 'package:diapason/services/discovery/youtube_discover_service.dart';
import 'package:diapason/services/scrobbling/scrobble_service.dart';
import 'package:diapason/services/stream_cache_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:diapason/services/connect/connect_player_bridge.dart';
import 'package:diapason/services/connect/connect_remote_controller.dart';
import 'package:diapason/services/connect/connect_models.dart';
import 'package:diapason/services/connect/connect_service.dart';
import 'package:diapason/services/connect/watch_connect_controller.dart';
import 'package:diapason/services/sidecar/sidecar_client.dart';
import 'package:diapason/services/log_level.dart';
import 'package:diapason/services/youtube/youtube_prefetcher.dart';
import 'package:diapason/services/youtube_service.dart';
import 'package:diapason/services/youtube/local_ytdlp_service.dart';
import 'package:diapason/services/youtube/youtube_availability.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/locale_adapter.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/accessibility_settings_screen.dart';
import 'package:diapason/screens/album_settings_screen.dart';
import 'package:diapason/screens/artist_settings_screen.dart';
import 'package:diapason/screens/downloads_settings_screen.dart';
import 'package:diapason/screens/equalizer_settings_screen.dart';
import 'package:diapason/screens/hifi_settings_screen.dart';
import 'package:diapason/screens/genre_settings_screen.dart';
import 'package:diapason/screens/home_screen_settings_screen.dart';
import 'package:diapason/screens/interaction_settings_screen.dart';
import 'package:diapason/screens/login_screen.dart';
import 'package:diapason/screens/lyrics_settings_screen.dart';
import 'package:diapason/screens/visualizer_settings_screen.dart';
import 'package:diapason/screens/network_settings_screen.dart';
import 'package:diapason/screens/playback_history_screen.dart';
import 'package:diapason/screens/playback_reporting_settings_screen.dart';
import 'package:diapason/screens/player_settings_screen.dart';
import 'package:diapason/screens/playlist_edit_screen.dart';
import 'package:diapason/screens/queue_restore_screen.dart';
import 'package:diapason/services/album_image_provider.dart';
import 'package:diapason/services/android_auto_helper.dart';
import 'package:diapason/services/audio_service_smtc.dart'
    if (dart.library.js_interop) 'package:diapason/services/audio_service_smtc_web.dart';
import 'package:diapason/services/carplay_helper.dart';
import 'package:diapason/services/client_certificate_installer.dart';
import 'package:diapason/services/data_source_service.dart';
import 'package:diapason/services/dbus_manager.dart';
import 'package:diapason/services/discord_rpc.dart'
    if (dart.library.js_interop) 'package:diapason/services/discord_rpc_web.dart';
import 'package:diapason/services/downloads_service.dart';
import 'package:diapason/services/downloads_service_backend.dart';
import 'package:diapason/services/finamp_logs_helper.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/ios_helpers.dart';
import 'package:diapason/services/item_helper.dart';
import 'package:diapason/services/keep_screen_on_helper.dart';
import 'package:diapason/services/music_providers.dart';
import 'package:diapason/services/network_manager.dart';
import 'package:diapason/services/offline_listen_helper.dart';
import 'package:diapason/services/playback_history_service.dart';
import 'package:diapason/services/playon_service.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/services/theme_provider.dart';
import 'package:diapason/services/ui_overlay_setter_observer.dart';
import 'package:diapason/services/widget_bindings_observer_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_user_certificates_android/flutter_user_certificates_android.dart';
import 'package:gaimon/gaimon.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/adapters.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl_standalone.dart';
import 'package:isar_community/isar.dart';
import 'package:diapason/screens/tv/tv_profile_edit_screen.dart';
import 'package:diapason/screens/tv/tv_profile_picker_screen.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:diapason/services/tvos/appletv_audio_channel.dart';
import 'package:diapason/services/tvos/appletv_remote.dart';
import 'package:diapason/components/tv_focus_ring.dart';
import 'package:diapason/components/web_unavailable.dart';
import 'package:diapason/components/tv_now_playing_pill.dart';
import 'package:diapason/utils/tv_zoom.dart';
import 'package:diapason/services/tvos/tvos_path_provider.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:path/path.dart' as path_helper;
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:uuid/uuid.dart';
import 'package:window_manager/window_manager.dart';

import 'components/Buttons/simple_button.dart';
import 'components/LogsScreen/copy_logs_button.dart';
import 'components/LogsScreen/share_logs_button.dart';
import 'components/PlayerScreen/player_split_screen_scaffold.dart';
import 'components/Shortcuts/global_shortcut_manager.dart';
import 'components/global_snackbar.dart';
import 'models/finamp_models.dart';
import 'models/migration_adapters.dart';
import 'models/theme_mode_adapter.dart';
import 'screens/active_downloads_screen.dart';
import 'screens/add_download_location_screen.dart';
import 'screens/album_screen.dart';
import 'screens/artist_screen.dart';
import 'screens/audio_service_settings_screen.dart';
import 'screens/customization_settings_screen.dart';
import 'screens/downloads_location_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/genre_screen.dart';
import 'screens/language_selection_screen.dart';
import 'screens/layout_settings_screen.dart';
import 'screens/logs_screen.dart';
import 'screens/music_screen.dart';
import 'screens/desktop/desktop_shell.dart';
import 'screens/smart_playlists_screen.dart';
import 'screens/player_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/cache_settings_screen.dart';
import 'screens/scrobbling_settings_screen.dart';
import 'screens/connect_screen.dart';
import 'screens/ipod/ipod_shell.dart';
import 'screens/cast_screen.dart';
import 'screens/import_screen.dart';
import 'screens/shortcuts_screen.dart';
import 'screens/radio_screen.dart';
import 'screens/watch/watch_screen.dart';
import 'screens/wrapped_screen.dart';
import 'screens/backup_screen.dart';
import 'package:diapason/services/share_links.dart';
import 'package:diapason/services/lyrics/lyrics_offset_service.dart';
import 'package:diapason/services/radio/radio_station_store.dart';
import 'package:diapason/services/lyrics/lyrics_translation.dart';
import 'screens/sidecar_settings_screen.dart';
import 'screens/ytdlp_settings_screen.dart';
import 'screens/storage_settings_screen.dart';
import 'screens/sources_settings_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/tabs_settings_screen.dart';
import 'screens/transcoding_settings_screen.dart';
import 'screens/view_selector.dart';
import 'screens/volume_normalization_settings_screen.dart';
import 'services/audio_service_helper.dart';
import 'services/jellyfin_api_helper.dart';
import 'services/music_player_background_task.dart';
import 'setup_logging.dart';

final _mainLog = Logger("Main()");
late DateTime startTime;

final providerScopeKey = GlobalKey();

Future<void> main({bool integrationTesting = false, bool loginTesting = false}) async {
  // Dart-side plugin registration is a native-only concept (it throws in a browser).
  if (!kIsWeb) DartPluginRegistrant.ensureInitialized();

  if (loginTesting) {
    final data = await TestingPathProvider.baseDirectory();
    PathProviderPlatform.instance = TestingPathProvider(data);
    if (data.existsSync()) {
      data.deleteSync(recursive: true);
    }
  }

  if (AppleTvAudioChannel.isSupported) {
    TvOSPathProvider.install();
  }

  try {
    startTime = DateTime.now();
    await setupLogging();
    await _setupEdgeToEdgeOverlayStyle();
    _mainLog.info("Setup edge-to-edge overlay");
    await setupHive();
    _mainLog.info("Setup hive and isar");
    NoNetworkGuard.install();
    if (NoNetworkGuard.active) unawaited(NoNetworkGuard.apply(true));
    await AnalyticsService.init();
    applyConfiguredLogLevel();
    await DeviceFormFactorDetector.detect();
    if (AppleTvAudioChannel.isSupported) AppleTvRemote.install();
    _migrateDownloadLocations();
    _migrateSortOptions();
    _migrateGridSize();
    _migrateNewTabs();
    _migrateHomescreen();
    await _migrateThemeModeLocale();
    _mainLog.info("Completed applicable migrations");
    await _trustAndroidUserCerts();
    _mainLog.info("Trusted Android user certs");
    await ClientCertificateInstaller().installClientCertificate();
    _mainLog.info("Installed client certificate");
    await _setupFinampUserHelper();
    await RecommendationPrefs.load();
    await OnboardingPrefs.load();
    await AlbumColorsPrefs.load();
    _mainLog.info("Setup user helper");
    await _setupJellyfinApiData();
    _mainLog.info("setup jellyfin api");
    await _setupMediaSources();
    await setupPlugins();
    _mainLog.info("Setup media sources");
    _setupOfflineListenLogHelper();
    _mainLog.info("Setup offline listen tracking");
    await _setupDownloadsHelper();
    _mainLog.info("Setup downloads service");
    await _setupProviders();
    _mainLog.info("Setup providers");
    await _setupOSIntegration();
    _mainLog.info("Setup os integrations");
    await _setupPlayOnService();
    _mainLog.info("Setup PlayOnService");
    await _setupPlaybackServices();
    _mainLog.info("Setup audio player");
    await _setupConnect();
    _mainLog.info("Setup Diapason Connect");
    // Home screen widget sync only matters once playback exists; don't hold the first frame for it.
    unawaited(
      GetIt.instance<WidgetSyncService>().start().catchError((Object e) => _mainLog.warning("Widget sync failed: $e")),
    );
    _mainLog.info("Setup home screen widget");
    await _setupKeepScreenOnHelper();
    _mainLog.info("Setup KeepScreenOnHelper");
    // Discord RPC is desktop-only and nothing at launch depends on it.
    unawaited(_setupDiscordRpc());
    _mainLog.info("Setup Discord RPC");
  } catch (error, trace) {
    if (!integrationTesting) {
      Logger("ErrorApp").severe(error, null, trace);
      runApp(FinampErrorApp(error: error, trace: trace));
      return;
    } else {
      rethrow;
    }
  }

  final flutterLogger = Logger("Flutter");

  if (!integrationTesting) {
    FlutterError.onError = (FlutterErrorDetails details) {
      var error = details.exception;
      if (error is Error) {
        details = details.copyWith(stack: error.stackTrace ?? details.stack);
      }
      FlutterError.presentError(details);
      flutterLogger.severe(error, error, details.stack);
      AnalyticsService.reportError(error, details.stack);
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      flutterLogger.severe(error, error, stack);
      AnalyticsService.reportError(error, stack);

      // We have not handled printing to console, flutter should still do that.
      return false;
    };
  }

  unawaited(fetchSystemPalette());
  // Independent of each other, so run them side by side instead of back to back.
  await Future.wait([findSystemLocale(), initializeDateFormatting(), initDBus()]);

  AnalyticsService.trackEvent("app_started");
  _mainLog.info("Launching main app");

  // Integration testing will launch the widgets itself, so just return
  if (!integrationTesting) {
    runApp(const Finamp());
  }
}

Future<void> _setupEdgeToEdgeOverlayStyle() async {
  if (Platform.isAndroid) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(systemNavigationBarColor: Colors.transparent));
    final binding = WidgetsFlutterBinding.ensureInitialized();
    binding.addObserver(UIOverlaySetterObserver());
  } else if (Platform.isIOS) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarBrightness: Brightness.dark));
  }
}

Future<void> _setupJellyfinApiData() async {
  GetIt.instance.registerSingleton(JellyfinApiHelper());
}

Future<void> _setupMediaSources() async {
  GetIt.instance.registerSingleton(BackendRegistry());
  GetIt.instance.registerSingleton(AggregateBackend());
  GetIt.instance.registerSingleton(LrclibClient());
  GetIt.instance.registerSingleton(WordSyncedLyricsClient());
  GetIt.instance.registerSingleton(TrackAnalysisService());
  GetIt.instance.registerSingleton(LyricsSources());
  GetIt.instance.registerSingleton(StreamCacheService());
  GetIt.instance.registerSingleton(SidecarClient());
  // Find out early whether the home address answers, so the first requests don't take the remote one.
  unawaited(GetIt.instance<SidecarClient>().refreshRoute());
  GetIt.instance.registerSingleton(YouTubeLibraryImport());
  unawaited(GetIt.instance<YouTubeLibraryImport>().start());
  GetIt.instance.registerSingleton(LocalYtDlpService());
  GetIt.instance.registerSingleton(YouTubeAvailability());
  GetIt.instance.registerSingleton(YouTubeService());
  GetIt.instance.registerSingleton(DiscoveryService());
  GetIt.instance.registerSingleton(YouTubeDiscoverService());
  GetIt.instance.registerSingleton(ScrobbleService());
  GetIt.instance.registerSingleton(StatsService());
  GetIt.instance.registerSingleton(AutoRadioService());
  GetIt.instance.registerSingleton(CastService());
  GetIt.instance.registerSingleton(ImportService());
  GetIt.instance.registerSingleton(DesktopTransferService());
  GetIt.instance.registerSingleton(ShortcutService());
  GetIt.instance.registerSingleton(WidgetSyncService());
  GetIt.instance.registerSingleton(MediaSourceService());
  await GetIt.instance<MediaSourceService>().loadSources();
  GetIt.instance.registerSingleton(
    TvProfileService.hive(Hive.box<String>(TvProfileService.boxName), GetIt.instance<MediaSourceService>()),
  );
  if (kDebugMode && const bool.fromEnvironment('DIAPASON_DEMO_PROFILES')) {
    await GetIt.instance<TvProfileService>().seedDemoProfiles();
  }
  // Accounts set up before profiles existed become the first profile, so nothing disappears on a TV.
  if (DeviceFormFactorDetector.current.isTv) await GetIt.instance<TvProfileService>().adoptExistingSources();

  // YouTube runs on yt-dlp (local on desktop, or via the sidecar). Detect what's
  // available without delaying startup: the UI hides YouTube until this settles.
  unawaited(
    GetIt.instance<LocalYtDlpService>().init().whenComplete(() => GetIt.instance<YouTubeAvailability>().start()),
  );
}

void _setupOfflineListenLogHelper() {
  GetIt.instance.registerSingleton(OfflineListenLogHelper());
}

Future<void> _setupDownloadsHelper() async {
  if (!isarAvailable) {
    // No Isar, and tvOS can't download to local storage anyway; register a
    // DownloadsService whose constructor skips its Isar-backed setup (see
    // its tvOS guard) instead of wiring up FileDownloader/IsarPersistentStorage.
    GetIt.instance.registerSingleton(DownloadsService());
    return;
  }

  await Future.wait(
    FinampSettingsHelper.finampSettings.downloadLocationsMap.values.map((element) => element.updateCurrentPath()),
  );
  final fileDownloader = FileDownloader(persistentStorage: IsarPersistentStorage());
  await fileDownloader.ready;
  WidgetsFlutterBinding.ensureInitialized();
  // There is additional FileDownloader setup inside downloadsService constructor
  GetIt.instance.registerSingleton(DownloadsService());
  final downloadsService = GetIt.instance<DownloadsService>();

  if (!FinampSettingsHelper.finampSettings.hasCompletedDownloadsServiceMigration) {
    await downloadsService.migrateFromHive();
    FinampSetters.setHasCompletedDownloadsServiceMigration(true);
  } else {
    // Some users may have missed migration due to a bug in the flag setting and
    // are therefore missing an internal directory
    if (FinampSettingsHelper.finampSettings.downloadLocationsMap.values
        .where((element) => element.baseDirectory == DownloadLocationType.platformDefaultDirectory)
        .isEmpty) {
      _mainLog.info("Internal Storage download location is missing.  Recreating.");
      final downloadLocation = await DownloadLocation.create(
        name: DownloadLocation.internalStorageName,
        baseDirectory: DownloadLocationType.platformDefaultDirectory,
      );
      FinampSettingsHelper.addDownloadLocation(downloadLocation);
      // There may be old downloads present due to skipping the migration
      // Run a repair to make sure they all get cleaned up.
      unawaited(downloadsService.repairAllDownloads().then((value) => null, onError: GlobalSnackbar.error));
    }
  }

  await _migrateDownloadsFileOwner();

  await fileDownloader.configure(globalConfig: (Config.checkAvailableSpace, 1024));
  await fileDownloader.resumeFromBackground();
  await downloadsService.startQueues();

  if (!FinampSettingsHelper.finampSettings.hasDownloadedPlaylistInfo) {
    GetIt.instance<FinampUserHelper>().runUserHook(() async {
      await downloadsService.addDefaultPlaylistInfoDownload().catchError((Object e) {
        // log error without snackbar, we don't want users to be greeted with errors on first launch
        _mainLog.severe("Failed to download playlist metadata: $e");
      });
      FinampSetters.setHasDownloadedPlaylistInfo(true);
    });
  }
}

Future<void> _setupPlayOnService() async {
  final playOnService = PlayOnService();
  GetIt.instance.registerSingleton(playOnService);
  GetIt.instance<FinampUserHelper>().runUserHook(playOnService.initialize);
}

Future<void> _setupDiscordRpc() async {
  await DiscordRpc.initialize();
}

Future<void> _setupKeepScreenOnHelper() async {
  GetIt.instance.registerSingleton(KeepScreenOnHelper());
}

/// Where Hive (and Isar) keep their files. Null in a browser, where Hive stores
/// its boxes in IndexedDB and path_provider has no implementation.
Future<String?> hiveDirectoryPath() async {
  if (kIsWeb) return null;
  final dir = (Platform.isAndroid || Platform.isIOS)
      ? await getApplicationDocumentsDirectory()
      : await getApplicationSupportDirectory();
  return dir.path;
}

Future<void> setupHive() async {
  final dirPath = await hiveDirectoryPath();

  // Use Hive.init instead of initFlutter to set correct default path.
  WidgetsFlutterBinding.ensureInitialized();
  Hive.init(dirPath);
  Hive.registerAdapters();
  Hive.registerAdapter(ThemeModeAdapter());
  Hive.registerAdapter(ColorAdapter());
  Hive.registerAdapter(LocaleAdapter());
  Hive.registerAdapter(FinampStorableQueueInfoMigrationAdapter());

  await Future.wait([
    Hive.openBox<FinampSettings>("FinampSettings", path: dirPath),
    Hive.openBox<FinampStorableQueueInfo>("Queues", path: dirPath),
    Hive.openBox<OfflineListen>("OfflineListens", path: dirPath),
    Hive.openBox<RawThemeResult>("CachedThemes", path: dirPath),
    Hive.openBox<bool>("HiddenItems", path: dirPath),
  ]);

  // If the settings box is empty, we add an initial settings value here.
  Box<FinampSettings> finampSettingsBox = Hive.box("FinampSettings");
  if (finampSettingsBox.isEmpty) {
    await finampSettingsBox.put("FinampSettings", await FinampSettings.create());
  }

  // The TV's profiles (who is listening) are a few small JSON strings; every platform keeps them in Hive.
  await Hive.openBox<String>(TvProfileService.boxName);
  await LyricsOffsetService.open();
  // The user's radio stations: JSON strings in Hive, so tvOS has them too.
  await RadioStationStore.open();
  await LyricsTranslationService.open();

  if (!isarAvailable) {
    // Isar's native core has no tvOS binary (nor a web build), so tvOS never opens it (and
    // never registers an Isar singleton). It stores the small slice of
    // persistence it actually needs - the current user and media source
    // configs - directly in Hive instead; see FinampUserHelper and
    // MediaSourceService's tvOS branches. Downloads, playback stats, pinned
    // shortcuts, and search history are Isar-only and stay unavailable on
    // tvOS.
    await Future.wait([
      Hive.openBox<FinampUser>("FinampUsers"),
      Hive.openBox<String>("CurrentUserId"),
      Hive.openBox<String>("MediaSourceConfigs"),
    ]);
    return;
  }

  final dir = Directory(dirPath!);
  final compactFile = File(path_helper.join(dir.path, "$isarDatabaseName.isar.compact"));
  if (compactFile.existsSync()) {
    compactFile.deleteSync();
  }
  final isar = await Isar.open(
    [
      DownloadItemSchema,
      IsarTaskDataSchema,
      FinampUserSchema,
      DownloadedLyricsSchema,
      MediaSourceConfigSchema,
      PlaybackEventSchema,
      PinnedItemSchema,
      SearchHistoryEntrySchema,
    ],
    directory: dir.path,
    name: isarDatabaseName,
    compactOnLaunch: CompactCondition(minBytes: 5 * 1024 * 1024),
    relaxedDurability: true,
  );
  GetIt.instance.registerSingleton(isar);
}

Future<void> _setupProviders() async {
  var container = ProviderContainer(observers: [FinampProviderObserver()]);
  GetIt.instance.registerSingleton<ProviderContainer>(container);
  // Make sure that finampSettingsProvider always has a value available
  container.listen(finampSettingsProvider, (_, _) {});
  // Riverpod 3 pauses providers nobody listens to, so a bare read of a stream provider's future never completes.
  final settingsSubscription = container.listen(finampSettingsProvider.future, (_, _) {});
  await settingsSubscription.read();
  settingsSubscription.close();

  await initImageCache();

  DataSourceService.create();
  AutoOffline.startWatching();

  unawaited(
    Stream<void>.periodic(Duration(seconds: 1)).forEach((_) {
      if (!SchedulerBinding.instance.framesEnabled) {
        // A hard cast threw here whenever the key's element wasn't an InheritedElement, which killed this loop (and
        // logged an unhandled exception) the first time the screen went off.
        final element = providerScopeKey.currentContext;
        if (element is InheritedElement) element.build();
      }
    }),
  );
}

Future<void> _setupOSIntegration() async {
  // set up window manager on desktop, mainly to restrict minimum size
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    final screenSize = FinampSettingsHelper.finampSettings.screenSize;
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();
    WindowOptions windowOptions = WindowOptions(
      size: screenSize?.size ?? Size(1200, 800),
      center: screenSize == null,
      // A transparent background with a normal macOS title bar renders a broken,
      // see-through strip. Hide the title bar (keeping the traffic-light buttons)
      // and paint an opaque window instead so the desktop shell owns the chrome.
      backgroundColor: Platform.isMacOS ? Colors.black : Colors.transparent,
      skipTaskbar: false,
      titleBarStyle: Platform.isMacOS ? TitleBarStyle.hidden : TitleBarStyle.normal,
      minimumSize: Size(336, 607),
    );
    unawaited(
      WindowManager.instance.waitUntilReadyToShow(windowOptions, () async {
        if (screenSize != null) {
          await windowManager.setPosition(screenSize.location);
        }
        GetIt.instance<ProviderContainer>().listen(brightnessProvider, fireImmediately: true, (_, brightness) {
          windowManager.setBrightness(brightness);
        });
        await windowManager.show();
        await windowManager.focus();
      }),
    );
  }

  // Nothing below applies in a browser: no file system, no Android Auto, no native theme channel.
  if (kIsWeb) return;

  // Load the album image from assets and save it to the documents directory for use in Android Auto
  final applicationSupportDirectory = await getApplicationSupportDirectory();
  final albumImageFile = File(
    path_helper.join(applicationSupportDirectory.absolute.path, Assets.images.albumWhite.path),
  );
  if (!(await albumImageFile.exists())) {
    final albumImageBytes = await rootBundle.load(Assets.images.albumWhite.path);
    final albumBuffer = albumImageBytes.buffer;
    await albumImageFile.create(recursive: true);
    await albumImageFile.writeAsBytes(
      albumBuffer.asUint8List(albumImageBytes.offsetInBytes, albumImageBytes.lengthInBytes),
    );
  }

  if (Platform.isAndroid) {
    var themeModeChannel = MethodChannel("fr.nytuo.diapason/set_native_theme");
    GetIt.instance<ProviderContainer>().listen(finampSettingsProvider.themeMode, (_, mode) {
      _mainLog.info("Setting android native theme to $mode");
      themeModeChannel.invokeMethod("setNativeThemeMode", {
        "targetMode": switch (mode) {
          ThemeMode.system => 0,
          ThemeMode.light => 1,
          ThemeMode.dark => 2,
        },
      });
      // Fire on startup to correct desyncs and apply migration
    }, fireImmediately: true);
  }
}

Future<void> _setupConnect() async {
  GetIt.instance.registerSingleton(ConnectService());

  if (DeviceFormFactorDetector.current.isWatch) {
    // A watch plays nothing: it only controls other devices (WatchConnectController), never mirrors their queue into
    // its own player, and only shows itself on the network while it waits for accounts from a phone.
    GetIt.instance.registerSingleton(WatchConnectController()..attach());
    unawaited(() async {
      try {
        await GetIt.instance<ConnectService>().start(
          deviceName: await _connectDeviceName(),
          role: ConnectDevice.roleWatch,
          advertise: false,
        );
      } catch (e) {
        _mainLog.warning("Could not start Diapason Connect: $e");
      }
    }());
    return;
  }

  GetIt.instance.registerSingleton(ConnectPlayerBridge());
  GetIt.instance<ConnectPlayerBridge>().attach();
  GetIt.instance.registerSingleton(ConnectRemoteController());
  GetIt.instance<ConnectRemoteController>().attach();

  // A browser can't bind a server socket or advertise over mDNS, so the web build is never a Connect target.
  if (kIsWeb) return;

  // Binding the server and advertising over mDNS can take a while on some networks; nothing at launch needs it, so
  // don't hold the splash screen for it.
  unawaited(() async {
    try {
      await GetIt.instance<ConnectService>().start(deviceName: await _connectDeviceName());
    } catch (e) {
      _mainLog.warning("Could not start Diapason Connect: $e");
    }
    // Stay reachable even after the app was idle or in the background (an Apple TV waking up, a phone resumed):
    // the OS can close the listener and leave a stale mDNS record behind.
    GetIt.instance<ConnectService>().keepReachable();
  }());
}

Future<String> _connectDeviceName() async {
  try {
    final info = await DeviceInfoPlugin().deviceInfo;
    final name = info.data["name"] ?? info.data["model"] ?? info.data["computerName"];
    if (name is String && name.isNotEmpty) return "Diapason ($name)";
  } catch (_) {}
  return "Diapason";
}

Future<void> _setupPlaybackServices() async {
  if (Platform.isWindows) {
    AudioServiceSMTC.registerWith();
  }

  if (!AppleTvAudioChannel.isSupported) {
    // audio_session (like just_audio/audio_service below) has no tvOS
    // implementation; tvOS plays audio natively via AVPlayer instead, see
    // AppleTvAudioChannel.
    await MusicPlayerBackgroundTask.configureAudioSession();
  }

  GetIt.instance.registerSingleton<AndroidAutoHelper>(AndroidAutoHelper());

  MusicPlayerBackgroundTask audioHandler;
  if (AppleTvAudioChannel.isSupported) {
    // audio_service has no tvOS implementation either (its whole job - lock
    // screen/notification media controls via a native plugin handshake -
    // doesn't apply there the same way), so AudioService.init() itself
    // throws before ever calling its builder. Construct the handler
    // directly instead: just_audio's AudioPlayer starts in an idle,
    // native-channel-free state (see AudioPlayer's _IdleAudioPlayer), so
    // this is safe even without a working just_audio/audio_service plugin -
    // actual playback still needs AppleTvAudioChannel wired in as a
    // follow-up (see its doc comment).
    audioHandler = MusicPlayerBackgroundTask();
  } else {
    audioHandler = await AudioService.init(
      builder: () => MusicPlayerBackgroundTask(),
      config: AudioServiceConfig(
        androidStopForegroundOnPause: FinampSettingsHelper.finampSettings.androidStopForegroundOnPause,
        androidNotificationChannelName: "Diapason",
        androidNotificationIcon: "mipmap/white",
        androidNotificationChannelId: "fr.nytuo.diapason.audio",
        // notificationColor: TODO use the theme color for older versions of Android,
        // We will handle preloading artwork ourselves
        preloadArtwork: false,
        androidBrowsableRootExtras: <String, dynamic>{
          // support showing search button on Android Auto as well as alternative search results on the player screen after voice search
          "android.media.browse.SEARCH_SUPPORTED": true,
          // see https://developer.android.com/reference/androidx/media/utils/MediaConstants#DESCRIPTION_EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM()
          "android.media.browse.CONTENT_STYLE_BROWSABLE_HINT":
              FinampSettingsHelper.finampSettings.contentViewType == ContentViewType.list ? 1 : 2,
          "android.media.browse.CONTENT_STYLE_PLAYABLE_HINT":
              FinampSettingsHelper.finampSettings.contentViewType == ContentViewType.list ? 1 : 2,
        },
      ),
      cacheManager: StubImageCache(),
    );
  }

  GetIt.instance.registerSingleton<MusicPlayerBackgroundTask>(audioHandler);
  var queueService = QueueService();
  GetIt.instance.registerSingleton(queueService);
  GetIt.instance.registerSingleton(YouTubePrefetcher()..start());
  audioHandler.onQueueServiceAvailable(); // breaking circular dependency
  GetIt.instance.registerSingleton(PlaybackHistoryService());
  GetIt.instance.registerSingleton(AudioServiceHelper());

  if (Platform.isIOS && !AppleTvAudioChannel.isSupported) {
    // flutter_carplay has no tvOS implementation, and CarPlay isn't a tvOS
    // concept anyway (Platform.isIOS is also true on tvOS).
    GetIt.instance.registerSingleton<CarPlayHelper>(CarPlayHelper());
  }

  // Begin to restore queue (not on a watch: it plays nothing, it only controls other devices)
  if (!DeviceFormFactorDetector.current.isWatch) {
    unawaited(queueService.performInitialQueueLoad().catchError((dynamic x) => GlobalSnackbar.error(x)));
  }
}

/// Migrates the old DownloadLocations list to a map
void _migrateDownloadLocations() {
  final finampSettings = FinampSettingsHelper.finampSettings;

  // ignore: deprecated_member_use_from_same_package
  if (finampSettings.downloadLocations.isNotEmpty) {
    final Map<String, DownloadLocation> newMap = {};

    // ignore: deprecated_member_use_from_same_package
    for (var element in finampSettings.downloadLocations) {
      // Generate a UUID and set the ID field for the DownloadsLocation
      final id = const Uuid().v4();
      element.id = id;
      newMap[id] = element;
    }

    finampSettings.downloadLocationsMap = newMap;

    // ignore: deprecated_member_use_from_same_package
    finampSettings.downloadLocations = List.empty();

    FinampSettingsHelper.overwriteFinampSettings(finampSettings);
  }
}

/// Migrates defaults for the home screen (e.g. add home screen tab)
void _migrateHomescreen() {
  final finampSettings = FinampSettingsHelper.finampSettings;

  var changed = false;

  if (!finampSettings.tabOrder.contains(ContentType.home)) {
    finampSettings.tabOrder = [ContentType.home, ...finampSettings.tabOrder.whereNot((e) => e == ContentType.home)];
    finampSettings.showTabs[ContentType.home] = true;

    // we set this here because it's a non-constant value
    finampSettings.homeScreenConfiguration = DefaultSettings.homeScreenConfiguration;

    changed = true;
  }

  if (!finampSettings.tabOrder.contains(ContentType.albumArtists)) {
    finampSettings.tabOrder.add(ContentType.albumArtists);

    changed = true;
  }

  if (!finampSettings.tabOrder.contains(ContentType.performingArtists)) {
    finampSettings.tabOrder.add(ContentType.performingArtists);

    changed = true;
  }

  if (!finampSettings.tabSortBy.keys.contains(ContentType.performingArtists)) {
    finampSettings.tabSortBy[ContentType.performingArtists] =
        finampSettings.tabSortBy[ContentType.genericArtists] ?? SortAndFilterConfiguration.defaultSort.sortBy;
    finampSettings.tabSortOrder[ContentType.performingArtists] =
        finampSettings.tabSortOrder[ContentType.genericArtists] ?? SortAndFilterConfiguration.defaultSort.sortOrder;
    finampSettings.tabSortBy[ContentType.albumArtists] =
        finampSettings.tabSortBy[ContentType.genericArtists] ?? SortAndFilterConfiguration.defaultSort.sortBy;
    finampSettings.tabSortOrder[ContentType.albumArtists] =
        finampSettings.tabSortOrder[ContentType.genericArtists] ?? SortAndFilterConfiguration.defaultSort.sortOrder;
    changed = true;
  }

  if (!finampSettings.tabSortBy.keys.contains(ContentType.inPlaylist)) {
    finampSettings.tabSortBy[ContentType.inPlaylist] =
        finampSettings.playlistTracksSortBy ?? SortAndFilterConfiguration.defaultInAlbumSort.sortBy;
    finampSettings.tabSortOrder[ContentType.inPlaylist] =
        finampSettings.playlistTracksSortOrder ?? SortAndFilterConfiguration.defaultInAlbumSort.sortOrder;
    changed = true;
  }

  if (changed) {
    FinampSettingsHelper.overwriteFinampSettings(finampSettings);
  }
}

/// Migrates the old SortBy/SortOrder to a map indexed by tab content type
// ignore: deprecated_member_use_from_same_package
void _migrateSortOptions() {
  final finampSettings = FinampSettingsHelper.finampSettings;

  var changed = false;

  if (finampSettings.tabSortBy.isEmpty && finampSettings.sortBy != null) {
    for (var type in ContentType.values.where((x) => x.isTab)) {
      finampSettings.tabSortBy[type] = finampSettings.sortBy!;
    }
    changed = true;
  }

  if (finampSettings.tabSortOrder.isEmpty && finampSettings.sortOrder != null) {
    for (var type in ContentType.values.where((x) => x.isTab)) {
      finampSettings.tabSortOrder[type] = finampSettings.sortOrder!;
    }
    changed = true;
  }

  if (changed) {
    FinampSettingsHelper.overwriteFinampSettings(finampSettings);
  }
}

/// Migrates old grid size options to FinampSettings.gridImageSize
// ignore: deprecated_member_use_from_same_package
void _migrateNewTabs() {
  final settings = FinampSettingsHelper.finampSettings;
  final missing = DefaultSettings.tabOrder.where((tab) => !settings.tabOrder.contains(tab)).toList();
  if (missing.isEmpty) return;

  settings.tabOrder = [...settings.tabOrder, ...missing];
  final showTabs = Map.of(settings.showTabs);
  for (final tab in missing) {
    showTabs[tab] ??= DefaultSettings.showTabs[tab] ?? false;
  }
  settings.showTabs = showTabs;
  Hive.box<FinampSettings>("FinampSettings").put("FinampSettings", settings);
  _mainLog.info("Added ${missing.length} new tab(s) to the tab order");
}

void _migrateGridSize() {
  final finampSettings = FinampSettingsHelper.finampSettings;
  // Use this bool being null as a flag to skip migration
  if (finampSettings.useFixedSizeGridTiles == null) return;
  if (finampSettings.useFixedSizeGridTiles!) {
    finampSettings.gridImageSize = finampSettings.fixedGridTileSize!;
  } else {
    finampSettings.gridImageSize = _calculateGridImageSize(finampSettings);
  }
  finampSettings.useFixedSizeGridTiles = null;
  FinampSettingsHelper.overwriteFinampSettings(finampSettings);
}

/// Predicts the grid item size based off legacy settings and current device screen size
int _calculateGridImageSize(FinampSettings settings) {
  Size? screenSize;
  if (Platform.isAndroid || Platform.isIOS) {
    final view = PlatformDispatcher.instance.implicitView!;
    final physicalSize = view.physicalSize;
    // If we are in landscape, this padding might not necessarily match what it would be in portrait.  But whatever.
    final padding = view.viewPadding;
    screenSize = Size(
      physicalSize.width - padding.left - padding.right,
      physicalSize.height - padding.top - padding.bottom,
    );
    screenSize = screenSize / view.devicePixelRatio;
  } else {
    final fullScreenSize = settings.screenSize?.size;
    // screenSize setting is external bounds of window.  We need the internal view size, but that isn't available yet,
    // so we just subtract off the window decorations.  These values are for windows, but hopefully mac/linux are relatively similar.
    screenSize = fullScreenSize == null ? null : Size(fullScreenSize.width - 16, fullScreenSize.height - 39);
  }

  if (screenSize == null || screenSize.width <= 0 || screenSize.height <= 0) {
    // Screen size failed to load for some reason, just reset to default
    return DefaultSettings.gridImageSize;
  } else {
    int targetCount;
    double totalSize;
    // Making the migration hinge on the devices current orientation seems questionable, so we attempt to guess the primary layout here.
    // If this device would go into splitscreen in landscape, we will assume that is the primary orientation.
    // Otherwise, we assume the primary orientation is portrait.

    // Normalize to landscape for easier tablet calculations
    screenSize = Size(max(screenSize.height, screenSize.width), min(screenSize.height, screenSize.width));
    if (screenSize.width >= 800 && screenSize.height >= 500 && settings.allowSplitScreen) {
      totalSize = screenSize.width - settings.splitScreenPlayerWidth - 10;
      if (totalSize > screenSize.height) {
        targetCount = settings.contentGridViewCrossAxisCountLandscape!;
      } else {
        targetCount = settings.contentGridViewCrossAxisCountPortrait!;
      }
    } else {
      // This will always be the devices smallest side
      totalSize = screenSize.height;
      targetCount = settings.contentGridViewCrossAxisCountPortrait!;
    }
    if (targetCount < 1 || totalSize < 200) {
      // Something fishy is going on in the sizing calculations.  Reset to default.
      return DefaultSettings.gridImageSize;
    }
    if (settings.showFastScroller) {
      totalSize -= 22;
    }
    // Account for xtra padding added to left of grid.  This could theoretically be smaller, but that shouldn't matter much.
    totalSize -= 10;
    return (totalSize / targetCount).round().clamp(50, 1000);
  }
}

Future<void> _migrateDownloadsFileOwner() async {
  if (!Platform.isAndroid) {
    // Only Android needs this migration
    return;
  }
  if (!FinampSettingsHelper.finampSettings.hasCompletedDownloadsFileOwnerMigration) {
    var downloadsServiceChannel = MethodChannel("fr.nytuo.diapason/downloads_service");
    var downloadLocations = FinampSettingsHelper.finampSettings.downloadLocationsMap;
    var downloadPaths = downloadLocations.values.map((e) => e.currentPath).toList();
    await downloadsServiceChannel.invokeMethod("fixDownloadsFileOwner", <String, dynamic>{
      'download_locations': downloadPaths,
    });
    FinampSetters.setHasCompletedDownloadsFileOwnerMigration(true);
  }
}

/// Migrates the old ThemeMode and Locale Hive box values to FinampSettings fields
Future<void> _migrateThemeModeLocale() async {
  if (!FinampSettingsHelper.finampSettings.hasCompletedThemeModeLocaleMigration) {
    Box<ThemeMode> oldThemeModeBox = await Hive.openBox<ThemeMode>("ThemeMode");
    Box<Locale?> oldLocaleBox = await Hive.openBox<Locale?>("Locale");

    var oldThemeMode = oldThemeModeBox.get("ThemeMode");
    var oldLocale = oldLocaleBox.get("Locale");

    FinampSetters.setThemeMode(oldThemeMode ?? ThemeMode.system);
    FinampSetters.setLocale(oldLocale);

    await oldThemeModeBox.deleteFromDisk();
    await oldLocaleBox.deleteFromDisk();

    FinampSetters.setHasCompletedThemeModeLocaleMigration(true);
  }
}

Future<void> _trustAndroidUserCerts() async {
  // Extend the default security context to trust Android user certificates.
  // This is a workaround for <https://github.com/dart-lang/sdk/issues/50435>.
  // The browser owns TLS on the web; there is no SecurityContext to extend.
  if (kIsWeb) return;
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await FlutterUserCertificatesAndroid().trustAndroidUserCertificates(SecurityContext.defaultContext);
  } catch (e) {
    Logger("AndroidCertTrust").severe("Failed to trust certificates: $e", e);
    GlobalSnackbar.error(GlobalSnackbar.requireL10n.uiFailedToTrustUserCertificates(e));
  }
}

Future<void> _setupFinampUserHelper() async {
  GetIt.instance.registerSingleton(FinampUserHelper());
  if (!FinampSettingsHelper.finampSettings.hasCompletedIsarUserMigration) {
    await GetIt.instance<FinampUserHelper>().migrateFromHive();
    FinampSetters.setHasCompletedIsarUserMigration(true);
  }
  await GetIt.instance<FinampUserHelper>().setAuthHeader();
}

class Finamp extends StatefulWidget {
  const Finamp({super.key});

  @override
  State<Finamp> createState() => _FinampState();
}

class _FinampState extends State<Finamp> with WindowListener {
  static final Logger windowManagerLogger = Logger("WindowManager");
  static final Logger linkHandlingLogger = Logger("LinkHandling");

  StreamSubscription<Uri>? _uriLinkSubscription;

  @override
  void initState() {
    super.initState();

    SchedulerBinding.instance.addPostFrameCallback((_) {
      // app_links has no tvOS implementation; a TV has no links to open the app with anyway.
      if (AppleTvAudioChannel.isSupported) return;
      _uriLinkSubscription = AppLinks().uriLinkStream.listen((uri) async {
        linkHandlingLogger.info("Received link: $uri");

        var state = GlobalSnackbar.navigatorState;
        if (state != null) {
          _handleAppLink(uri, state);
        } else {
          linkHandlingLogger.warning("No context available to handle link");
        }
      });
    });

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      WindowManager.instance.addListener(this);
    }

    if (Platform.isIOS && !AppleTvAudioChannel.isSupported) {
      GetIt.instance<CarPlayHelper>().setupCarplay();
      IosSiriHandler.setup();
      IosWidgetControlHandler.setup();
    }
  }

  void _handleAppLink(Uri uri, NavigatorState state) async {
    final container = GetIt.instance<ProviderContainer>();
    switch (uri.host) {
      case "internal":
        await DesktopRouter.pushNamedOn(state, uri.path);

      case "play":
        switch (uri.pathSegments) {
          case ["surprisemix"]:
            await GetIt.instance<AudioServiceHelper>().startSurpriseMeMix();
          case [String _]:
            final item = await ShareLinks.resolve(uri, container: container);
            if (item == null) {
              GlobalSnackbar.message((c) => c.l10n.uiThatIsnTInYourLibrary);
            } else {
              await GetIt.instance<QueueService>().startSlicePlayback(
                await GetIt.instance<ProviderContainer>().read(
                  getPlayableSliceProvider(item: FinampPlayableDto.fromItem(item), startingOffset: 0).future,
                ),
              );
            }
          case _:
            linkHandlingLogger.warning("Link: $uri could not be deciphered by play handler");
        }

      case "show":
        switch (uri.pathSegments) {
          case [String _]:
            // Also how shared links open: they may come from another device, see ShareLinks.
            final item = await ShareLinks.resolve(uri, container: container);
            if (item == null) {
              GlobalSnackbar.message((c) => c.l10n.uiThatIsnTInYourLibrary);
            } else {
              openItemPage(item, state, showTracks: true);
            }
          case _:
            linkHandlingLogger.warning("Link: $uri could not be deciphered by show handler");
        }

      case _:
        linkHandlingLogger.warning("Link: $uri could not be deciphered");
    }
  }

  @override
  Future<void> dispose() async {
    super.dispose();
    await DiscordRpc.stop().timeout(Duration(milliseconds: 500));
    await _uriLinkSubscription?.cancel();

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      WindowManager.instance.removeListener(this);
    }

    if (Platform.isIOS && !AppleTvAudioChannel.isSupported) {
      GetIt.instance<CarPlayHelper>().disposeCarplay();
    }
  }

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      key: providerScopeKey,
      container: GetIt.instance<ProviderContainer>(),
      child: GestureDetector(
        onTap: () {
          FocusScopeNode currentFocus = FocusScope.of(context, createDependency: false);

          if (!currentFocus.hasPrimaryFocus && currentFocus.focusedChild != null) {
            FocusManager.instance.primaryFocus?.unfocus();
          }
        },
        child: FinampProviderBuilder(child: FinampApp()),
      ),
    );
  }

  @override
  void onWindowEvent(String eventName) async {
    if (eventName == "move" || eventName == "resize") return;

    windowManagerLogger.finer("[WindowManager] onWindowEvent: $eventName");

    if (eventName == "moved" || eventName == "resized") {
      FinampSetters.setScreenSize(ScreenSize.from(await windowManager.getSize(), await windowManager.getPosition()));
      windowManagerLogger.finer("Saved window size and position");
    }
  }

  @override
  void onWindowClose() async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return;
    }

    if (Platform.isWindows || Platform.isLinux) {
      await GetIt.instance<MusicPlayerBackgroundTask>().dispose();
      windowManagerLogger.info("Player disposed.");
    }
  }
}

class FinampApp extends ConsumerWidget {
  const FinampApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final useSystemTheme = ref.watch(finampSettingsProvider.useSystemAccentColor);
    Color? accentColor = ref.watch(
      useSystemTheme ? finampSettingsProvider.systemAccentColor : finampSettingsProvider.accentColor,
    );
    final themeMode = ref.watch(finampSettingsProvider.themeMode);
    final amoledTheme = ref.watch(finampSettingsProvider.amoledTheme);
    final locale = ref.watch(finampSettingsProvider.locale);
    final transitionBuilder = MediaQuery.disableAnimationsOf(context)
        ? PageTransitionsTheme(
            builders: TargetPlatform.values.fold(
              <TargetPlatform, PageTransitionsBuilder>{},
              (previousValue, element) => previousValue..[element] = const NoTransitionPageTransitionsBuilder(),
            ),
          )
        : null;
    final bool desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final snackBarTheme = SnackBarThemeData(
      behavior: desktop ? SnackBarBehavior.floating : null,
      width: desktop ? 440.0 : null,
      elevation: 10.0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12.0))),
      dismissDirection: DismissDirection.horizontal,
    );
    return MaterialApp(
      title: "Diapason",
      routes: {
        SplashScreen.routeName: (context) => const SplashScreen(),
        OnboardingScreen.routeName: (context) => const OnboardingScreen.replay(),
        OnboardingScreen.testRouteName: (context) => const OnboardingScreen.test(),
        LoginScreen.routeName: (context) => const LoginScreen(),
        SourcesSettingsScreen.routeName: (context) => const SourcesSettingsScreen(),
        CacheSettingsScreen.routeName: nativeOnlyRoute((context) => const CacheSettingsScreen()),
        StorageSettingsScreen.routeName: (context) => const StorageSettingsScreen(),
        ScrobblingSettingsScreen.routeName: (context) => const ScrobblingSettingsScreen(),
        DiscordSettingsScreen.routeName: (context) => const DiscordSettingsScreen(),
        TaggerSettingsScreen.routeName: (context) => const TaggerSettingsScreen(),
        PluginsSettingsScreen.routeName: nativeOnlyRoute((context) => const PluginsSettingsScreen()),
        SidecarSettingsScreen.routeName: (context) => const SidecarSettingsScreen(),
        YtDlpSettingsScreen.routeName: nativeOnlyRoute((context) => const YtDlpSettingsScreen()),
        ConnectScreen.routeName: nativeOnlyRoute((context) => const ConnectScreen()),
        WrappedScreen.routeName: (context) => const WrappedScreen(),
        BackupScreen.routeName: nativeOnlyRoute((context) => const BackupScreen()),
        RadioScreen.routeName: (context) => const RadioScreen(),
        CastScreen.routeName: nativeOnlyRoute((context) => const CastScreen()),
        ImportScreen.routeName: nativeOnlyRoute((context) => const ImportScreen()),
        ShortcutsScreen.routeName: (context) => const ShortcutsScreen(),
        TvProfilePickerScreen.routeName: (context) => const TvProfilePickerScreen(),
        TvProfileEditScreen.routeName: (context) =>
            TvProfileEditScreen(profileId: ModalRoute.settingsOf(context)!.arguments as String),
        WatchScreen.routeName: (context) => const WatchScreen(),
        IpodShell.routeName: (context) => const IpodShell(),
        ViewSelector.routeName: (context) => const ViewSelector(),
        MusicScreen.routeName: (context) => const MusicScreen(),
        DesktopShell.routeName: (context) => const DesktopShell(),
        SmartPlaylistsScreen.routeName: (context) => const SmartPlaylistsScreen(),
        AlbumScreen.routeName: (context) => const AlbumScreen(),
        ArtistScreen.routeName: (context) => const ArtistScreen(),
        GenreScreen.routeName: (context) => const GenreScreen(),
        PlayerScreen.routeName: (context) => const PlayerScreen(key: ValueKey(PlayerScreen.routeName)),
        DownloadsScreen.routeName: nativeOnlyRoute((context) => const DownloadsScreen()),
        ActiveDownloadsScreen.routeName: nativeOnlyRoute((context) => const ActiveDownloadsScreen()),
        PlaybackHistoryScreen.routeName: (context) => const PlaybackHistoryScreen(),
        LogsScreen.routeName: (context) => const LogsScreen(),
        QueueRestoreScreen.routeName: (context) => const QueueRestoreScreen(),
        SettingsScreen.routeName: (context) => const SettingsScreen(),
        HomeScreenSettingsScreen.routeName: (context) => const HomeScreenSettingsScreen(),
        TranscodingSettingsScreen.routeName: (context) => const TranscodingSettingsScreen(),
        DownloadsLocationScreen.routeName: nativeOnlyRoute((context) => const DownloadsLocationScreen()),
        DownloadsSettingsScreen.routeName: nativeOnlyRoute((context) => const DownloadsSettingsScreen()),
        AddDownloadLocationScreen.routeName: nativeOnlyRoute((context) => const AddDownloadLocationScreen()),
        PlaybackReportingSettingsScreen.routeName: (context) => const PlaybackReportingSettingsScreen(),
        AudioServiceSettingsScreen.routeName: (context) => const AudioServiceSettingsScreen(),
        VolumeNormalizationSettingsScreen.routeName: (context) => const VolumeNormalizationSettingsScreen(),
        EqualizerSettingsScreen.routeName: (context) => const EqualizerSettingsScreen(),
        HifiSettingsScreen.routeName: (context) => const HifiSettingsScreen(),
        InteractionSettingsScreen.routeName: (context) => const InteractionSettingsScreen(),
        TabsSettingsScreen.routeName: (context) => const TabsSettingsScreen(),
        LayoutSettingsScreen.routeName: (context) => const LayoutSettingsScreen(),
        CustomizationSettingsScreen.routeName: (context) => const CustomizationSettingsScreen(),
        PlayerSettingsScreen.routeName: (context) => const PlayerSettingsScreen(),
        LyricsSettingsScreen.routeName: (context) => const LyricsSettingsScreen(),
        VisualizerSettingsScreen.routeName: (context) => const VisualizerSettingsScreen(),
        LanguageSelectionScreen.routeName: (context) => const LanguageSelectionScreen(),
        AlbumSettingsScreen.routeName: (context) => const AlbumSettingsScreen(),
        ArtistSettingsScreen.routeName: (context) => const ArtistSettingsScreen(),
        GenreSettingsScreen.routeName: (context) => const GenreSettingsScreen(),
        NetworkSettingsScreen.routeName: (context) => const NetworkSettingsScreen(),
        AnalyticsSettingsScreen.routeName: (context) => const AnalyticsSettingsScreen(),
        AccessibilitySettingsScreen.routeName: (context) => const AccessibilitySettingsScreen(),
        PlaylistEditScreen.routeName: (context) =>
            PlaylistEditScreen(playlist: ModalRoute.settingsOf(context)!.arguments as BaseItemDto),
      },
      // `--dart-define=ONBOARDING_TEST=true` opens the setup assistant in test mode at launch.
      initialRoute: const bool.fromEnvironment("ONBOARDING_TEST")
          ? OnboardingScreen.testRouteName
          : SplashScreen.routeName,
      navigatorObservers: [SplitScreenNavigatorObserver(), KeepScreenOnObserver()],
      builder: (BuildContext context, Widget? widget) {
        Widget child = GlobalShortcutManager(child: buildPlayerSplitScreenScaffold(context, widget));
        // Phones and tablets: the app takes the playing album's colours and sits on its ambient background.
        child = MobileAmbientTheme(child: child);
        if (Platform.isMacOS) {
          final media = MediaQuery.of(context);
          child = MediaQuery(
            data: media.copyWith(padding: media.padding.copyWith(top: max(media.padding.top, 28.0))),
            child: child,
          );
        }
        if (DeviceFormFactorDetector.current.isTv) {
          child = TvFocusRing(
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (node, event) {
                final result = tvTextFieldKeyHandler(node, event);
                return result == KeyEventResult.ignored ? tvBarKeyHandler(node, event) : result;
              },
              child: Column(
                children: [
                  Expanded(child: child),
                  const TvNowPlayingStrip(),
                ],
              ),
            ),
          );
        }
        return ZoomBox(zoom: TvZoom.current, child: child);
      },
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: getColorScheme(accentColor, Brightness.light, amoledTheme),
        appBarTheme: const AppBarThemeData(
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarBrightness: Brightness.light,
            statusBarIconBrightness: Brightness.dark,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
        ),
        snackBarTheme: snackBarTheme,
        tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 800)),
        pageTransitionsTheme: transitionBuilder,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: getColorScheme(accentColor, Brightness.dark, amoledTheme),
        snackBarTheme: snackBarTheme,
        pageTransitionsTheme: transitionBuilder,
      ),
      scrollBehavior: FinampScrollBehavior(),
      // Cross-fading the whole app's ThemeData (light/dark, accent) re-lays out every
      // widget each frame and visibly lags; switch instantly instead.
      themeAnimationDuration: Duration.zero,
      themeMode: themeMode,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: (locales, supportedLocales) =>
          basicLocaleListResolution(locales, [const Locale("en")].followedBy(supportedLocales)),
      locale: locale,
      scaffoldMessengerKey: GlobalSnackbar.rawMaterialAppScaffoldKey,
      navigatorKey: GlobalSnackbar.rawMaterialAppNavigatorKey,
    );
  }
}

class FinampErrorApp extends StatelessWidget {
  const FinampErrorApp({super.key, required this.error, this.trace});

  final dynamic error;
  final StackTrace? trace;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Diapason",
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(brightness: Brightness.light, colorScheme: lightColorScheme),
      darkTheme: ThemeData(brightness: Brightness.dark, colorScheme: darkColorScheme),
      supportedLocales: AppLocalizations.supportedLocales,
      home: ErrorScreen(error: error, trace: trace),
      scaffoldMessengerKey: GlobalSnackbar.rawMaterialAppScaffoldKey,
      navigatorKey: GlobalSnackbar.rawMaterialAppNavigatorKey,
    );
  }
}

class ErrorScreen extends StatelessWidget {
  const ErrorScreen({super.key, this.error, this.trace});

  final dynamic error;
  final StackTrace? trace;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Hero(tag: "finamp_logo", child: Image.asset('images/diapason_cropped.png', width: 75, height: 75)),
              const SizedBox(height: 16.0),
              Text.rich(
                TextSpan(
                  text: AppLocalizations.of(context)!.startupErrorTitle,
                  style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w500),
                  children: [
                    TextSpan(
                      text: "\n\n${error.toString()}",
                      style: const TextStyle(
                        fontSize: 14.0,
                        fontWeight: FontWeight.bold,
                        fontFamily: "monospace",
                        color: Colors.red,
                      ),
                    ),
                    if (kDebugMode)
                      WidgetSpan(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8.0,
                            children: [
                              SimpleButton(
                                text: 'Delete FinampSettings',
                                icon: Icons.delete,
                                onPressed: () async {
                                  await Hive.deleteBoxFromDisk("FinampSettings", path: await hiveDirectoryPath());
                                  Gaimon.success();
                                },
                              ),
                              SimpleButton(
                                text: 'Delete Stored Queues',
                                icon: Icons.delete,
                                onPressed: () async {
                                  await Hive.deleteBoxFromDisk("Queues", path: await hiveDirectoryPath());
                                  Gaimon.success();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    TextSpan(
                      text: "\n\n${AppLocalizations.of(context)!.startupErrorCallToAction}",
                      style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w500),
                    ),
                    TextSpan(
                      text: "\n\n${AppLocalizations.of(context)!.startupErrorWorkaround}",
                      style: const TextStyle(fontSize: 10.0),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 10.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CTAMedium(
                    text: AppLocalizations.of(context)!.exportLogs,
                    icon: TablerIcons.file_download,
                    onPressed: () async {
                      final finampLogsHelper = GetIt.instance<FinampLogsHelper>();
                      await finampLogsHelper.exportLogs();
                    },
                  ),
                ],
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [ShareLogsButton(), CopyLogsButton()]),
              SizedBox(height: 10.0),
              if (trace != null)
                Text.rich(
                  TextSpan(
                    text: trace.toString(),
                    style: const TextStyle(fontSize: 10.0, fontFamily: "monospace"),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class FinampScrollBehavior extends MaterialScrollBehavior {
  const FinampScrollBehavior({this.interactive, this.scrollbars = true});

  final bool? interactive;
  final bool scrollbars;

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    if (!scrollbars) {
      return child;
    }
    switch (axisDirectionToAxis(details.direction)) {
      case Axis.horizontal:
        return child;
      case Axis.vertical:
        assert(details.controller != null);
        return Scrollbar(controller: details.controller, interactive: interactive, child: child);
    }
  }
}

class NoTransitionPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoTransitionPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext? context,
    Animation<double> animation,
    Animation<double>? secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

final _providerObserverLogger = Logger("ProviderObserver");

final class FinampProviderObserver extends ProviderObserver {
  @override
  void providerDidFail(ProviderObserverContext context, Object error, StackTrace stackTrace) {
    // A build that was still awaiting when its provider was disposed or rebuilt fails with an UnmountedRefException
    // (Riverpod 3). Nothing is listening to that result any more, so it is not worth telling the user about.
    // Riverpod does not export the type, hence the name check.
    if (error.runtimeType.toString() == "UnmountedRefException") {
      _providerObserverLogger.fine("Ignoring a stale build of ${context.provider}: $error");
      return;
    }
    GlobalSnackbar.error(error);
  }
}

class TestingPathProvider extends PathProviderPlatform {
  static Future<Directory> baseDirectory() async {
    Directory outerDirectory = Directory("integration_test");
    if (!outerDirectory.existsSync()) {
      outerDirectory = await getApplicationCacheDirectory();
    }
    final outerPath = outerDirectory.absolute.path;
    return Directory(path.join(outerPath, "testing"));
  }

  TestingPathProvider(Directory dataDir) {
    basePath = dataDir.absolute.path;
  }

  late final String basePath;

  Future<String> _getPath(String extension) async {
    final directory = Directory(path.join(basePath, extension));
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    return directory.absolute.path;
  }

  @override
  Future<String?> getTemporaryPath() => _getPath("tmp");

  @override
  Future<String?> getApplicationSupportPath() => _getPath("support");

  @override
  Future<String?> getApplicationDocumentsPath() => _getPath("documents");

  @override
  Future<String?> getApplicationCachePath() => _getPath("cache");
}
