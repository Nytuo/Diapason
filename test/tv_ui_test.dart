import 'package:audio_service/audio_service.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/tv/tv_profile_picker_screen.dart';
import 'package:diapason/screens/tv/ui/tv_radio.dart';
import 'package:diapason/services/radio/radio_station_store.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/album_screen.dart';
import 'package:diapason/screens/music_screen.dart';
import 'package:diapason/screens/player_screen.dart';
import 'package:diapason/screens/tv/ui/tv_player.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_detail.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_library.dart';
import 'package:diapason/screens/tv/ui/tv_shell.dart';
import 'package:diapason/services/audio_position.dart';
import 'package:diapason/services/audio_service_helper.dart';
import 'package:diapason/services/jellyfin_api_helper.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/item_mapper.dart';
import 'package:diapason/services/backends/media_backend.dart';
import 'package:diapason/services/downloads_service.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/recommendation/home_feed.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_env.dart';

final _map = ItemMapper('lib');

class _Library implements MediaBackend {
  final tracks = [
    for (var i = 0; i < 12; i++)
      _map.track(
        nativeId: 't$i',
        name: 'Song $i',
        artist: 'Artist 1',
        artistNativeId: 'a1',
        album: 'Album 0',
        albumNativeId: 'al0',
      ),
  ];
  late final albums = [
    for (var i = 0; i < 14; i++)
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
  }) async => (startIndex ?? 0) > 0
      ? []
      : includeItemTypes == 'Audio' || parentItem?.type == 'MusicAlbum'
      ? List.of(tracks)
      : List.of(albums);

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
  @override
  bool? isFavorite(BaseItemDto item) => false;
}

class _Helper extends Fake implements AudioServiceHelper {}

class _Jellyfin extends Fake implements JellyfinApiHelper {}

class _Audio extends Fake implements MusicPlayerBackgroundTask {
  @override
  final BehaviorSubject<MediaItem?> mediaItem = BehaviorSubject.seeded(null);
  @override
  final BehaviorSubject<PlaybackState> playbackState = BehaviorSubject.seeded(PlaybackState(playing: true));
  @override
  final BehaviorSubject<FadeState> fadeState = BehaviorSubject.seeded(
    FadeState(fadeVolume: 1, fadeDirection: FadeDirection.none),
  );

  int toggles = 0;

  @override
  Future<void> togglePlayback() async => toggles++;
}

class _Queue extends Fake implements QueueService {
  _Queue(this.tracks);

  final List<BaseItemDto> tracks;
  final skips = <int>[];

  late final items = [
    for (final track in tracks)
      FinampQueueItem(
        item: MediaItem(
          id: track.id.raw,
          title: track.name!,
          artist: 'Artist 1',
          album: 'Album 0',
          duration: const Duration(minutes: 3),
          extras: {'itemJson': track.toJson(setOffline: false)},
        ),
        source: QueueItemSource.fromBaseItem(track),
      ),
  ];

  late final info = FinampQueueInfo(
    id: 'q',
    previousTracks: [],
    currentTrack: items.first,
    nextUp: [],
    queue: items.sublist(1),
    source: items.first.source,
    saveState: SavedQueueState.saving,
    sourceLibrary: null,
  );

  @override
  FinampQueueInfo getQueue() => info;
  @override
  BehaviorSubject<FinampQueueInfo?> getQueueStream() => BehaviorSubject.seeded(info);
  @override
  BehaviorSubject<FinampPlaybackOrder> getPlaybackOrderStream() => BehaviorSubject.seeded(FinampPlaybackOrder.linear);
  @override
  BehaviorSubject<FinampLoopMode> getLoopModeStream() => BehaviorSubject.seeded(FinampLoopMode.none);
  @override
  BehaviorSubject<FinampQueueItem?> getCurrentTrackStream() => BehaviorSubject.seeded(items.first);
  @override
  List<FinampQueueItem> peekQueue({int? next, int previous = 0, bool current = false}) => [];
  @override
  Future<void> skipByOffset(int offset) async => skips.add(offset);
}

