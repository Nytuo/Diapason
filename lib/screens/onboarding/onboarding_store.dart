import 'dart:async';

import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/login_screen.dart';
import 'package:diapason/screens/onboarding/onboarding_prefs.dart';
import 'package:diapason/services/album_colors_prefs.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:diapason/services/youtube/local_ytdlp_service.dart';
import 'package:diapason/services/youtube/ytdlp_installer.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:diapason/services/backup/backup_service.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/services/scrobbling/listenbrainz_client.dart';
import 'package:diapason/services/tag_editor/sidecar/tag_sidecar_client.dart';
import 'package:diapason/services/updater_prefs.dart';
import 'package:diapason/services/sidecar/sidecar_client.dart';
import 'package:diapason/services/sidecar/sidecar_discovery_service.dart';
import 'package:diapason/services/youtube/youtube_availability.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

/// One choice the assistant offers: how to read and write it in the real app, and where test mode starts from.
/// Test mode only ever uses [fallback]; it never calls [read] or [write].
class Pref<T> {
  const Pref(this.id, {required this.fallback, required this.read, required this.write});

  final String id;
  final T fallback;
  final T Function() read;
  final void Function(T value) write;
}

FinampSettings get _settings => FinampSettingsHelper.finampSettings;

void _refreshNotification() {
  if (GetIt.instance.isRegistered<MusicPlayerBackgroundTask>()) {
    unawaited(GetIt.instance<MusicPlayerBackgroundTask>().refreshPlaybackStateAndMediaNotification());
  }
}

bool? _autoUpdate;

