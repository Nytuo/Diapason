import 'package:diapason/components/AddToPlaylistScreen/desktop_playlist_dialog.dart';
import 'package:diapason/components/HomeScreen/smart_home.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/desktop/desktop_command_palette.dart';
import 'package:diapason/screens/desktop/desktop_nav.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/item_mapper.dart';
import 'package:diapason/services/backends/media_backend.dart';
import 'package:diapason/services/downloads_service.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/recommendation/home_feed.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'support/test_env.dart';

final _map = ItemMapper('lib');

class _Library implements MediaBackend {
  final tracks = [
    for (var i = 0; i < 40; i++)
      _map.track(
        nativeId: 't$i',
        name: 'Song $i',
        artist: 'Artist ${i % 8}',
        artistNativeId: 'a${i % 8}',
        album: 'Album ${i % 10}',
        albumNativeId: 'al${i % 10}',
        genres: [i.isEven ? 'Rock' : 'Jazz'],
      ),
  ];
  late final albums = [
    for (var i = 0; i < 10; i++)
      _map.album(nativeId: 'al$i', name: 'Album $i', artist: 'Artist ${i % 8}', artistNativeId: 'a${i % 8}'),
  ];

  @override
  final config = MediaSourceConfig(sourceId: 'lib', kind: MediaSourceKind.subsonic, name: 'lib');
  @override
  BackendCapabilities get capabilities => const BackendCapabilities(playlists: false);
  @override
  String get sourceId => 'lib';

  @override
  Future<List<BaseItemDto>> getItems({
    BaseItemDto? parentItem,
    BaseItemId? libraryFilter,
    String? includeItemTypes,
    String? sortBy,
    String? sortOrder,
    String? searchTerm,
    String? filters,
    BaseItemId? genreFilter,
    bool? isFavorite,
    ArtistType? artistType,
    int? startIndex,
    int? limit,
  }) async => switch (includeItemTypes) {
    'Audio' => List.of(tracks),
    'MusicGenre' => [_map.genre(name: 'Rock'), _map.genre(name: 'Jazz')],
    'MusicArtist' => [for (var i = 0; i < 8; i++) _map.artist(nativeId: 'a$i', name: 'Artist $i')],
    _ => List.of(albums),
  };

  @override
  Future<BaseItemDto?> getItemById(BaseItemId id) async => albums.where((a) => a.id == id).firstOrNull;