class _Profiles implements TvProfileStore {
  final _values = <String, String>{};

  @override
  Iterable<String> get keys => _values.keys;

  @override
  String? get(String key) => _values[key];

  @override
  Future<void> put(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class _Accounts implements TvProfileSources {
  @override
  final sources = [
    MediaSourceConfig(sourceId: 'a', kind: MediaSourceKind.subsonic, name: 'Home server', username: 'alex'),
  ];

  @override
  Future<void> setEnabled(MediaSourceConfig config, bool enabled) async => config.enabled = enabled;
}

void main() {
  late TestEnv env;
  late _Library library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    env = await TestEnv.create();
    await env.openHive();
    env.updateSettings((s) => s.analyticsPromptShown = true);
    library = _Library();
    GetIt.instance.registerSingleton<BackendRegistry>(BackendRegistry()..register(library));
    GetIt.instance.registerSingleton(AggregateBackend());
    GetIt.instance.registerSingleton<FinampUserHelper>(_Users());
    GetIt.instance.registerSingleton<DownloadsService>(_Downloads());
    GetIt.instance.registerSingleton<MusicPlayerBackgroundTask>(_Audio());
    GetIt.instance.registerSingleton<AudioServiceHelper>(_Helper());
    GetIt.instance.registerSingleton<JellyfinApiHelper>(_Jellyfin());
    DeviceFormFactorDetector.current = DeviceFormFactor.tv;
  });