/// Every setting the assistant touches.
abstract final class Prefs {
  static final locale = Pref<Locale?>(
    "locale",
    fallback: null,
    read: () => _settings.locale,
    write: FinampSetters.setLocale,
  );
  static final themeMode = Pref<ThemeMode>(
    "themeMode",
    fallback: ThemeMode.system,
    read: () => _settings.themeMode,
    write: FinampSetters.setThemeMode,
  );
  static final accent = Pref<Color?>(
    "accent",
    fallback: null,
    read: () => _settings.accentColor,
    write: (color) {
      // A chosen colour would be hidden behind the system's.
      FinampSetters.setUseSystemAccentColor(false);
      FinampSetters.setAccentColor(color);
    },
  );
  static final amoled = Pref<bool>(
    "amoled",
    fallback: false,
    read: () => _settings.amoledTheme,
    write: FinampSetters.setAmoledTheme,
  );
  static final ambient = Pref<String>(
    "ambient",
    fallback: DefaultSettings.desktopAmbientMode,
    read: () => _settings.desktopAmbientMode,
    write: FinampSetters.setDesktopAmbientMode,
  );
  static final reduceEffects = Pref<bool>(
    "reduceEffects",
    fallback: false,
    read: () => _settings.desktopReduceEffects,
    write: FinampSetters.setDesktopReduceEffects,
  );
  static final homeSections = Pref<List<HomeScreenSectionConfiguration>>(
    "homeSections",
    fallback: DefaultSettings.homeScreenConfiguration.sections,
    read: () => _settings.homeScreenConfiguration.sections,
    write: (sections) =>
        FinampSetters.setHomeScreenConfiguration(_settings.homeScreenConfiguration.copyWith(sections: sections)),
  );
  static final homeLayout = Pref<HomeLayout>(
    "homeLayout",
    fallback: HomeLayout.suggestions(DefaultSettings.homeScreenConfiguration.sections.length),
    read: () => RecommendationPrefs.layoutFor(_settings.homeScreenConfiguration),
    write: (layout) => unawaited(GetIt.instance<ProviderContainer>().read(homeLayoutProvider.notifier).set(layout)),
  );
  static final albumColors = Pref<bool>(
    "albumColors",
    fallback: true,
    read: () => AlbumColorsPrefs.enabled,
    write: (on) => unawaited(GetIt.instance<ProviderContainer>().read(albumColorsProvider.notifier).set(on)),
  );
  static final discovery = Pref<DiscoveryLevel>(
    "discovery",
    fallback: DiscoveryLevel.balanced,
    read: () => RecommendationPrefs.discovery,
    write: (level) => unawaited(GetIt.instance<ProviderContainer>().read(discoveryLevelProvider.notifier).set(level)),
  );
  static final grid = Pref<bool>(
    "grid",
    fallback: true,
    read: () => _settings.contentViewType == ContentViewType.grid,
    write: (grid) => FinampSetters.setContentViewType(grid ? ContentViewType.grid : ContentViewType.list),
  );
  static final waveform = Pref<bool>(
    "waveform",
    fallback: DefaultSettings.waveformSeekBar,
    read: () => _settings.waveformSeekBar,
    write: FinampSetters.setWaveformSeekBar,
  );
  static final spectrum = Pref<bool>(
    "spectrum",
    fallback: DefaultSettings.visualizerEnabled,
    read: () => _settings.visualizerEnabled,
    write: FinampSetters.setVisualizerEnabled,
  );
  static final spectrumStyle = Pref<VisualizerStyle>(
    "spectrumStyle",
    fallback: DefaultSettings.visualizerStyle,
    read: () => _settings.visualizerStyle,
    write: FinampSetters.setVisualizerStyle,
  );
  static final bigCover = Pref<bool>(
    "bigCover",
    fallback: DefaultSettings.desktopBigCoverArt,
    read: () => _settings.desktopBigCoverArt,
    write: FinampSetters.setDesktopBigCoverArt,
  );
  static final barProgress = Pref<bool>(
    "barProgress",
    fallback: DefaultSettings.showProgressOnNowPlayingBar,
    read: () => _settings.showProgressOnNowPlayingBar,
    write: FinampSetters.setShowProgressOnNowPlayingBar,
  );
  static final featureChips = Pref<bool>(
    "featureChips",
    fallback: true,
    read: () => _settings.featureChipsConfiguration.enabled,
    write: (on) =>
        FinampSetters.setFeatureChipsConfiguration(_settings.featureChipsConfiguration.copyWith(enabled: on)),
  );
  static final hideBottomActions = Pref<bool>(
    "hideBottomActions",
    fallback: DefaultSettings.hidePlayerBottomActions,
    read: () => _settings.hidePlayerBottomActions,
    write: FinampSetters.setHidePlayerBottomActions,
  );
  static final notifShuffle = Pref<bool>(
    "notifShuffle",
    fallback: DefaultSettings.showShuffleButtonOnMediaNotification,
    read: () => _settings.showShuffleButtonOnMediaNotification,
    write: (v) {
      FinampSetters.setShowShuffleButtonOnMediaNotification(v);
      _refreshNotification();
    },
  );
  static final notifFavorite = Pref<bool>(
    "notifFavorite",
    fallback: DefaultSettings.showFavoriteButtonOnMediaNotification,
    read: () => _settings.showFavoriteButtonOnMediaNotification,
    write: (v) {
      FinampSetters.setShowFavoriteButtonOnMediaNotification(v);
      _refreshNotification();
    },
  );
  static final notifStop = Pref<bool>(
    "notifStop",
    fallback: DefaultSettings.showStopButtonOnMediaNotification,
    read: () => _settings.showStopButtonOnMediaNotification,
    write: (v) {
      FinampSetters.setShowStopButtonOnMediaNotification(v);
      _refreshNotification();
    },
  );
  static final notifSeek = Pref<bool>(
    "notifSeek",
    fallback: DefaultSettings.showSeekControlsOnMediaNotification,
    read: () => _settings.showSeekControlsOnMediaNotification,
    write: (v) {
      FinampSetters.setShowSeekControlsOnMediaNotification(v);
      _refreshNotification();
    },
  );
  static final crossfade = Pref<int>(
    "crossfade",
    fallback: DefaultSettings.crossfadeSeconds,
    read: () => _settings.crossfadeSeconds,
    write: FinampSetters.setCrossfadeSeconds,
  );
  static final normalize = Pref<bool>(
    "normalize",
    fallback: DefaultSettings.volumeNormalizationActive,
    read: () => _settings.volumeNormalizationActive,
    write: FinampSetters.setVolumeNormalizationActive,
  );
  static final autoRadio = Pref<bool>(
    "autoRadio",
    fallback: DefaultSettings.autoRadioEnabled,
    read: () => _settings.autoRadioEnabled,
    write: FinampSetters.setAutoRadioEnabled,
  );
  static final animatedLyrics = Pref<bool>(
    "animatedLyrics",
    fallback: DefaultSettings.lyricsAppleStyle,
    read: () => _settings.lyricsAppleStyle,
    write: FinampSetters.setLyricsAppleStyle,
  );
  static final wordLyrics = Pref<bool>(
    "wordLyrics",
    fallback: DefaultSettings.wordSyncedLyricsEnabled,
    read: () => _settings.wordSyncedLyricsEnabled,
    write: FinampSetters.setWordSyncedLyricsEnabled,
  );
  static final netease = Pref<bool>(
    "netease",
    fallback: DefaultSettings.neteaseLyricsEnabled,
    read: () => _settings.neteaseLyricsEnabled,
    write: FinampSetters.setNeteaseLyricsEnabled,
  );
  static final discord = Pref<bool>(
    "discord",
    fallback: DefaultSettings.rpcEnabled,
    read: () => _settings.rpcEnabled,
    write: FinampSetters.setRpcEnabled,
  );
  static final discordIcon = Pref<DiscordRpcIcon>(
    "discordIcon",
    fallback: DefaultSettings.rpcIcon,
    read: () => _settings.rpcIcon,
    write: FinampSetters.setRpcIcon,
  );
  static final analytics = Pref<bool>(
    "analytics",
    fallback: false,
    read: () => _settings.analyticsEnabled,
    write: FinampSetters.setAnalyticsEnabled,
  );
  static final bugReports = Pref<bool>(
    "bugReports",
    fallback: false,
    read: () => _settings.bugReportsEnabled,
    write: FinampSetters.setBugReportsEnabled,
  );
  static final autoUpdate = Pref<bool>(
    "autoUpdate",
    fallback: true,
    read: () => _autoUpdate ?? true,
    write: (v) {
      _autoUpdate = v;
      unawaited(UpdaterPrefs.setAutoCheckEnabled(v));
    },
  );
  static final listenBrainzToken = Pref<String>(
    "listenBrainzToken",
    fallback: "",
    read: () => _settings.listenBrainzToken,
    write: FinampSetters.setListenBrainzToken,
  );
  static final sidecarUrl = Pref<String>(
    "sidecarUrl",
    fallback: "",
    read: () => _settings.sidecarUrl,
    write: FinampSetters.setSidecarUrl,
  );
  static final sidecarLocalUrl = Pref<String>(
    "sidecarLocalUrl",
    fallback: "",
    read: () => _settings.sidecarLocalUrl,
    write: FinampSetters.setSidecarLocalUrl,
  );
  static final sidecarToken = Pref<String>(
    "sidecarToken",
    fallback: "",
    read: () => _settings.sidecarToken,
    write: FinampSetters.setSidecarToken,
  );
}