  @override
  Uri? imageUrl(BaseItemDto item, {int? maxWidth, int? maxHeight, int? quality, String? format}) => null;

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Users extends Fake implements FinampUserHelper {
  @override
  FinampUser? get currentUser => null;
}

class _Downloads extends Fake implements DownloadsService {
  @override
  bool? checkIfInCollection(BaseItemDto collection, BaseItemDto item) => false;
}

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.openHive();
    GetIt.instance.registerSingleton<BackendRegistry>(BackendRegistry()..register(_Library()));
    GetIt.instance.registerSingleton(AggregateBackend());
    GetIt.instance.registerSingleton<FinampUserHelper>(_Users());
    GetIt.instance.registerSingleton<DownloadsService>(_Downloads());
  });

  tearDown(() async {
    await GetIt.instance.reset();
    await env.dispose();
  });

  test('the home feed is filled from a plain library, with nothing listened to yet', () async {
    final feed = await HomeFeedBuilder().build(taste: TasteProfile.empty, discovery: 0.5);

    expect(feed.isEmpty, isFalse);
    expect(feed.recentlyAdded, isNotEmpty);
    expect(feed.picks, isNotEmpty);
    expect(feed.mixSeeds, isNotEmpty);
    expect(feed.genres, hasLength(2));
    expect(feed.newToYou, isNotEmpty);
  });

  Future<ProviderContainer> pump(WidgetTester tester, Size size, Widget Function(BuildContext) home) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final library = _Library();
    final feed = HomeFeed(
      jumpBackIn: HomeFeed.mixRecent(library.albums, library.tracks.skip(30).toList()),
      oftenPlayed: library.albums.take(5).toList(),
      recentlyAdded: library.albums,
      picks: library.tracks.take(18).toList(),
      genres: [_map.genre(name: 'Rock')],
    );
    final container = ProviderContainer(overrides: [homeFeedProvider.overrideWith((ref) async => feed)]);
    addTearDown(container.dispose);
    GetIt.instance.registerSingleton<ProviderContainer>(container);
    final settings = container.listen(finampSettingsProvider.future, (_, _) {});
    await settings.read();
    settings.close();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Builder(builder: home)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    return container;
  }

  test('jump back in mixes albums with single tracks', () {
    final library = _Library();
    final mixed = HomeFeed.mixRecent(library.albums, library.tracks);
    expect(mixed, hasLength(HomeFeed.jumpBackInSize));
    expect(mixed.where((i) => i.type == 'Audio'), hasLength(4));
    expect(HomeFeed.mixRecent(const [], library.tracks.take(3).toList()), hasLength(3));
  });

  for (final (name, size) in [
    ('a phone', const Size(380, 800)),
    ('a desktop window', const Size(1200, 800)),
    ('a 21:9 window', const Size(2560, 1080)),
    ('a 32:9 window', const Size(5120, 1440)),
  ]) {
    testWidgets('the smart home lays out on $name', (tester) async {
      await pump(tester, size, (_) => const SmartHome());

      expect(find.text('Jump back in'), findsOneWidget);
      // Further down the page on a phone.
      expect(find.text('Songs picked for you', skipOffstage: false), findsOneWidget);
      expect(find.text('Albums you play often', skipOffstage: false), findsOneWidget);
      if (size.width >= 1900) {
        // The song list sits beside the shelves, not under them.
        final songs = tester.getTopLeft(find.text('Songs picked for you'));
        expect(songs.dx, greaterThan(size.width / 2));
        expect(songs.dy, lessThan(200));
      }
      expect(find.text('Your library'), size.width < 700 ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test('the home page is one list of suggestions and sections, in any order', () {
    final sections = DefaultSettings.homeScreenConfiguration.sections;

    final fresh = HomeLayout.suggestions(sections.length).rows(sections);
    expect(fresh.where((r) => r.visible && r.section != null), isEmpty);
    expect(fresh.singleWhere((r) => r.block == HomeBlock.mixes).visible, isTrue);

    // Someone who had their own page keeps it, suggestions waiting to be switched on.
    final mine = HomeLayout.sectionsFirst(sections.length).rows(sections);
    expect(mine.where((r) => r.visible && r.section != null), hasLength(sections.length));
    expect(mine.singleWhere((r) => r.block == HomeBlock.mixes).visible, isFalse);

    // A section moved above a suggestion stays there, and the sections' own order follows.
    final moved = [...fresh];
    final last = moved.removeLast();
    moved.insert(0, last.shown(true));
    final layout = HomeLayout.fromTokens(HomeLayout.of(moved).tokens);
    final reordered = HomeLayout.sectionsOf(moved);
    expect(layout.rows(reordered).first.section, same(sections.last));
    expect(layout.rows(reordered).first.visible, isTrue);

    // One added elsewhere in the app shows up at the end.
    final added = [...reordered, HomeScreenSectionConfiguration.fromPreset(HomeScreenSectionPresetType.favoriteAlbums)];
    expect(layout.rows(added).where((r) => r.visible && r.section != null), hasLength(2));

    // Offline there is nothing to suggest, so the sections show.
    final offline = SmartHome.visibleRows(HomeLayout.suggestions(sections.length), sections, true);
    expect(offline.where((r) => r.block?.needsFeed ?? false), isEmpty);
    expect(offline.where((r) => r.section != null), hasLength(sections.length));
  });

  testWidgets('add to playlist keeps "New playlist" inside a small window', (tester) async {
    const size = Size(700, 460);
    final library = _Library();
    await pump(tester, size, (_) => DesktopPlaylistDialog(items: library.tracks.take(2).toList()));

    final button = tester.getRect(find.text('New Playlist'));
    final dialog = tester.getRect(find.byType(TextField));
    expect(button.bottom, lessThan(size.height - 24));
    expect(button.top, greaterThan(dialog.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the palette suggests before anything is typed, and lists commands after ">"', (tester) async {
    final result = ValueNotifier<String?>('');
    await pump(
      tester,
      const Size(1200, 800),
      (context) => TextButton(
        onPressed: () => showDesktopCommandPalette(
          context,
          result: result,
          palette: DesktopPalette.fromScheme(const ColorScheme.dark()),
          theme: ThemeData.dark(),
          actions: DesktopPaletteActions(
            onGo: (DesktopNav _) {},
            onOpenAlbum: (_) {},
            onOpenArtist: (_) {},
            onOpenPlaylist: (_) {},
            onSearchAll: (_) {},
          ),
        ),
        child: const Text('open'),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('QUICK ACTIONS'), findsOneWidget);
    expect(find.text('JUMP BACK IN'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '> equal');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Equalizer'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
