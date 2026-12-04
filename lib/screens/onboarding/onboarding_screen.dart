import 'dart:async';
import 'dart:ui';

import 'package:diapason/color_schemes.g.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/desktop/desktop_ambient_background.dart';
import 'package:diapason/screens/desktop/desktop_kit.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/onboarding/onboarding_music.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:get_it/get_it.dart';
import 'package:diapason/screens/onboarding/onboarding_steps.dart';
import 'package:diapason/screens/onboarding/onboarding_store.dart';
import 'package:diapason/screens/onboarding/onboarding_widgets.dart';
import 'package:diapason/screens/splash_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:window_manager/window_manager.dart';

class _Step {
  const _Step(this.id, this.icon, this.title, this.body, this.build);

  final String id;
  final IconData icon;
  final String Function(AppLocalizations l10n) title;
  final String Function(AppLocalizations l10n) body;
  final Widget Function(OnboardingStore store, OnboardingMusic music, VoidCallback finishNow) build;
}

/// The guided setup: one thing at a time, from restoring a backup to the finishing touches.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.createStore, this.firstRun = false});

  /// The assistant of a fresh install.
  const OnboardingScreen.firstRun({super.key}) : createStore = _firstRunStore, firstRun = true;

  /// Run again from Settings.
  const OnboardingScreen.replay({super.key}) : createStore = _replayStore, firstRun = false;

  /// Test mode: nothing is saved and nothing real is touched.
  const OnboardingScreen.test({super.key}) : createStore = _testStore, firstRun = false;

  static const routeName = "/onboarding";
  static const testRouteName = "onboarding-test";

  static OnboardingStore _firstRunStore() => LiveOnboardingStore(firstRun: true);
  static OnboardingStore _replayStore() => LiveOnboardingStore();
  static OnboardingStore _testStore() => SandboxOnboardingStore();

  final OnboardingStore Function() createStore;

  /// There is nowhere to go back to: leaving means skipping the setup.
  final bool firstRun;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with SingleTickerProviderStateMixin {
  late final OnboardingStore _store = widget.createStore();
  late final OnboardingMusic _music = OnboardingMusic.create();
  final _anchors = Anchors();
  final _stage = GlobalKey();

  /// The logo travelling between the welcome page and its place in the sidebar.
  late final AnimationController _flight;
  (Rect, Rect)? _flightPath;
  bool _flying = false;
  late String _current = _store.resumeStep ?? "welcome";
  bool _forward = true;
  bool _ready = false;
  bool _leaving = false;
  final _visited = <String>{"welcome"};

  static final List<_Step> _all = [
    _Step(
      "welcome",
      TablerIcons.music_heart,
      (l) => l.onbWelcomeTitle,
      (l) => l.onbWelcomeBody,
      (s, m, _) => WelcomeStep(store: s, music: m),
    ),
    _Step(
      "restore",
      TablerIcons.restore,
      (l) => l.onbRestoreTitle,
      (l) => l.onbRestoreBody,
      (s, _, finish) => RestoreStep(store: s, onFinishNow: finish),
    ),
    _Step(
      "sources",
      TablerIcons.server,
      (l) => l.onbSourcesTitle,
      (l) => l.onbSourcesBody,
      (s, _, _) => SourcesStep(store: s),
    ),
    _Step(
      "sidecar",
      TablerIcons.cloud_upload,
      (l) => l.onbSidecarTitle,
      (l) => l.onbSidecarBody,
      (s, _, _) => SidecarStep(store: s),
    ),
    _Step(
      "tagger",
      TablerIcons.tags,
      (l) => l.onbTaggerTitle,
      (l) => l.onbTaggerBody,
      (s, _, _) => TaggerStep(store: s),
    ),
    _Step(
      "theme",
      TablerIcons.palette,
      (l) => l.onbThemeTitle,
      (l) => l.onbThemeBody,
      (s, _, _) => ThemeStep(store: s),
    ),
    _Step("home", TablerIcons.home_heart, (l) => l.onbHomeTitle, (l) => l.onbHomeBody, (s, _, _) => HomeStep(store: s)),
    _Step(
      "controls",
      TablerIcons.player_play,
      (l) => l.onbBarTitle,
      (l) => l.onbBarBody,
      (s, m, _) => ControlBarStep(store: s, music: m),
    ),
    _Step(
      "sound",
      TablerIcons.headphones,
      (l) => l.onbSoundTitle,
      (l) => l.onbSoundBody,
      (s, _, _) => SoundStep(store: s),
    ),
    _Step(
      "ytdlp",
      TablerIcons.brand_youtube,
      (l) => l.onbYtTitle,
      (l) => l.onbYtBody,
      (s, _, _) => YtDlpStep(store: s),
    ),
    _Step(
      "online",
      TablerIcons.world_heart,
      (l) => l.onbOnlineTitle,
      (l) => l.onbOnlineBody,
      (s, _, _) => OnlineStep(store: s),
    ),
    _Step(
      "discord",
      TablerIcons.brand_discord,
      (l) => l.onbDiscordTitle,
      (l) => l.onbDiscordBody,
      (s, _, _) => DiscordStep(store: s),
    ),
    _Step(
      "privacy",
      TablerIcons.shield_check,
      (l) => l.onbPrivacyTitle,
      (l) => l.onbPrivacyBody,
      (s, _, _) => PrivacyStep(store: s),
    ),
    _Step("done", TablerIcons.confetti, (l) => l.onbDoneTitle, (l) => l.onbDoneBody, (s, _, _) => DoneStep(store: s)),
  ];

  /// The steps that apply to this device and these sources.
  List<_Step> get _steps => _all.where((step) {
    return switch (step.id) {
      "restore" || "sidecar" => !kIsWeb,
      "tagger" => _store.sources.any((s) => s.kind == MediaSourceKind.subsonic),
      "discord" => onDesktop,
      // A TV has no player bar to set up.
      "controls" => !DeviceFormFactorDetector.current.isTv,
      "ytdlp" => onDesktop && _store.ytdlpSupported,
      _ => true,
    };
  }).toList();

  @override
  void initState() {
    super.initState();
    _flight = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
    unawaited(
      _store.prepare().whenComplete(() {
        if (!mounted) return;
        setState(() => _ready = true);
        _store.rememberStep(_current);
      }),
    );
    // Someone already listening to something isn't talked over.
    final busy =
        GetIt.instance.isRegistered<MusicPlayerBackgroundTask>() &&
        GetIt.instance<MusicPlayerBackgroundTask>().playbackState.value.playing;
    unawaited(_music.start(autoplay: !busy));
  }

  /// The mute button that follows the song onto whatever opens over the assistant (a sign-in, a settings page).
  OverlayEntry? _floatingSound;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    // The overlay can't be changed while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _floatSound(covered);
    });
  }

  void _floatSound(bool show) {
    if (!show) {
      _removeFloatingSound();
      return;
    }
    if (_floatingSound != null) return;
    final entry = _floatingSound = OverlayEntry(
      builder: (context) => PositionedDirectional(
        start: 12,
        bottom: 12 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom,
        child: _soundButton(const ValueKey("onboarding-sound-floating"), floating: true),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void _removeFloatingSound() {
    _floatingSound?.remove();
    _floatingSound?.dispose();
    _floatingSound = null;
  }

  Widget _soundButton(Key key, {bool floating = false}) => ListenableBuilder(
    listenable: _music,
    builder: (context, _) {
      final audible = _music.playing && !_music.muted;
      final label = audible ? context.l10n.onbMute : context.l10n.onbUnmute;
      final icon = Icon(audible ? TablerIcons.volume : TablerIcons.volume_off);
      return floating
          // Not a tooltip: the root overlay is no place to open one from.
          ? Semantics(
              label: label,
              child: IconButton.filled(key: key, icon: icon, onPressed: _music.toggleMute),
            )
          : IconButton.filledTonal(key: key, iconSize: 20, tooltip: label, icon: icon, onPressed: _music.toggleMute);
    },
  );

  @override
  void dispose() {
    _removeFloatingSound();
    _flight.dispose();
    _music.dispose();
    _store.dispose();
    super.dispose();
  }

  void _goTo(String id) {
    final steps = _steps;
    final from = steps.indexWhere((s) => s.id == _current);
    final to = steps.indexWhere((s) => s.id == id);
    if (to < 0 || id == _current) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final leavingWelcome = _current == "welcome";
    final flies = (leavingWelcome || id == "welcome") && !MediaQuery.disableAnimationsOf(context);
    final start = flies ? _brandRect(leavingWelcome ? "brandHero" : "brandDock") : null;
    setState(() {
      _forward = to > from;
      _current = id;
      _visited.add(id);
      _flightPath = null;
      _flying = start != null;
    });
    if (start != null) {
      // Where it lands is known once the new page is laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final end = _brandRect(leavingWelcome ? "brandDock" : "brandHero");
        if (end == null) {
          setState(() => _flying = false);
          return;
        }
        setState(() => _flightPath = (start, end));
        _flight.forward(from: 0).whenComplete(() {
          if (mounted) setState(() => _flying = false);
        });
      });
    }
    _store.rememberStep(id);
  }

  Rect? _brandRect(String name) => _anchors.rectOf(name, _stage.currentContext?.findRenderObject());

  void _move(int delta) {
    final steps = _steps;
    final index = steps.indexWhere((s) => s.id == _current);
    final next = index + delta;
    if (next >= 0 && next < steps.length) _goTo(steps[next].id);
  }

  Future<void> _end() async {
    if (_leaving) return;
    _leaving = true;
    await _store.finish();
    if (mounted) _leave();
  }

  void _leave() {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (!widget.firstRun && navigator.canPop()) {
      navigator.pop();
    } else {
      unawaited(navigator.pushNamedAndRemoveUntil<void>(SplashScreen.routeName, (_) => false));
    }
  }

  /// Test mode paints its own theme from the choices made, as the app's real one stays untouched.
  ThemeData _theme(BuildContext context) {
    final base = Theme.of(context);
    if (!_store.isSandbox) return base;
    final brightness = switch (_store.read(Prefs.themeMode)) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    return ThemeData(
      brightness: brightness,
      colorScheme: getColorScheme(_store.read(Prefs.accent), brightness, _store.read(Prefs.amoled)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        if (!_ready) {
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              actions: [_soundButton(const ValueKey("onboarding-sound"))],
            ),
            body: const Center(child: CircularProgressIndicator.adaptive()),
          );
        }
        final locale = _store.read(Prefs.locale);
        Widget page = Builder(builder: _page);
        if (locale != null) page = Localizations.override(context: context, locale: locale, child: page);
        return Theme(
          data: _theme(context),
          // Its own messenger, so notes show within the assistant (and wear its theme).
          child: ScaffoldMessenger(child: page),
        );
      },
    );
  }

  Widget _page(BuildContext context) {
    final steps = _steps;
    var index = steps.indexWhere((s) => s.id == _current);
    if (index < 0) index = 0;
    final step = steps[index];
    final first = index == 0;
    final last = index == steps.length - 1;
    final scheme = Theme.of(context).colorScheme;
    final ambient = DesktopAmbientMode.fromName(_store.read(Prefs.ambient));
    final reduce = onDesktop && _store.read(Prefs.reduceEffects);
    final palette = DesktopPalette.fromScheme(
      scheme,
      ambient: ambient != DesktopAmbientMode.off,
      reduceEffects: reduce,
    );
    return PopScope(
      canPop: first && !widget.firstRun,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !first) _move(-1);
      },
      child: DesktopThemeScope(
        palette: palette,
        child: Scaffold(
          backgroundColor: palette.window,
          body: Stack(
            key: _stage,
            children: [
              // The desktop window's own backdrop; the logo stands in for a cover.
              if (ambient != DesktopAmbientMode.off) ...[
                Positioned.fill(
                  child: DesktopColorField(scheme: scheme, duration: const Duration(milliseconds: 600)),
                ),
                if (ambient == DesktopAmbientMode.cover)
                  const Positioned.fill(child: DesktopBlurredCover(image: AssetImage("assets/icon/icon_combined.png"))),
                Positioned.fill(child: ColoredBox(color: palette.veil)),
              ],
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 900;
                    // The welcome page has the stage to itself; the sidebar appears with the first step.
                    final rail = wide && !first;
                    final content = Column(
                      children: [
                        _topBar(context, index, steps.length, wide),
                        Expanded(child: _animated(context, step)),
                        _bottomBar(context, first: first, last: last),
                      ],
                    );
                    if (!wide) return content;
                    const gap = DesktopMetrics.windowGap;
                    return Padding(
                      padding: const EdgeInsets.all(gap),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (rail) ...[_rail(context, steps, index), const SizedBox(width: gap)],
                          Expanded(
                            key: const ValueKey("onboarding-content"),
                            child: DesktopPanel(
                              color: first ? Colors.transparent : null,
                              child: Material(type: MaterialType.transparency, child: content),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (last)
                Positioned.fill(
                  child: Confetti(anchors: _anchors, anchor: "celebrate"),
                ),
              if (_flying && _flightPath != null)
                AnimatedBuilder(
                  animation: _flight,
                  builder: (context, child) {
                    final (from, to) = _flightPath!;
                    return Positioned.fromRect(
                      rect: Rect.lerp(from, to, Curves.easeInOutCubic.transform(_flight.value))!,
                      child: child!,
                    );
                  },
                  child: const IgnorePointer(child: FittedBox(child: BrandMark(size: 64))),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The logo at one of its two places, unseen while it is flying between them.
  Widget _brand(String name, {required double size, bool showName = true}) => AnchorSlot(
    anchors: _anchors,
    name: name,
    child: Opacity(
      opacity: _flying ? 0 : 1,
      child: BrandMark(key: ValueKey(name), size: size, showName: showName),
    ),
  );

  Widget _topBar(BuildContext context, int index, int count, bool wide) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // Room for the window buttons, and a handle to move a window without a title bar.
    final bar = Column(
      children: [
        if (_store.isSandbox)
          Container(
            width: double.infinity,
            color: scheme.tertiaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(TablerIcons.flask, size: 16, color: scheme.onTertiaryContainer),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(l10n.onbTestBanner, style: TextStyle(color: scheme.onTertiaryContainer, fontSize: 12.5)),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
          child: Row(
            children: [
              if (!wide && index > 0) ...[_brand("brandDock", size: 26, showName: false), const SizedBox(width: 12)],
              Text(
                wide ? l10n.onbStepOf(index + 1, count) : "${index + 1}/$count",
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: (index + 1) / count),
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) =>
                      LinearProgressIndicator(value: value, minHeight: 6, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(width: 8),
              _soundButton(const ValueKey("onboarding-sound")),
              TextButton(
                key: const ValueKey("onboarding-skip"),
                onPressed: widget.firstRun ? _end : _leave,
                child: Text(widget.firstRun ? l10n.onbSkipSetup : l10n.onbClose),
              ),
            ],
          ),
        ),
      ],
    );
    final desktopWindow = !kIsWeb && !_store.isSandbox && onDesktop && defaultTargetPlatform != TargetPlatform.linux;
    return desktopWindow ? DragToMoveArea(child: bar) : bar;
  }

  /// The desktop's sidebar: the same frosted chrome, brand at its head.
  Widget _rail(BuildContext context, List<_Step> steps, int index) {
    final l10n = context.l10n;
    final p = DesktopThemeScope.of(context);
    // Clears the macOS traffic lights, which sit over the panel's top-left corner.
    final topInset = !_store.isSandbox && defaultTargetPlatform == TargetPlatform.macOS && !kIsWeb ? 38.0 : 16.0;
    Widget panel = DesktopPanel(
      chrome: true,
      width: DesktopMetrics.sidebarWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: EdgeInsets.fromLTRB(20, topInset, 16, 8), child: _brand("brandDock", size: 28)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
              children: [
                for (final (i, step) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: i == index ? p.accentMuted : Colors.transparent,
                      borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
                        hoverColor: p.surfaceHover,
                        onTap: _visited.contains(step.id) || i < index ? () => _goTo(step.id) : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              Icon(
                                i < index ? TablerIcons.check : step.icon,
                                size: 18,
                                color: i == index ? p.accent : p.textSecondary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  step.title(l10n),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: p.body.copyWith(
                                    color: i <= index || _visited.contains(step.id) ? p.textPrimary : p.textTertiary,
                                    fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!p.reduceEffects) {
      panel = ClipRRect(
        borderRadius: BorderRadius.circular(DesktopMetrics.radiusPanel),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: panel),
      );
    }
    return Appear(key: const ValueKey("onboarding-rail"), still: true, child: panel);
  }

  Widget _animated(BuildContext context, _Step step) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: Duration(milliseconds: still ? 0 : 420),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final entering = child.key == ValueKey(step.id);
        // The welcome page only fades: the logo flying from or to it needs it to hold still.
        if (step.id == "welcome" || child.key == const ValueKey("welcome")) {
          return FadeTransition(opacity: animation, child: child);
        }
        final side = (_forward ? 1 : -1) * (entering ? 1 : -1);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: Offset(0.12 * side, 0), end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey(step.id),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight - 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: step.id == "controls" ? 960 : 620),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (step.id == "welcome")
                        Center(
                          child: FittedBox(fit: BoxFit.scaleDown, child: _brand("brandHero", size: 64)),
                        )
                      else if (step.id == "done")
                        Center(
                          child: AnchorSlot(
                            anchors: _anchors,
                            name: "celebrate",
                            child: StepBadge(icon: step.icon),
                          ),
                        )
                      else
                        Center(child: StepBadge(icon: step.icon)),
                      const SizedBox(height: 18),
                      Appear(
                        child: Text(
                          step.title(l10n),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Appear(
                        order: 1,
                        child: Text(
                          _store.isSandbox && step.id == "done" ? l10n.onbDoneTestBody : step.body(l10n),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      const SizedBox(height: 22),
                      step.build(_store, _music, _end),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(BuildContext context, {required bool first, required bool last}) {
    final l10n = context.l10n;
    final optional = const {"restore", "sidecar", "tagger", "ytdlp", "online", "discord"}.contains(_current);
    final next = FilledButton.icon(
      key: const ValueKey("onboarding-next"),
      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16)),
      onPressed: last ? _end : () => _move(1),
      icon: Icon(last ? TablerIcons.rocket : TablerIcons.arrow_right, size: 18),
      iconAlignment: IconAlignment.end,
      label: Text(
        last ? (_store.isSandbox ? l10n.onbFinishTest : l10n.onbFinish) : (first ? l10n.onbStart : l10n.onbNext),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                if (!first)
                  // An arrow alone where words wouldn't fit.
                  constraints.maxWidth < 480
                      ? IconButton(
                          key: const ValueKey("onboarding-back"),
                          tooltip: l10n.onbBack,
                          onPressed: () => _move(-1),
                          icon: const Icon(TablerIcons.arrow_left),
                        )
                      : TextButton.icon(
                          key: const ValueKey("onboarding-back"),
                          onPressed: () => _move(-1),
                          icon: const Icon(TablerIcons.arrow_left, size: 18),
                          label: Text(l10n.onbBack),
                        ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (optional) TextButton(onPressed: () => _move(1), child: Text(l10n.onbSkipStep)),
                      const SizedBox(width: 8),
                      Flexible(child: next),
                    ],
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