/// How a check or connection went; [message] is the server's or the system's own wording, if any.
class Outcome {
  const Outcome(this.ok, [this.message]);

  final bool ok;
  final String? message;
}

/// A backup picked for restoring.
class PickedBackup {
  const PickedBackup({required this.name, required this.bytes, this.created, this.includesSignIns = true});

  final String name;
  final Uint8List bytes;
  final DateTime? created;
  final bool includesSignIns;
}

/// Everything the setup assistant can see and change. The assistant talks to nothing else, so swapping the live
/// store for [SandboxOnboardingStore] guarantees that nothing real is read, saved or contacted.
abstract class OnboardingStore extends ChangeNotifier {
  bool get isSandbox;

  T read<T>(Pref<T> pref);

  void write<T>(Pref<T> pref, T value) {
    store(pref, value);
    notifyListeners();
  }

  @protected
  void store<T>(Pref<T> pref, T value);

  /// The step to open at, when picking up where the assistant was left.
  String? get resumeStep => null;

  void rememberStep(String id) {}

  Future<void> prepare() async {}

  // Sources
  List<MediaSourceConfig> get sources;
  SourceProbe get probe;
  Future<void> addSource(MediaSourceConfig config);
  Future<void> removeSource(String sourceId);

  /// Jellyfin signs in through its own flow.
  Future<void> signInToJellyfin(BuildContext context);

  // Backup
  Future<PickedBackup?> pickBackup();
  Future<BackupRestoreReport> restoreBackup(PickedBackup backup);

  // Sidecar
  ValueListenable<List<DiscoveredSidecar>> get sidecars;
  Future<void> startSidecarSearch();
  Future<void> stopSidecarSearch();
  Future<Outcome> testSidecar();
  Future<Outcome> pairSidecar(DiscoveredSidecar sidecar);

  // Tag writer
  Future<TaggerSettings> taggerSettings(String sourceId);
  Future<Outcome> saveTagger(String sourceId, TaggerSettings settings);

  Future<Outcome> checkListenBrainz(String token);

