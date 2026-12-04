import 'package:diapason/extensions/localizations.dart';
import 'dart:async';

import 'package:diapason/components/album_image.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/library_shortcut.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/desktop/desktop_nav.dart';
import 'package:diapason/screens/connect_screen.dart';
import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/downloads_screen.dart';
import 'package:diapason/screens/equalizer_settings_screen.dart';
import 'package:diapason/screens/genre_screen.dart';
import 'package:diapason/screens/home_screen_settings_screen.dart';
import 'package:diapason/screens/layout_settings_screen.dart';
import 'package:diapason/screens/logs_screen.dart';
import 'package:diapason/screens/playback_history_screen.dart';
import 'package:diapason/screens/settings_screen.dart';
import 'package:diapason/screens/sources_settings_screen.dart';
import 'package:diapason/screens/visualizer_settings_screen.dart';
import 'package:diapason/services/audio_service_helper.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/favorite_provider.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/recommendation/home_feed.dart';
import 'package:diapason/services/search/search_ranking.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/services/shortcuts/shortcut_service.dart';
import 'package:diapason/components/MusicScreen/sort_and_filter_row.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// What the palette can ask the desktop shell to do.
class DesktopPaletteActions {
  const DesktopPaletteActions({
    required this.onGo,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenPlaylist,
    required this.onSearchAll,
  });

  final ValueChanged<DesktopNav> onGo;
  final ValueChanged<BaseItemDto> onOpenAlbum;
  final ValueChanged<BaseItemDto> onOpenArtist;
  final ValueChanged<BaseItemDto> onOpenPlaylist;
  final ValueChanged<String> onSearchAll;
}

/// Spotlight-style command palette: suggestions while empty; type to search the library and run commands (">" for
/// commands only). ↑/↓ moves, Enter runs, Tab changes the filter, Shift+Enter opens the full results, Esc closes.
Future<void> showDesktopCommandPalette(
  BuildContext context, {
  required DesktopPaletteActions actions,
  required DesktopPalette palette,
  required ThemeData theme,
  String initialQuery = "",

  /// Receives the palette text as it is typed, and null when the palette closed by running an
  /// item (which already navigated). Applied by the caller once the palette is gone: updating the
  /// page behind a live palette rebuilds it and steals keyboard focus.
  required ValueNotifier<String?> result,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.uiCloseSearch,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 120),
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: ScaleTransition(scale: Tween(begin: 0.98, end: 1.0).animate(animation), child: child),
    ),
    // The dialog lives in the root overlay, outside the shell's (album-art) theme, so re-apply both.
    pageBuilder: (context, _, _) => Theme(
      data: theme,
      child: DesktopThemeScope(
        palette: palette,
        child: _CommandPalette(actions: actions, initialQuery: initialQuery, result: result),
      ),
    ),
  );
}

class _Entry {
  _Entry({
    required this.section,
    required this.title,
    required this.run,
    this.subtitle,
    this.icon,
    this.item,
    String? hint,
    this.keepOpen = false,
  }) : hint = hint ?? GlobalSnackbar.requireL10n.uiOpen;

  final String section;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final BaseItemDto? item;
  final String hint;
  final bool keepOpen;
  final void Function() run;

  _Entry under(String section) => _Entry(
    section: section,
    title: title,
    run: run,
    subtitle: subtitle,
    icon: icon,
    item: item,
    hint: hint,
    keepOpen: keepOpen,
  );
}

List<(ContentType, String, String, IconData)> get _sections => [
  (ContentType.tracks, GlobalSnackbar.requireL10n.uiSongs, GlobalSnackbar.requireL10n.uiPlay, TablerIcons.music),
  (ContentType.albums, GlobalSnackbar.requireL10n.uiAlbums2, GlobalSnackbar.requireL10n.uiOpen, TablerIcons.disc),
  (
    ContentType.performingArtists,
    GlobalSnackbar.requireL10n.uiArtists,
    GlobalSnackbar.requireL10n.uiOpen,
    TablerIcons.users,
  ),
  (
    ContentType.playlists,
    GlobalSnackbar.requireL10n.uiPlaylists,
    GlobalSnackbar.requireL10n.uiOpen,
    TablerIcons.playlist,
  ),
  (ContentType.genres, GlobalSnackbar.requireL10n.uiGenres, GlobalSnackbar.requireL10n.uiOpen, TablerIcons.tags),
];