  tearDown(() async {
    DeviceFormFactorDetector.current = DeviceFormFactor.handheld;
    await GetIt.instance.reset();
    await env.dispose();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// A television of [size] logical pixels.
  Future<void> pump(WidgetTester tester, Widget home, {Size size = const Size(960, 540)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final feed = HomeFeed(
      jumpBackIn: library.albums.take(8).toList(),
      recentlyAdded: library.albums,
      picks: library.tracks,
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
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
          routes: {
            AlbumScreen.routeName: (_) => const AlbumScreen(),
            TvProfilePickerScreen.routeName: (_) => const TvProfilePickerScreen(),
          },
        ),
      ),
    );
    await settle(tester);
  }

  /// The name of the card or row holding the focus.
  String? focusedName() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return null;
    return context.findAncestorWidgetOfExactType<TvItemCard>()?.item.name ??
        context.findAncestorWidgetOfExactType<TvTrackRow>()?.track.name;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  String? focusedButton() =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvButton>()?.label;

  /// The home page starts on its quick actions; the first shelf is just below.
  Future<void> toFirstShelf(WidgetTester tester) => press(tester, LogicalKeyboardKey.arrowDown);

  for (final (name, size) in [('Android TV', const Size(960, 540)), ('Apple TV', const Size(1920, 1080))]) {
    testWidgets('the home of an $name starts on its first button and fills the screen', (tester) async {
      await pump(tester, const MusicScreen(), size: size);

      expect(find.byType(TvShell), findsOneWidget);
      expect(focusedButton(), isNotNull);
      await toFirstShelf(tester);
      expect(focusedName(), 'Album 0');
      // The same canvas on both: a card covers the same share of the screen.
      expect(tester.getRect(find.byType(TvItemCard).first).width, closeTo(size.width * 128 / 960, 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the remote moves along a shelf, down to the next one, and into the rail at the left edge', (
    tester,
  ) async {
    await pump(tester, const TvShell());
    await toFirstShelf(tester);

    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedName(), 'Album 2');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedName(), isNotNull);
    await press(tester, LogicalKeyboardKey.arrowUp);

    for (var i = 0; i < 6 && find.text('Settings').evaluate().isEmpty; i++) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    // In the rail, which unfolds to show its names.
    expect(focusedName(), isNull);
    expect(find.text('Settings'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedName(), isNotNull);
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('choosing a destination in the rail shows it, and back returns home', (tester) async {
    await pump(tester, const TvShell());
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);

    expect(find.byType(TvLibrary), findsOneWidget);
    expect(focusedName(), 'Album 0');
    expect(find.text('Settings'), findsNothing, reason: 'the rail folds away again');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedName(), isNot('Album 0'));
    expect(tester.takeException(), isNull);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop(); // page → rail
    await settle(tester);
    expect(focusedName(), isNull);
    await navigator.maybePop(); // rail → home
    await settle(tester);
    expect(find.byType(TvLibrary), findsNothing);
  });

  testWidgets('the library is one destination, with its kinds of thing as tabs', (tester) async {
    await pump(tester, const TvShell());
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    TvLibrary shown() => tester.widget<TvLibrary>(find.byType(TvLibrary));
    expect(shown().tab, ContentType.albums);

    // Up past the sorting to the tabs, along one, and pick it.
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(shown().tab, ContentType.albumArtists);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rail says who is logged in, and leads to the account selector', (tester) async {
    final profiles = TvProfileService(_Profiles(), _Accounts());
    await tester.runAsync(() async => profiles.select((await profiles.create('Alex', sourceIds: ['a'])).id));
    GetIt.instance.registerSingleton<TvProfileService>(profiles);
    await pump(tester, const TvShell());
    expect(find.text('A'), findsOneWidget, reason: 'the avatar shows while the rail is folded');

    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('alex · Home server'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byType(TvProfilePickerScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the radio is a page of the rail, with the saved stations', (tester) async {
    await tester.runAsync(() async {
      await RadioStationStore.open();
      await RadioStationStore.addCustom(name: 'FIP', streamUrl: 'https://example.com/fip.mp3');
    });
    await pump(tester, const TvShell());
    await press(tester, LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 3; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byType(TvRadio), findsOneWidget);
    expect(find.text('FIP'), findsOneWidget);

    // Down to the station, and hold it for what can be done with it.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Edit station'), findsOneWidget);
    expect(find.text('Delete station'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('select opens an album on its Play button, with its tracks below', (tester) async {
    await pump(tester, const TvShell());
    await toFirstShelf(tester);
    await press(tester, LogicalKeyboardKey.select);

    expect(find.byType(TvAlbumScreen), findsOneWidget);
    expect(find.text('Song 0'), findsOneWidget);
    expect(focusedButton(), 'Play');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedName(), 'Song 0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the player starts on play, and its queue jumps to the track picked', (tester) async {
    final queue = _Queue(library.tracks);
    GetIt.instance.registerSingleton<QueueService>(queue);
    final audio = GetIt.instance<MusicPlayerBackgroundTask>() as _Audio;
    audio.mediaItem.add(queue.items.first.item);

    audioPositionForTesting = Stream.value(const Duration(seconds: 62)).asBroadcastStream();
    addTearDown(() => audioPositionForTesting = null);

    await pump(tester, const PlayerScreen());
    expect(find.byType(TvPlayer), findsOneWidget);
    expect(find.text('Song 0'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    expect(audio.toggles, 1);

    // Down to the extra buttons, then along to the queue.
    await press(tester, LogicalKeyboardKey.arrowDown);
    for (var i = 0; i < 4 && focusedButton() != 'Queue'; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(focusedButton(), 'Queue', reason: 'opening the panel leaves the focus where it was');

    for (var i = 0; i < 4 && focusedName() == null; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(focusedName(), isNotNull);
    await press(tester, LogicalKeyboardKey.select);
    expect(queue.skips, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('holding select does not also count as a press', (tester) async {
    var pressed = 0;
    var held = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TvPressable(
          autofocus: true,
          onPressed: () => pressed++,
          onLongPress: () => held++,
          builder: (_, _) => const SizedBox(width: 50, height: 50),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect((pressed, held), (0, 1));

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect((pressed, held), (1, 1));
  });
}