  // Local yt-dlp
  /// Whether this device can run yt-dlp itself.
  bool get ytdlpSupported;
  ValueListenable<LocalYtDlpStatus> get ytdlp;
  Future<void> installYtDlp({
    required bool jsRuntime,
    required void Function(List<InstallStep>) onUpdate,
    InstallCancel? cancel,
  });

  /// Lets the listener point at a yt-dlp they already have.
  Future<Outcome?> useExistingYtDlp();

  /// Opens one of the app's settings pages; false where that isn't possible.
  Future<bool> openPage(BuildContext context, String routeName);

  /// Ends the assistant for good.
  Future<void> finish();
}

/// The real app.
class LiveOnboardingStore extends OnboardingStore {
  LiveOnboardingStore({this.firstRun = false});

  /// The first launch, rather than a replay from Settings.
  final bool firstRun;

  SidecarDiscoveryService? _discovery;
  static final _noSidecars = ValueNotifier<List<DiscoveredSidecar>>(const []);

  @override
  bool get isSandbox => false;

  @override
  T read<T>(Pref<T> pref) => pref.read();

  @override
  void store<T>(Pref<T> pref, T value) => pref.write(value);

  @override
  String? get resumeStep => OnboardingPrefs.pending ? OnboardingPrefs.step : null;

  @override
  void rememberStep(String id) {
    if (firstRun || OnboardingPrefs.pending) {
      unawaited(OnboardingPrefs.setPending(true));
      unawaited(OnboardingPrefs.setStep(id));
    }
  }

  @override
  Future<void> prepare() async {
    _autoUpdate = await UpdaterPrefs.isAutoCheckEnabled();
    await RecommendationPrefs.load();
  }

  MediaSourceService get _sources => GetIt.instance<MediaSourceService>();

  @override
  List<MediaSourceConfig> get sources => GetIt.instance<BackendRegistry>().configured.map((b) => b.config).toList();

  @override
  SourceProbe get probe => SourceProbe(newId: _sources.newSourceId, test: _sources.testConnection);

  @override
  Future<void> addSource(MediaSourceConfig config) async {
    await _sources.addSource(config);
    notifyListeners();
  }

  @override
  Future<void> removeSource(String sourceId) async {
    await _sources.removeSource(sourceId);
    notifyListeners();
  }

