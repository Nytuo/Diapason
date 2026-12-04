import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/desktop/desktop_player_bar_view.dart';
import 'package:diapason/screens/onboarding/onboarding_music.dart';
import 'package:diapason/screens/onboarding/onboarding_prefs.dart';
import 'package:diapason/screens/onboarding/onboarding_screen.dart';
import 'package:diapason/screens/onboarding/onboarding_store.dart';
import 'package:diapason/screens/onboarding/onboarding_widgets.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Nothing is registered in GetIt, no Hive box is open and no database exists: if test mode reached for anything
// real, these tests would blow up.

late SandboxOnboardingStore _store;

Future<void> _open(
  WidgetTester tester,
  Size size, {
  Locale locale = const Locale('en'),
  bool still = true,
  bool settle = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  _store = SandboxOnboardingStore(delay: const Duration(milliseconds: 10));
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => OnboardingScreen(createStore: () => _store))),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('onboarding-next')));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OnboardingMusic.create = SilentOnboardingMusic.new;
  });

  testWidgets('the song can be muted from a page opened over the assistant', (tester) async {
    await _open(tester, const Size(390, 760));
    const floating = ValueKey('onboarding-sound-floating');
    expect(find.byKey(const ValueKey('onboarding-sound')), findsOneWidget);
    expect(find.byKey(floating), findsNothing);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(floating));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(floating), findsNothing);
  });

  for (final (name, size) in [('phone', const Size(390, 760)), ('desktop', const Size(1280, 820))]) {
    testWidgets('test mode walks the whole assistant on a $name, touching nothing real', (tester) async {
      await _open(tester, size);
      expect(find.textContaining('Test mode'), findsOneWidget);
      expect(find.text('Welcome to Diapason'), findsWidgets);

      await _next(tester);
      await _tap(tester, find.text('Choose a backup file'));
      await _tap(tester, find.text('Restore this backup'));
      expect(find.text('Backup restored'), findsOneWidget);
      expect(_store.sources, hasLength(1));

      await _next(tester);
      expect(find.text('Where is your music?'), findsWidgets);
      await _next(tester);

      // Sidecar: a failing address, then a pretend discovered one.
      await tester.enterText(find.byType(TextField).first, 'http://fail.example');
      await _tap(tester, find.text('Save and test'));
      expect(find.textContaining('Simulated error'), findsOneWidget);
      await _tap(tester, find.text('Use'));
      expect(find.text('Paired with Demo sidecar'), findsOneWidget);
      expect(_store.read(Prefs.sidecarToken), 'test-token');

      // The restored demo source is a Subsonic one, so the tag writer is offered.
      await _next(tester);
      expect(find.text('Tag writer'), findsWidgets);
      await tester.enterText(find.byType(TextField).at(0), 'http://nas:8688');
      await tester.enterText(find.byType(TextField).at(1), 'a-token');
      await _tap(tester, find.text('Save and test'));
      expect(find.text('Connected. Tags can be edited.'), findsOneWidget);

      await _next(tester);
      await _tap(tester, find.text('Dark'));
      expect(_store.read(Prefs.themeMode), ThemeMode.dark);
      expect(Theme.of(tester.element(find.text('Make it yours').first)).brightness, Brightness.dark);

      await _next(tester);
      await _tap(tester, find.text('Both'));
      expect(_store.read(Prefs.homeLayout).slots.every((s) => s.block == HomeBlock.featured || s.visible), isTrue);
      await _tap(tester, find.byKey(const ValueKey('home-switch-mixes')));
      expect(_store.read(Prefs.homeLayout).slots, contains(const HomeSlot(HomeBlock.mixes, visible: false)));
      await _next(tester);
      expect(find.text('The control bar'), findsWidgets);
      await _tap(tester, find.text('Waveform seek bar'));
      expect(_store.read(Prefs.waveform), isTrue);

      await _next(tester);
      await _next(tester);
      expect(find.text('Connect your services'), findsWidgets);
      await _next(tester);
      // Discord only on a desktop platform (tests pose as a phone).
      expect(find.text('Privacy and updates'), findsWidgets);
      await _next(tester);
      expect(find.text('End the test'), findsOneWidget);
      expect(_store.finished, isFalse);

      await _next(tester);
      expect(_store.finished, isTrue);
      expect(find.text('open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a server can be added in test mode, and one that fails says so', (tester) async {
    await _open(tester, const Size(1100, 900));
    await _next(tester);
    await _next(tester);
    await _tap(tester, find.text('Subsonic / Navidrome'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'fail.example');
    await tester.enterText(find.widgetWithText(TextFormField, 'Username'), 'me');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'secret');
    await _tap(tester, find.text('Test'));
    expect(find.text('Connected'), findsNothing);

    await tester.enterText(fields.at(1), 'music.example');
    await _tap(tester, find.text('Add this source'));
    expect(_store.sources.single.kind, MediaSourceKind.subsonic);
    expect(find.text('music.example added'), findsOneWidget);
  });

  testWidgets('choosing French translates the assistant at once', (tester) async {
    await _open(tester, const Size(390, 760));
    await _tap(tester, find.text('Français'));
    expect(find.text('Bienvenue dans Diapason'), findsWidgets);
    expect(find.text("C'est parti"), findsOneWidget);
  });

  testWidgets('with animations on, steps move and rest without errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const OnboardingScreen.test(),
      ),
    );
    for (var i = 0; i < 6; i++) {
      for (var f = 0; f < 20; f++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    }
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a desktop gets the real bar, spectrum styles, yt-dlp and confetti from the badge', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await _open(tester, const Size(1280, 900), still: false, settle: false);
    // The welcome page has no sidebar yet; the logo and name head it.
    expect(find.byKey(const ValueKey('onboarding-rail')), findsNothing);
    expect(find.byKey(const ValueKey('brandHero')), findsOneWidget);
    expect(find.text('Diapason'), findsOneWidget);

    Future<void> goTo(String title) async {
      for (var i = 0; i < 16 && find.text(title).evaluate().length < 2; i++) {
        await _next(tester);
      }
    }

    await _next(tester);
    expect(find.byKey(const ValueKey('onboarding-rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('brandDock')), findsOneWidget);

    await goTo('Make it yours');
    await _tap(tester, find.text('Colours from album covers'));
    expect(_store.read(Prefs.albumColors), isFalse);

    await goTo('The control bar');
    expect(find.byType(DesktopPlayerBarFrame), findsOneWidget);
    await _tap(tester, find.text('Mirrored bars'));
    expect(_store.read(Prefs.spectrumStyle), VisualizerStyle.mirroredBars);
    await _tap(tester, find.text('Radial (around the cover)'));
    expect(tester.takeException(), isNull);

    await goTo('YouTube on this computer');
    await _tap(tester, find.byKey(const ValueKey('onboarding-ytdlp-install')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('yt-dlp test is ready'), findsOneWidget);

    await goTo("You're all set!");
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 100));
    final painter =
        tester.widget<CustomPaint>(find.byKey(const ValueKey('onboarding-confetti'))).painter! as ConfettiPainter;
    final badge = tester.getCenter(find.byType(StepBadge).last);
    expect((painter.origin - badge).distance, lessThan(12));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
    debugDefaultTargetPlatformOverride = null;
  });

  test('only a fresh install, or an unfinished setup, gets the assistant', () async {
    expect(OnboardingPrefs.shouldShow(hasUser: false, hasSources: false), isFalse, reason: 'not loaded yet');
    await OnboardingPrefs.load();
    expect(OnboardingPrefs.shouldShow(hasUser: false, hasSources: false), isTrue);
    expect(OnboardingPrefs.shouldShow(hasUser: true, hasSources: false), isFalse);
    expect(OnboardingPrefs.shouldShow(hasUser: false, hasSources: true), isFalse);
    await OnboardingPrefs.setPending(true);
    expect(OnboardingPrefs.shouldShow(hasUser: true, hasSources: true), isTrue);
    await OnboardingPrefs.complete();
    expect(OnboardingPrefs.shouldShow(hasUser: false, hasSources: false), isFalse);
  });
}
