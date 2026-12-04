import 'package:diapason/components/HomeScreen/music_nav.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tabs sit with their group, keeping the order given within it', () {
    expect(
      MusicNavGroup.arrange([
        ContentType.tracks,
        ContentType.playlists,
        ContentType.discover,
        ContentType.home,
        ContentType.albums,
      ]),
      [ContentType.home, ContentType.tracks, ContentType.albums, ContentType.discover, ContentType.playlists],
    );
  });

  testWidgets('the bottom bar leads back to the page last shown in a group', (tester) async {
    final tabs = [ContentType.home, ContentType.albums, ContentType.tracks, ContentType.playlists];
    final controller = TabController(length: tabs.length, vsync: tester);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Scaffold(
            body: MusicNavPills(tabs: tabs, controller: controller, links: const []),
            bottomNavigationBar: MusicNavBar(tabs: tabs, controller: controller),
          ),
        ),
      ),
    );
    expect(find.byType(NavigationDestination), findsNWidgets(3));

    await tester.tap(find.byKey(const ValueKey('music-nav-library')));
    await tester.pumpAndSettle();
    expect(controller.index, 1);
    await tester.tap(find.text('Tracks'));
    await tester.pumpAndSettle();
    expect(controller.index, 2);

    await tester.tap(find.byKey(const ValueKey('music-nav-home')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('music-nav-library')));
    await tester.pumpAndSettle();
    expect(controller.index, 2);
  });
}