  @override
  Future<void> signInToJellyfin(BuildContext context) async {
    // The Jellyfin flow ends on the library chooser, which leads back to the start screen: come back here then.
    await OnboardingPrefs.setPending(true);
    await OnboardingPrefs.setStep("sources");
    if (!context.mounted) return;
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: (_) => const LoginScreen(jellyfinOnly: true)));
    notifyListeners();
  }

  @override
  Future<PickedBackup?> pickBackup() async {
    final file = await FilePicker.pickFile(dialogTitle: GlobalSnackbar.requireL10n.backupPickTitle);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final info = BackupService.parse(bytes);
    return PickedBackup(
      name: file.name,
      bytes: bytes,
      created: DateTime.tryParse(info["createdAt"] as String? ?? "")?.toLocal(),
      includesSignIns: info["includesSignIns"] == true,
    );
  }

  @override
  Future<BackupRestoreReport> restoreBackup(PickedBackup backup) async {
    final report = await BackupService().restore(backup.bytes);
    notifyListeners();
    return report;
  }

  @override
  ValueListenable<List<DiscoveredSidecar>> get sidecars => _discovery?.devices ?? _noSidecars;

  @override
  Future<void> startSidecarSearch() async {
    final created = _discovery == null;
    final discovery = _discovery ??= SidecarDiscoveryService();
    // Asked for while the step is being built: tell the listeners once that is over.
    await Future<void>.value();
    if (created) notifyListeners();
    await discovery.start();
  }

  @override
  Future<void> stopSidecarSearch() async => _discovery?.stop();

  @override
  Future<Outcome> testSidecar() async {
    FinampSetters.setSidecarEnabled(read(Prefs.sidecarUrl).isNotEmpty || read(Prefs.sidecarLocalUrl).isNotEmpty);
    final capabilities = await GetIt.instance<SidecarClient>().capabilities();
    if (GetIt.instance.isRegistered<YouTubeAvailability>()) {
      await GetIt.instance<YouTubeAvailability>().refresh();
    }
    return Outcome(capabilities.problem == null, capabilities.problem);
  }

  @override
  Future<Outcome> pairSidecar(DiscoveredSidecar sidecar) async {
    write(Prefs.sidecarLocalUrl, sidecar.baseUrl);
    if (read(Prefs.sidecarUrl) == sidecar.baseUrl) write(Prefs.sidecarUrl, "");
    FinampSetters.setSidecarEnabled(true);
    if (!sidecar.canPair) return testSidecar();
    try {
      final paired = await GetIt.instance<SidecarClient>().pair(sidecar.baseUrl, "Diapason");
      write(Prefs.sidecarToken, paired.token);
      final public = paired.publicUrl;
      if (public != null && read(Prefs.sidecarUrl).isEmpty) write(Prefs.sidecarUrl, public);
      return testSidecar();
    } catch (e) {
      return Outcome(false, "$e");
    }
  }

  @override
  Future<TaggerSettings> taggerSettings(String sourceId) => TaggerSettings.load(sourceId);

  @override
  Future<Outcome> saveTagger(String sourceId, TaggerSettings settings) async {
    await settings.save(sourceId);
    try {
      final readOnly = await TaggerClient(settings).check();
      return Outcome(true, readOnly ? GlobalSnackbar.requireL10n.taggerOkReadOnly : null);
    } catch (e) {
      return Outcome(false, "$e");
    }
  }

  @override
  Future<Outcome> checkListenBrainz(String token) async {
    final valid = await ListenBrainzClient().validateToken(token);
    if (valid) write(Prefs.listenBrainzToken, token);
    return Outcome(valid);
  }

  LocalYtDlpService get _ytdlpService => GetIt.instance<LocalYtDlpService>();

  @override
  bool get ytdlpSupported => LocalYtDlpService.supported;

  @override
  ValueListenable<LocalYtDlpStatus> get ytdlp => _ytdlpService.status;

  @override
  Future<void> installYtDlp({
    required bool jsRuntime,
    required void Function(List<InstallStep>) onUpdate,
    InstallCancel? cancel,
  }) async {
    await _ytdlpService.installer.install(ytdlp: true, jsRuntime: jsRuntime, onUpdate: onUpdate, cancel: cancel);
    await _ytdlpService.refresh();
    await GetIt.instance<YouTubeAvailability>().refresh();
  }

  @override
  Future<Outcome?> useExistingYtDlp() async {
    final file = await FilePicker.pickFile(dialogTitle: GlobalSnackbar.requireL10n.ytdlpPickBinary);
    final path = file?.path;
    if (path == null) return null;
    await _ytdlpService.saveConfig(_ytdlpService.config.value.clone()..customBinaryPath = path);
    await GetIt.instance<YouTubeAvailability>().refresh();
    final status = _ytdlpService.status.value;
    return Outcome(
      status.isReady,
      status.isReady ? null : status.problem ?? GlobalSnackbar.requireL10n.ytdlpInstallBadFile,
    );
  }

  @override
  Future<bool> openPage(BuildContext context, String routeName) async {
    await Navigator.of(context, rootNavigator: true).pushNamed<void>(routeName);
    notifyListeners();
    return true;
  }

  @override
  Future<void> finish() async {
    // The assistant asked already.
    FinampSetters.setAnalyticsPromptShown(true);
    await OnboardingPrefs.complete();
  }

  @override
  void dispose() {
    unawaited(_discovery?.stop() ?? Future<void>.value());
    super.dispose();
  }
}

/// Test mode: everything lives in memory, connections are pretend, and no part of the real app is involved. An
/// address containing "fail" behaves like a server that doesn't answer.
class SandboxOnboardingStore extends OnboardingStore {
  SandboxOnboardingStore({this.delay = const Duration(milliseconds: 700)});

  /// How long a pretend network call takes, so spinners and transitions can be seen.
  final Duration delay;

  final _values = <String, Object?>{};
  final _sources = <MediaSourceConfig>[];
  final _taggers = <String, TaggerSettings>{};
  final _sidecars = ValueNotifier<List<DiscoveredSidecar>>(const []);
  int _ids = 0;

  /// Set once the assistant ran to its end.
  bool finished = false;

  @override
  bool get isSandbox => true;

  @override
  T read<T>(Pref<T> pref) => _values.containsKey(pref.id) ? _values[pref.id] as T : pref.fallback;

  @override
  void store<T>(Pref<T> pref, T value) => _values[pref.id] = value;

  Future<void> _wait() => Future<void>.delayed(delay);

  static bool _fails(String address) => address.toLowerCase().contains("fail");

  @override
  List<MediaSourceConfig> get sources => List.unmodifiable(_sources);

