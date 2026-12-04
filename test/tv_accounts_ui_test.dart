import 'package:diapason/components/LoginScreen/login_source_type_page.dart';
import 'package:diapason/components/Radio/radio_station_tile.dart';
import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/services/radio/radio_station_store.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

/// The account and station forms as the TV shows them, driven with the remote.
void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.openHive();
    DeviceFormFactorDetector.current = DeviceFormFactor.tv;
  });

  tearDown(() async {
    DeviceFormFactorDetector.current = DeviceFormFactor.handheld;
    await env.dispose();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  /// The label of the field, row or button holding the focus.
  String focused(WidgetTester tester) {
    final context = FocusManager.instance.primaryFocus!.context!;
    final field = context.findAncestorWidgetOfExactType<TvField>();
    if (field != null) return field.label;
    final row = context.findAncestorWidgetOfExactType<TvRow>();
    if (row != null) return row.title;
    final texts = find.descendant(of: find.byElementPredicate((e) => e == context), matching: find.byType(Text));
    return tester.widgetList<Text>(texts).map((t) => t.data).join(' ');
  }

  testWidgets('the kinds of account are a list the remote walks', (tester) async {
    MediaSourceKind? chosen;
    await pump(tester, EditSourceHost(child: LoginSourceTypePage(onKindSelected: (kind) => chosen = kind)));
    expect(focused(tester), 'Jellyfin');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(chosen, MediaSourceKind.plex);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a connection form is filled field by field, and says what is missing', (tester) async {
    var saved = false;
    await pump(
      tester,
      EditSourceHost(
        child: TvFormPage(
          title: 'Add',
          children: [
            SourceForm(
              kind: MediaSourceKind.subsonic,
              probe: SourceProbe(newId: (_) => 'x', test: (_) async => true),
              onSaved: (_) => saved = true,
            ),
          ],
        ),
      ),
    );
    expect(focused(tester), 'Server address');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(tester), 'Username');

    for (var i = 0; i < 8 && !focused(tester).contains('Save'); i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
      if (focused(tester).contains('Test')) await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(saved, isFalse);
    expect(find.text('A server address is required'), findsWidgets);

    await tester.enterText(find.byType(TextField).at(0), 'music.example');
    await tester.enterText(find.byType(TextField).at(1), 'alex');
    await tester.enterText(find.byType(TextField).at(2), 'secret');
    await tester.ensureVisible(find.text('Save'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(saved, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a station is added from a dialog made for the TV', (tester) async {
    await tester.runAsync(RadioStationStore.open);
    late BuildContext home;
    await pump(
      tester,
      Builder(
        builder: (context) {
          home = context;
          return const SizedBox.expand();
        },
      ),
    );
    showRadioStationDialog(home);
    await settle(tester);
    expect(find.byType(TvDialog), findsOneWidget);
    expect(focused(tester), 'Name');
    expect(tester.takeException(), isNull);
  });
}

/// Gives a page the Material it expects from a screen.
class EditSourceHost extends StatelessWidget {
  const EditSourceHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(body: child);
}