const _filterPrefixes = {
  ContentType.tracks: "song",
  ContentType.albums: "album",
  ContentType.performingArtists: "artist",
  ContentType.playlists: "playlist",
  ContentType.genres: "genre",
};

QueueItemSource get _paletteSource => QueueItemSource.rawId(
  type: QueueItemSourceType.allTracks,
  name: const QueueItemSourceName(type: QueueItemSourceNameType.shuffleAll),
  id: "shuffleAll",
);

String _extraText(BaseItemDto item) => [...?item.artists, item.albumArtist, item.album].whereType<String>().join(" ");

/// Library items of one type matching a query, best first. When the server finds nothing it is asked again more
/// loosely, and its answers are ranked here, which forgives typos and words in the wrong order.
final _paletteSearchProvider = FutureProvider.autoDispose.family<List<(BaseItemDto, double)>, (ContentType, String)>((
  ref,
  key,
) async {
  final (type, query) = key;
  Future<List<BaseItemDto>> ask(String term) async {
    final request = MusicScreenPlayable(
      tab: type,
      library: currentLibraryPlaceholder,
      source: _paletteSource,
      sortConfig: ResolvedSortConfig.defaultSort.copyWithSearch(term),
    );
    final items = await ref.watch(loadHomeSectionItemsProvider(request: request, startIndex: 0, limit: 30).future);
    return items ?? const [];
  }

  List<(BaseItemDto, double)> rank(Iterable<BaseItemDto> items, {double unmatched = 0}) {
    final seen = <BaseItemId>{};
    return [
        for (final item in items)
          if (seen.add(item.id)) (item, matchScore(query, item.name ?? "", _extraText(item))),
      ].map((e) => e.$2 > 0 ? e : (e.$1, unmatched)).where((e) => e.$2 > 0).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  // The server may match on fields not compared here (composer, year): keep those, last.
  final direct = rank(await ask(query), unmatched: 1);
  if (direct.isNotEmpty) return direct;
  final loose = <BaseItemDto>[];
  for (final term in relaxedQueries(query)) {
    loose.addAll(await ask(term));
  }
  return rank(loose);
});

class _CommandPalette extends ConsumerStatefulWidget {
  const _CommandPalette({required this.actions, required this.initialQuery, required this.result});

  final ValueNotifier<String?> result;

  final DesktopPaletteActions actions;
  final String initialQuery;

  @override
  ConsumerState<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends ConsumerState<_CommandPalette> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialQuery);
  final _focus = FocusNode();
  final _rowKeys = <int, GlobalKey>{};
  Timer? _debounce;
  late String _debounced = widget.initialQuery.trim();
  int _selected = 0;

  /// Results of the previous keystroke stay up while the next ones load.
  final _lastResults = <ContentType, List<(BaseItemDto, double)>>{};

  @override
  void initState() {
    super.initState();
    widget.result.value = widget.initialQuery;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    widget.result.value = value.trim();
    _debounce?.cancel();
    void apply() => setState(() {
      _debounced = value.trim();
      _selected = 0;
    });
    // Empty field: show the idle state straight away, no waiting.
    if (value.trim().isEmpty) {
      _lastResults.clear();
      apply();
    } else {
      _debounce = Timer(const Duration(milliseconds: 160), () {
        if (mounted) apply();
      });
    }
  }

  void _close() => Navigator.of(context).pop();

  void _closeThen(void Function() action) {
    widget.result.value = null;
    Navigator.of(context).pop();
    action();
  }

  void _setText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _onChanged(text);
    _focus.requestFocus();
  }

  void _setFilter(ContentType? type) {
    final term = parseSearchQuery(_controller.text).$2;
    _setText(type == null ? term : "${_filterPrefixes[type]}: $term");
  }

  void _cycleFilter(int step) {
    final filters = [null, ..._filterPrefixes.keys];
    final index = filters.indexOf(parseSearchQuery(_controller.text).$1);
    _setFilter(filters[(index + step) % filters.length]);
  }

  /// Things the palette can do, with extra words they can be found by.
  List<(_Entry, String)> _commands() {
    final container = ProviderScope.containerOf(context, listen: false);
    final player = GetIt.instance.isRegistered<MusicPlayerBackgroundTask>()
        ? GetIt.instance<MusicPlayerBackgroundTask>()
        : null;
    final playing = player?.mediaItem.valueOrNull;
    final json = playing?.extras?["itemJson"];
    final track = json is Map ? BaseItemDto.fromJson(json.cast<String, dynamic>()) : null;

    (_Entry, String) command(String title, IconData icon, String words, Future<void> Function() run) => (
      _Entry(
        section: context.l10n.uiCommands,
        title: title,
        icon: icon,
        hint: context.l10n.uiRun,
        run: () => _closeThen(() => unawaited(run().catchError((Object e) => GlobalSnackbar.error(e)))),
      ),
      words,
    );
    (_Entry, String) page(String title, IconData icon, String words, String route) =>
        command(title, icon, words, () async => unawaited(DesktopRouter.host?.pushNamed<void>(route)));
    (_Entry, String) goTo(DesktopNav nav) => (
      _Entry(
        section: context.l10n.uiGoTo,
        title: nav.label,
        icon: nav.icon,
        hint: context.l10n.uiGo,
        run: () => _closeThen(() => widget.actions.onGo(nav)),
      ),
      nav.group?.label ?? "page",
    );
    Future<void> open(BaseItemId id, {required bool isArtist}) async {
      final item = await GetIt.instance<AggregateBackend>().getItemById(id);
      if (item != null) DesktopRouter.host?.openDetail(item, isArtist: isArtist);
    }

    return [
      if (player != null && playing != null) ...[
        command(context.l10n.uiPlayPause, TablerIcons.player_play, "resume stop", player.togglePlayback),
        command(context.l10n.uiNextTrack, TablerIcons.player_skip_forward, "skip", player.skipToNext),
        command(context.l10n.uiPreviousTrack, TablerIcons.player_skip_back, "back", player.skipToPrevious),
      ],
      if (track != null) ...[
        command(
          context.l10n.uiRadioFromThisSong,
          TablerIcons.radio,
          "similar instant mix current ${track.name}",
          () => GetIt.instance<AudioServiceHelper>().startInstantMixForItem(track),
        ),
        command(
          context.l10n.uiFavoriteThisSong,
          TablerIcons.heart,
          "like love current unfavorite",
          () async => container.read(isFavoriteProvider(track).notifier).toggleFavorite(),
        ),
        if (track.albumId != null)
          command(
            context.l10n.uiGoToCurrentAlbum,
            TablerIcons.disc,
            "playing",
            () => open(track.albumId!, isArtist: false),
          ),
        if (track.artistItems?.isNotEmpty ?? false)
          command(
            context.l10n.uiGoToCurrentArtist,
            TablerIcons.user,
            "playing",
            () => open(track.artistItems!.first.id, isArtist: true),
          ),
      ],
      command(
        context.l10n.uiShuffleEverything,
        TablerIcons.arrows_shuffle,
        "random all library",
        () => GetIt.instance<AudioServiceHelper>().shuffleAll(onlyShowFavorites: false),
      ),
      command(
        context.l10n.uiShuffleFavorites,
        TablerIcons.heart,
        "random liked loved",
        () => GetIt.instance<AudioServiceHelper>().shuffleAll(onlyShowFavorites: true),
      ),
      command(
        context.l10n.uiSurpriseMe,
        TablerIcons.sparkles,
        "radio random discover",
        () => GetIt.instance<AudioServiceHelper>().startSurpriseMeMix(),
      ),
      for (final nav in DesktopNav.values) goTo(nav),
      page(context.l10n.uiSettings, TablerIcons.settings, "preferences options", SettingsScreen.routeName),
      page(
        context.l10n.uiSources,
        TablerIcons.server,
        "server navidrome jellyfin account",
        SourcesSettingsScreen.routeName,
      ),
      page(context.l10n.uiHomePageSettings, TablerIcons.home, "customize sections", HomeScreenSettingsScreen.routeName),
      page(
        context.l10n.uiLayoutAndTheme,
        TablerIcons.palette,
        "dark light colour appearance",
        LayoutSettingsScreen.routeName,
      ),
      page(
        context.l10n.uiEqualizer,
        TablerIcons.adjustments,
        "eq bass treble audio",
        EqualizerSettingsScreen.routeName,
      ),
      page(
        context.l10n.uiVisualizer,
        TablerIcons.wave_sine,
        "spectrum animation shader",
        VisualizerSettingsScreen.routeName,
      ),
      page(context.l10n.uiDownloads, TablerIcons.download, "offline", DownloadsScreen.routeName),
      page(context.l10n.uiPlaybackHistory, TablerIcons.history, "recent listened", PlaybackHistoryScreen.routeName),
      page(context.l10n.uiDiapasonConnect, TablerIcons.wifi, "remote devices", ConnectScreen.routeName),
      page(context.l10n.uiLogs, TablerIcons.file_text, "debug bug", LogsScreen.routeName),
    ];
  }

  _Entry _itemEntry(ContentType type, BaseItemDto item, String section, String hint) {
    final a = widget.actions;
    return _Entry(
      section: section,
      title: item.name ?? context.l10n.uiUnknown,
      subtitle: _subtitle(type, item),
      item: item,
      hint: hint,
      run: () => _closeThen(() {
        switch (type) {
          case ContentType.tracks:
            unawaited(
              GetIt.instance<QueueService>().startPlayback(
                items: [item],
                source: QueueItemSource.fromBaseItem(item),
                order: FinampPlaybackOrder.linear,
              ),
            );
          case ContentType.albums:
            a.onOpenAlbum(item);
          case ContentType.playlists:
            a.onOpenPlaylist(item);
          case ContentType.genres:
            unawaited(DesktopRouter.host?.pushNamed<void>(GenreScreen.routeName, arguments: item));
          default:
            a.onOpenArtist(item);
        }
      }),
    );
  }

  /// What to offer before anything is typed.
  List<_Entry> _suggestions() {
    final entries = <_Entry>[];
    final commands = _commands();
    entries.addAll(
      commands
          .where((c) => c.$1.section == context.l10n.uiCommands)
          .take(5)
          .map((c) => c.$1.under(context.l10n.uiQuickActions)),
    );

    final recents = GetIt.instance.isRegistered<ShortcutService>()
        ? GetIt.instance<ShortcutService>().recentSearches.take(4)
        : const <SearchHistoryEntry>[];
    for (final r in recents) {
      entries.add(
        _Entry(
          section: context.l10n.uiRecentSearches,
          title: r.query,
          icon: TablerIcons.history,
          hint: context.l10n.uiSearch2,
          keepOpen: true,
          run: () => _setText(r.query),
        ),
      );
    }

    final feed = ref.watch(homeFeedProvider).value;
    if (feed != null) {
      entries.addAll(
        feed.jumpBackIn
            .take(4)
            .map((i) => _itemEntry(ContentType.albums, i, context.l10n.uiJumpBackIn, context.l10n.uiOpen)),
      );
      entries.addAll(
        feed.picks
            .take(5)
            .map((i) => _itemEntry(ContentType.tracks, i, context.l10n.uiPickedForYou, context.l10n.uiPlay)),
      );
      entries.addAll(
        feed.mixSeeds
            .take(3)
            .map(
              (seed) => _Entry(
                section: context.l10n.uiMixesForYou,
                title: context.l10n.uiMix("${seed.name}"),
                item: seed,
                hint: context.l10n.uiPlay,
                run: () =>
                    _closeThen(() => unawaited(GetIt.instance<AudioServiceHelper>().startInstantMixForItem(seed))),
              ),
            ),
      );
    }
    entries.addAll(commands.where((c) => c.$1.section == context.l10n.uiGoTo).map((c) => c.$1));
    return entries;
  }

  List<_Entry> _buildEntries() {
    if (_debounced.isEmpty) return _suggestions();

    final commandsOnly = _debounced.startsWith(">");
    final (typeFilter, q) = parseSearchQuery(commandsOnly ? _debounced.substring(1) : _debounced);
    if (commandsOnly && q.isEmpty) return [for (final c in _commands()) c.$1];
    if (q.isEmpty) return const []; // Waiting for the term; the empty state explains.

    final commands = typeFilter != null
        ? const <(_Entry, double)>[]
        : ([
            for (final (entry, words) in _commands()) (entry, matchScore(q, entry.title, words)),
          ].where((c) => c.$2 >= (commandsOnly ? 1 : 25)).toList()..sort((a, b) => b.$2.compareTo(a.$2)));
    if (commandsOnly) return [for (final c in commands) c.$1];

    final found = <(ContentType, String, String, List<(BaseItemDto, double)>)>[];
    for (final (type, title, hint, _) in _sections) {
      if (typeFilter != null && type != typeFilter) continue;
      final async = ref.watch(_paletteSearchProvider((type, q)));
      if (async.hasValue) _lastResults[type] = async.value!;
      found.add((type, title, hint, _lastResults[type] ?? const []));
    }

    final entries = <_Entry>[];
    // The best match of any kind comes first.
    (ContentType, String, BaseItemDto, double)? top;
    for (final (type, _, hint, results) in found) {
      final first = results.firstOrNull;
      if (first == null) continue;
      // Artists and albums win a tie with a song of the same name.
      final weighted = first.$2 + (type == ContentType.performingArtists ? 2 : (type == ContentType.albums ? 1 : 0));
      if (top == null || weighted > top.$4) top = (type, hint, first.$1, weighted);
    }
    final bestCommand = commands.firstOrNull;
    if (bestCommand != null && bestCommand.$2 >= 70 && bestCommand.$2 > (top?.$4 ?? 0)) {
      entries.add(bestCommand.$1.under(context.l10n.uiTopResult));
      top = null;
    } else if (top != null && top.$4 >= 55) {
      entries.add(_itemEntry(top.$1, top.$3, context.l10n.uiTopResult, top.$2));
    } else {
      top = null;
    }

    // Sections holding better matches come higher.
    found.sort((a, b) => (b.$4.firstOrNull?.$2 ?? 0).compareTo(a.$4.firstOrNull?.$2 ?? 0));
    for (final (type, title, hint, results) in found) {
      final rest = results.where((r) => r.$1.id != top?.$3.id).take(typeFilter == null ? 4 : 20);
      entries.addAll(rest.map((r) => _itemEntry(type, r.$1, title, hint)));
    }
    entries.addAll(commands.where((c) => !entries.any((e) => e.title == c.$1.title)).take(4).map((c) => c.$1));
    if (typeFilter != ContentType.genres) {
      entries.add(
        _Entry(
          section: context.l10n.uiEverything,
          title: context.l10n.uiSeeAllResultsFor(q),
          icon: TablerIcons.search,
          hint: "⇧↵",
          run: () => _closeThen(() => widget.actions.onSearchAll(_controller.text.trim())),
        ),
      );
    }
    return entries;
  }

  String? _subtitle(ContentType tab, BaseItemDto item) => switch (tab) {
    ContentType.tracks => [
      if (item.artists?.isNotEmpty ?? false) item.artists!.join(", ") else item.albumArtist,
      item.album,
    ].whereType<String>().join("  ·  "),
    ContentType.albums => item.albumArtist,
    ContentType.playlists => item.childCount == null ? null : context.l10n.uiTracks("${item.childCount}"),
    _ => null,
  };

  KeyEventResult _onKey(FocusNode _, KeyEvent event, List<_Entry> entries) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      if (entries.isEmpty) return KeyEventResult.handled;
      final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() => _selected = (_selected + delta) % entries.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _rowKeys[_selected]?.currentContext;
        if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 80)));
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      _cycleFilter(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      final q = _controller.text.trim();
      if (HardwareKeyboard.instance.isShiftPressed && q.isNotEmpty) {
        _closeThen(() => widget.actions.onSearchAll(q));
      } else if (entries.isNotEmpty) {
        entries[_selected.clamp(0, entries.length - 1)].run();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _filterChips(DesktopPalette p) {
    final active = parseSearchQuery(_controller.text).$1;
    Widget chip(ContentType? type, String label, IconData icon) {
      final selected = type == active;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: selected ? p.accentMuted : p.surface,
          shape: StadiumBorder(side: BorderSide(color: selected ? p.accent : p.borderSubtle)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            canRequestFocus: false,
            onTap: () => _setFilter(type),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                children: [
                  Icon(icon, size: 13, color: selected ? p.accent : p.textSecondary),
                  const SizedBox(width: 5),
                  Text(label, style: TextStyle(color: selected ? p.accent : p.textSecondary, fontSize: 11.5)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          chip(null, context.l10n.uiAll, TablerIcons.layout_grid),
          for (final (type, label, _, icon) in _sections) chip(type, label, icon),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    final entries = _buildEntries();
    if (_selected >= entries.length) _selected = entries.isEmpty ? 0 : entries.length - 1;
    final searching = _debounced.isNotEmpty;
    final (activeFilter, activeTerm) = parseSearchQuery(_debounced);
    final waitingForTerm = activeFilter != null && activeTerm.isEmpty;
    final loading =
        searching &&
        activeTerm.isNotEmpty &&
        !_debounced.startsWith(">") &&
        _sections.any(
          (s) =>
              (activeFilter == null || activeFilter == s.$1) &&
              ref.watch(_paletteSearchProvider((s.$1, activeTerm))).isLoading,
        );
    final height = (MediaQuery.sizeOf(context).height * 0.7).clamp(420.0, 620.0);

    return Align(
      alignment: const Alignment(0, -0.55),
      child: Material(
        color: p.bgSecondary,
        elevation: 24,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          // Fixed height: the palette must not grow/shrink while results change.
          constraints: BoxConstraints(maxWidth: 660, minHeight: height, maxHeight: height),
          child: Focus(
            onKeyEvent: (node, event) => _onKey(node, event, entries),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      Icon(TablerIcons.search, size: 18, color: p.textTertiary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          autofocus: true,
                          onChanged: _onChanged,
                          style: TextStyle(color: p.textPrimary, fontSize: 16),
                          cursorColor: p.accent,
                          decoration: InputDecoration(
                            hintText: context.l10n.uiSearchMusicOrTypeForCommands,
                            hintStyle: TextStyle(color: p.textTertiary, fontSize: 15),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      if (_controller.text.isNotEmpty)
                        IconButton(
                          tooltip: context.l10n.uiClear,
                          iconSize: 16,
                          color: p.textTertiary,
                          icon: const Icon(TablerIcons.x),
                          onPressed: () => _setText(""),
                        ),
                    ],
                  ),
                ),
                _filterChips(p),
                SizedBox(
                  height: 2,
                  child: loading
                      ? LinearProgressIndicator(color: p.accent, backgroundColor: p.borderSubtle)
                      : ColoredBox(color: p.borderSubtle, child: const SizedBox.expand()),
                ),
                Expanded(
                  child: entries.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            waitingForTerm
                                ? context.l10n.uiTypeASearchTermAfterThe
                                : loading
                                ? context.l10n.uiSearching
                                : searching
                                ? context.l10n.uiNoMatchesFor(activeTerm)
                                : context.l10n.uiStartTypingToSearch,
                            style: TextStyle(color: p.textSecondary),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          // Built whole, so the arrow keys can always scroll to the selected row.
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _rows(p, entries)),
                        ),
                ),
                Divider(height: 1, color: p.borderSubtle),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      for (final (k, label) in [
                        ("↑↓", context.l10n.uiNavigate),
                        ("↵", context.l10n.uiSelect),
                        ("tab", context.l10n.uiFilter),
                        ("⇧↵", context.l10n.uiAllResults),
                        ("esc", context.l10n.uiClose2),
                      ])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _KeyCap(k),
                            const SizedBox(width: 6),
                            Text(label, style: TextStyle(color: p.textTertiary, fontSize: 11)),
                          ],
                        ),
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

  List<Widget> _rows(DesktopPalette p, List<_Entry> entries) {
    final rows = <Widget>[];
    String? lastSection;
    for (final (i, e) in entries.indexed) {
      if (e.section != lastSection) {
        lastSection = e.section;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Text(
              e.section.toUpperCase(),
              style: TextStyle(color: p.textTertiary, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1.1),
            ),
          ),
        );
      }
      final selected = i == _selected;
      rows.add(
        KeyedSubtree(
          key: _rowKeys.putIfAbsent(i, GlobalKey.new),
          child: MouseRegion(
            onHover: (_) {
              if (_selected != i) setState(() => _selected = i);
            },
            child: InkWell(
              onTap: e.run,
              child: Container(
                height: 48,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: selected ? p.accentMuted : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: e.item != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: AlbumImage(item: e.item),
                            )
                          : Icon(e.icon, size: 18, color: selected ? p.accent : p.textSecondary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? p.accent : p.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (e.subtitle != null && e.subtitle!.isNotEmpty)
                            Text(
                              e.subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                            ),
                        ],
                      ),
                    ),
                    if (selected) Text(e.hint, style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return rows;
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border),
      ),
      child: Text(
        label,
        style: TextStyle(color: p.textSecondary, fontSize: 10.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Splits "song: foo" into (type filter, "foo"). Unknown prefixes are left as plain text.
(ContentType?, String) parseSearchQuery(String raw) {
  final match = RegExp(r'^\s*([a-zA-Z]+)\s*:\s*(.*)$').firstMatch(raw);
  if (match != null) {
    final tab = _searchTypeAliases[match.group(1)!.toLowerCase()];
    if (tab != null) return (tab, match.group(2)!.trim());
  }
  return (null, raw.trim());
}

const _searchTypeAliases = {
  "song": ContentType.tracks,
  "songs": ContentType.tracks,
  "track": ContentType.tracks,
  "tracks": ContentType.tracks,
  "album": ContentType.albums,
  "albums": ContentType.albums,
  "artist": ContentType.performingArtists,
  "artists": ContentType.performingArtists,
  "playlist": ContentType.playlists,
  "playlists": ContentType.playlists,
  "genre": ContentType.genres,
  "genres": ContentType.genres,
};