  @override
  SourceProbe get probe => SourceProbe(
    newId: (kind) => "test-${kind.name}-${++_ids}",
    test: (config) async {
      await _wait();
      return !_fails(config.publicAddress);
    },
  );

  @override
  Future<void> addSource(MediaSourceConfig config) async {
    _sources.add(config);
    notifyListeners();
  }

  @override
  Future<void> removeSource(String sourceId) async {
    _sources.removeWhere((s) => s.sourceId == sourceId);
    notifyListeners();
  }

  @override
  Future<void> signInToJellyfin(BuildContext context) => addSource(
    MediaSourceConfig(
      sourceId: probe.newId(MediaSourceKind.jellyfin),
      kind: MediaSourceKind.jellyfin,
      name: "Jellyfin",
    ),
  );

  @override
  Future<PickedBackup?> pickBackup() async {
    await _wait();
    return PickedBackup(
      name: GlobalSnackbar.requireL10n.onbRestoreDemoName,
      bytes: Uint8List(0),
      created: DateTime(2026, 1, 15),
      includesSignIns: false,
    );
  }

  @override
  Future<BackupRestoreReport> restoreBackup(PickedBackup backup) async {
    await _wait();
    await addSource(
      MediaSourceConfig(sourceId: probe.newId(MediaSourceKind.subsonic), kind: MediaSourceKind.subsonic, name: "Demo"),
    );
    return BackupRestoreReport()
      ..settingsRestored = true
      ..sourcesAdded = 1
      ..pins = 3;
  }

  @override
  ValueListenable<List<DiscoveredSidecar>> get sidecars => _sidecars;

  @override
  Future<void> startSidecarSearch() async {
    await _wait();
    _sidecars.value = const [
      DiscoveredSidecar(name: "Demo sidecar", baseUrl: "http://demo.local:8688", canPair: true, tls: false),
    ];
  }

  @override
  Future<void> stopSidecarSearch() async {}

  @override
  Future<Outcome> testSidecar() async {
    await _wait();
    final address = "${read(Prefs.sidecarUrl)}${read(Prefs.sidecarLocalUrl)}";
    return _fails(address) ? Outcome(false, GlobalSnackbar.requireL10n.onbDemoError) : const Outcome(true);
  }

  @override
  Future<Outcome> pairSidecar(DiscoveredSidecar sidecar) async {
    write(Prefs.sidecarLocalUrl, sidecar.baseUrl);
    write(Prefs.sidecarToken, "test-token");
    await _wait();
    return const Outcome(true);
  }

  @override
  Future<TaggerSettings> taggerSettings(String sourceId) async => _taggers[sourceId] ?? const TaggerSettings();

  @override
  Future<Outcome> saveTagger(String sourceId, TaggerSettings settings) async {
    _taggers[sourceId] = settings;
    await _wait();
    return _fails(settings.url) ? Outcome(false, GlobalSnackbar.requireL10n.onbDemoError) : const Outcome(true);
  }

  @override
  Future<Outcome> checkListenBrainz(String token) async {
    await _wait();
    final ok = !_fails(token);
    if (ok) write(Prefs.listenBrainzToken, token);
    return Outcome(ok);
  }

  final _ytdlp = ValueNotifier(const LocalYtDlpStatus(state: LocalYtDlpState.notInstalled));

  static const _pretendYtDlp = LocalYtDlpStatus(state: LocalYtDlpState.ready, version: "test");

  @override
  bool get ytdlpSupported => true;

  @override
  ValueListenable<LocalYtDlpStatus> get ytdlp => _ytdlp;

  @override
  Future<void> installYtDlp({
    required bool jsRuntime,
    required void Function(List<InstallStep>) onUpdate,
    InstallCancel? cancel,
  }) async {
    final steps = [InstallStep("yt-dlp"), if (jsRuntime) InstallStep("Deno")];
    for (final step in steps) {
      step.state = InstallStepState.running;
      onUpdate(List.of(steps));
      await _wait();
      if (cancel?.cancelled ?? false) throw InstallCancelled();
      step.state = InstallStepState.done;
      onUpdate(List.of(steps));
    }
    _ytdlp.value = _pretendYtDlp;
  }

  @override
  Future<Outcome?> useExistingYtDlp() async {
    await _wait();
    _ytdlp.value = _pretendYtDlp;
    return const Outcome(true);
  }

  @override
  Future<bool> openPage(BuildContext context, String routeName) async => false;

  @override
  Future<void> finish() async => finished = true;
}
