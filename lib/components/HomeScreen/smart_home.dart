import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:diapason/components/HomeScreen/home_screen_content.dart';
import 'package:diapason/components/HomeScreen/quick_action_editor.dart';
import 'package:diapason/components/MusicScreen/item_card.dart';
import 'package:diapason/components/MusicScreen/item_wrapper.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/album_screen.dart';
import 'package:diapason/screens/desktop/desktop_home.dart';
import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/genre_screen.dart';
import 'package:diapason/screens/home_screen_settings_screen.dart';
import 'package:diapason/screens/music_screen.dart';
import 'package:diapason/services/audio_service_helper.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/music_providers.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/services/quick_actions_service.dart';
import 'package:diapason/services/recommendation/home_feed.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// The home page, for phones and desktops alike: the modules of the [HomeLayout], from the blocks Diapason fills
/// from the listener's taste to the sections they set up.
class SmartHome extends ConsumerWidget {
  const SmartHome({super.key});

  static const _wideFrom = 720.0;

  /// Ultrawide windows (21:9 and the like) get the song lists in a column of their own instead of ever longer rows.
  static const _ultrawideFrom = 1600.0;
  static const _maxWidth = 3400.0;

  /// The rows to show now: offline, only what doesn't need a server.
  static List<HomeRow> visibleRows(HomeLayout layout, List<HomeScreenSectionConfiguration> sections, bool offline) {
    final rows = layout.rows(sections);
    final shown = [
      for (final row in rows)
        if (row.visible && !(offline && ((row.block?.needsFeed ?? false) || row.block == HomeBlock.featured))) row,
    ];
    // Offline there are no suggestions; the sections know about downloads.
    if (offline && !shown.any((r) => r.section != null)) shown.addAll(rows.where((r) => r.section != null));
    return shown;
  }

  /// Fetches everything on the page afresh.
  static Future<void> refresh(WidgetRef ref) async {
    for (final section in ref.read(finampSettingsProvider.homeScreenConfiguration).sections) {
      final displayable = ref.read(resolveSectionProvider(section)).value;
      if (displayable != null) ref.read(pagedContentProvider(displayable).notifier).refresh();
    }
    ref.invalidate(UserInfoProviders.userInfoProvider);
    ref.invalidate(homeFeedProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final configuration = ref.watch(finampSettingsProvider.homeScreenConfiguration);
    final rows = visibleRows(ref.watch(homeLayoutProvider), configuration.sections, offline);
    // Not asked for when nothing shows it.
    final usesFeed = rows.any((r) => r.block?.needsFeed ?? false);
    final feed = usesFeed ? ref.watch(homeFeedProvider) : null;
    // The previous suggestions stay up while new ones are being made.
    final data = feed?.value;
    final desktop = DesktopThemeScope.maybeOf(context) != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = min(constraints.maxWidth, _maxWidth);
        final wide = width >= _wideFrom;
        final ultrawide = width >= _ultrawideFrom;
        final inset = wide ? 24.0 : 16.0;
        final l10n = context.l10n;
        final inRail = {if (ultrawide) HomeBlock.picks, if (ultrawide) HomeBlock.rediscover};
        final rail = data == null ? const <HomeRow>[] : rows.where((r) => inRail.contains(r.block)).toList();
        final railWidth = rail.isEmpty ? 0.0 : (width * 0.27).clamp(440.0, 660.0);
        final mainWidth = width - railWidth;

        List<Widget> songs(String title, List<BaseItemDto> tracks, {required int rows, required double width}) => [
          if (tracks.isNotEmpty) ...[
            _Title(title, inset: inset, tracks: tracks),
            if (ultrawide)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Column(
                  children: [for (var i = 0; i < min(tracks.length, rows); i++) _TrackTile(tracks: tracks, index: i)],
                ),
              )
            else
              _TrackColumns(tracks: tracks, inset: inset, rows: rows, width: width),
          ],
        ];

        Widget column(List<Widget> children) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);

        Widget? block(HomeBlock block) {
          switch (block) {
            case HomeBlock.quickActions:
              return configuration.actions.isEmpty ? null : _QuickActions(inset: inset);
            case HomeBlock.library:
              // The desktop's sidebar and wide screens' tabs already lead there.
              return wide ? null : _LibraryShortcuts(inset: inset);
            case HomeBlock.featured:
              return !desktop
                  ? null
                  : Padding(padding: EdgeInsets.fromLTRB(inset, 20, inset, 0), child: const DesktopFeaturedCarousel());
            case HomeBlock.genres:
              if (desktop) {
                return Padding(padding: EdgeInsets.fromLTRB(inset, 24, inset, 0), child: const DesktopGenreGrid());
              }
            default:
          }
          if (data == null) return null;
          switch (block) {
            case HomeBlock.jumpBackIn:
              if (data.jumpBackIn.isEmpty) return null;
              return column([
                _Title(l10n.smartHomeJumpBackIn, inset: inset),
                _TileGrid(
                  inset: inset,
                  minWidth: wide ? 240 : 160,
                  maxColumns: ultrawide ? 6 : 4,
                  children: [
                    for (final item in data.jumpBackIn.take(
                      ultrawide
                          ? 12
                          : wide
                          ? 8
                          : 6,
                    ))
                      _JumpTile(item: item, compact: !wide),
                  ],
                ),
              ]);
            case HomeBlock.mixes:
              if (data.mixSeeds.isEmpty) return null;
              return column([
                _Title(l10n.smartHomeMixes, inset: inset),
                _Shelf(
                  height: wide ? 190 : 150,
                  inset: inset,
                  children: [for (final seed in data.mixSeeds) _MixCard(seed: seed, size: wide ? 190 : 150)],
                ),
              ]);
            case HomeBlock.oftenPlayed:
              return _albums(
                context,
                ref,
                l10n.smartHomeOftenPlayed,
                data.oftenPlayed,
                inset,
                showAll: HomeScreenSectionPresetType.frequentlyPlayedAlbums,
              );
            case HomeBlock.picks:
              return column(songs(l10n.smartHomePicks, data.picks, rows: wide ? 6 : 4, width: mainWidth));
            case HomeBlock.recentlyAdded:
              return _albums(
                context,
                ref,
                l10n.smartHomeRecentlyAdded,
                data.recentlyAdded,
                inset,
                showAll: HomeScreenSectionPresetType.recentlyAddedAlbums,
              );
            case HomeBlock.because:
              return column([
                for (final because in data.because)
                  ?_albums(context, ref, l10n.smartHomeBecause(because.artist), because.albums, inset),
              ]);
            case HomeBlock.newToYou:
              return _albums(context, ref, l10n.smartHomeNewToYou, data.newToYou, inset);
            case HomeBlock.rediscover:
              return column(songs(l10n.smartHomeRediscover, data.rediscover, rows: wide ? 4 : 3, width: mainWidth));
            case HomeBlock.genres:
              if (data.genres.isEmpty) return null;
              return column([
                _Title(l10n.smartHomeGenres, inset: inset),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final genre in data.genres)
                        ActionChip(
                          label: Text(genre.name ?? ""),
                          onPressed: () => DesktopRouter.pushNamed(context, GenreScreen.routeName, arguments: genre),
                        ),
                    ],
                  ),
                ),
              ]);
            case HomeBlock.quickActions || HomeBlock.library || HomeBlock.featured:
              return null;
          }
        }

        Widget box(Widget child) => SliverToBoxAdapter(child: child);

        final main = <Widget>[
          box(_Header(inset: inset, usesFeed: usesFeed, loading: feed?.isLoading ?? false)),
          if (usesFeed && data == null && feed!.isLoading)
            box(
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (usesFeed && (data == null || data.isEmpty))
            box(
              Padding(
                padding: const EdgeInsets.all(48),
                child: Text(l10n.smartHomeNothing, textAlign: TextAlign.center),
              ),
            ),
          for (final row in rows)
            if (!inRail.contains(row.block))
              if (row.section case final section?)
                if (desktop)
                  box(
                    Padding(
                      padding: EdgeInsets.fromLTRB(inset, 24, inset, 0),
                      child: DesktopShelf(key: ValueKey(section), section: section),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(top: 16),
                    sliver: HomeScreenSection(key: ValueKey(section), sectionInfo: section),
                  )
              else if (block(row.block!) case final child?)
                box(child),
          box(
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: Center(
                child: TextButton.icon(
                  icon: const Icon(TablerIcons.layout_dashboard, size: 16),
                  label: Text(l10n.desktopStyleCustomizeHome),
                  onPressed: () => DesktopRouter.pushNamed(context, HomeScreenSettingsScreen.routeName),
                ),
              ),
            ),
          ),
        ];

        final margin = max(0.0, (constraints.maxWidth - width) / 2);

        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: RefreshIndicator(
            onRefresh: () => refresh(ref),
            // Slivers all stay built: shelves keep their place and content while scrolled away.
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(margin, 8, margin, 96 + MediaQuery.paddingOf(context).bottom),
                  sliver: rail.isEmpty
                      ? SliverMainAxisGroup(slivers: main)
                      : SliverCrossAxisGroup(
                          slivers: [
                            SliverConstrainedCrossAxis(
                              maxExtent: mainWidth,
                              sliver: SliverMainAxisGroup(slivers: main),
                            ),
                            SliverConstrainedCrossAxis(
                              maxExtent: railWidth,
                              sliver: box(
                                column([
                                  for (final row in rail)
                                    ...row.block == HomeBlock.picks
                                        ? songs(l10n.smartHomePicks, data!.picks, rows: 12, width: railWidth)
                                        : songs(l10n.smartHomeRediscover, data!.rediscover, rows: 10, width: railWidth),
                                ]),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget? _albums(
    BuildContext context,
    WidgetRef ref,
    String title,
    List<BaseItemDto> albums,
    double inset, {
    HomeScreenSectionPresetType? showAll,
  }) {
    if (albums.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(
          title,
          inset: inset,
          // The whole list, sorted the same way.
          onShowAll: showAll == null
              ? null
              : () => openSectionScreen(context, HomeScreenSectionConfiguration.fromPreset(showAll)),
        ),
        _Shelf(
          height: calculateItemCollectionCardHeight(
            ref: ref,
            sectionInfo: null,
            itemType: BaseItemDtoType.album,
            forHomeScreen: true,
          ),
          inset: inset,
          children: [
            for (final album in albums)
              ItemWrapper(key: ValueKey(album.id), item: album, isGrid: true, forHomeScreen: true),
          ],
        ),
      ],
    );
  }
}

Future<void> _playTracks(List<BaseItemDto> tracks, int index, String name) =>
    GetIt.instance<QueueService>().startPlayback(
      items: tracks,
      startingIndex: index,
      source: QueueItemSource.rawId(
        type: QueueItemSourceType.homeScreenSection,
        name: QueueItemSourceName(type: QueueItemSourceNameType.preTranslated, pretranslatedName: name),
        id: "smart-home",
      ),
      order: FinampPlaybackOrder.linear,
    );

class _Header extends ConsumerWidget {
  const _Header({required this.inset, required this.usesFeed, required this.loading});

  final double inset;
  final bool usesFeed;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? l10n.smartHomeMorning
        : hour < 18
        ? l10n.smartHomeAfternoon
        : l10n.smartHomeEvening;
    final level = ref.watch(discoveryLevelProvider);
    String name(DiscoveryLevel l) => switch (l) {
      DiscoveryLevel.familiar => l10n.smartHomeFamiliar,
      DiscoveryLevel.balanced => l10n.smartHomeBalanced,
      DiscoveryLevel.explore => l10n.smartHomeExplore,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 4, inset - 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              greeting,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          if (usesFeed)
            PopupMenuButton<DiscoveryLevel>(
              tooltip: l10n.smartHomeDiscoveryTooltip,
              initialValue: level,
              onSelected: ref.read(discoveryLevelProvider.notifier).set,
              itemBuilder: (context) => [
                for (final l in DiscoveryLevel.values) PopupMenuItem(value: l, child: Text(name(l))),
              ],
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [const Icon(TablerIcons.compass, size: 18), const SizedBox(width: 6), Text(name(level))],
                ),
              ),
            ),
          IconButton(
            tooltip: l10n.smartHomeRefresh,
            iconSize: 20,
            icon: loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(TablerIcons.refresh),
            onPressed: loading ? null : () => SmartHome.refresh(ref),
          ),
        ],
      ),
    );
  }
}

/// The actions the listener picked, one tap away; a right click or long press changes one.
class _QuickActions extends ConsumerWidget {
  const _QuickActions({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(finampSettingsProvider.homeScreenConfiguration).actions;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (index, action) in actions.indexed)
            GestureDetector(
              onLongPress: () => editQuickAction(context, index),
              onSecondaryTap: () => editQuickAction(context, index),
              child: ActionChip(
                avatar: Icon(action.action.getIcon(), size: 16),
                label: Text(action.getTitle(context.l10n)),
                onPressed: () async {
                  try {
                    await QuickActionsService.handleAction(action, context);
                  } catch (e) {
                    GlobalSnackbar.error(e);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// One tap to the whole library, on screens without a sidebar.
class _LibraryShortcuts extends StatelessWidget {
  const _LibraryShortcuts({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    Widget tile(ContentType type, IconData icon) => Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<MusicScreen>(
            builder: (_) => MusicScreen(
              singleTabConfig: HomeScreenSectionConfiguration(
                base: TabsHomeSection(libraryId: currentLibraryPlaceholder, contentType: type),
                sortConfig: SortAndFilterConfiguration(
                  sortBy: SortBy.sortName,
                  sortOrder: SortOrder.ascending,
                  filters: {},
                ),
                customSectionTitle: type.toLocalisedString(l10n),
              ),
            ),
          ),
        ),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: 14),
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  type.toLocalisedString(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(l10n.smartHomeLibrary, inset: inset),
        _TileGrid(
          inset: inset,
          minWidth: 150,
          children: [
            tile(ContentType.albums, TablerIcons.disc),
            tile(ContentType.performingArtists, TablerIcons.users),
            tile(ContentType.tracks, TablerIcons.music),
            tile(ContentType.playlists, TablerIcons.playlist),
            tile(ContentType.genres, TablerIcons.tags),
          ],
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.title, {required this.inset, this.tracks, this.onShowAll});

  final VoidCallback? onShowAll;

  final String title;
  final double inset;

  /// Adds a play button for these.
  final List<BaseItemDto>? tracks;

  @override
  Widget build(BuildContext context) {
    final songs = tracks;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 24, inset - 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (onShowAll != null) TextButton(onPressed: onShowAll, child: Text(context.l10n.showAll)),
          if (songs != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.l10n.playButtonLabel,
              icon: const Icon(TablerIcons.player_play, size: 20),
              onPressed: () => unawaited(_playTracks(songs, 0, title)),
            ),
        ],
      ),
    );
  }
}

/// As many equal columns of [minWidth] or more as fit.
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.inset, required this.minWidth, required this.children, this.maxColumns = 4});

  final int maxColumns;

  final double inset;
  final double minWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final columns = max(1, ((constraints.maxWidth + gap) / (minWidth + gap)).floor()).clamp(1, maxColumns);
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final child in children) SizedBox(width: width, child: child)],
          );
        },
      ),
    );
  }
}

/// An album to open, or a single track to play again.
class _JumpTile extends StatelessWidget {
  const _JumpTile({required this.item, required this.compact});

  final BaseItemDto item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 52.0 : 60.0;
    final theme = Theme.of(context);
    final isTrack = item.type == "Audio";
    final artist = item.artists?.join(", ") ?? item.albumArtist ?? "";
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isTrack
            ? () => unawaited(_playTracks([item], 0, context.l10n.smartHomeJumpBackIn))
            : () => DesktopRouter.pushNamed(context, AlbumScreen.routeName, arguments: item),
        onLongPress: () => openItemMenu(context: context, item: item),
        onSecondaryTap: () => openItemMenu(context: context, item: item),
        child: Row(
          children: [
            SizedBox.square(
              dimension: size,
              child: AlbumImage(item: item, borderRadius: BorderRadius.zero),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name ?? "",
                    maxLines: isTrack ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: compact ? 12.5 : 13.5, height: 1.2),
                  ),
                  if (isTrack)
                    Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (isTrack)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(TablerIcons.player_play, size: 14, color: theme.colorScheme.primary),
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// Starts a radio from a favourite artist or genre.
class _MixCard extends StatefulWidget {
  const _MixCard({required this.seed, required this.size});

  final BaseItemDto seed;
  final double size;

  @override
  State<_MixCard> createState() => _MixCardState();
}

class _MixCardState extends State<_MixCard> {
  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await GetIt.instance<AudioServiceHelper>().startInstantMixForItem(widget.seed);
    } catch (e) {
      GlobalSnackbar.error(e);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.seed.name ?? "";
    final hue = (name.toLowerCase().codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff) % 360).toDouble();
    final color = HSLColor.fromAHSL(1, hue, 0.55, 0.38).toColor();
    final isArtist = widget.seed.type == "MusicArtist";
    return Semantics(
      button: true,
      label: context.l10n.smartHomeMixTitle(name),
      excludeSemantics: true,
      child: SizedBox(
        width: widget.size,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _start,
            onLongPress: () => openItemMenu(context: context, item: widget.seed),
            onSecondaryTap: () => openItemMenu(context: context, item: widget.seed),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (isArtist) AlbumImage(item: widget.seed, borderRadius: BorderRadius.zero),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        color.withValues(alpha: isArtist ? 0.05 : 0),
                        Colors.black.withValues(alpha: 0.75),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Text(
                    context.l10n.smartHomeMixTitle(name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, height: 1.2),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.black54,
                    child: _starting
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(TablerIcons.player_play_filled, size: 15, color: Colors.white),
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

/// A horizontally scrolling row; on wide screens, arrows page through it.
class _Shelf extends StatefulWidget {
  const _Shelf({required this.height, required this.inset, required this.children});

  final double height;
  final double inset;
  final List<Widget> children;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final _controller = ScrollController();
  bool _hover = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target = (position.pixels + direction * position.viewportDimension * 0.85).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    unawaited(_controller.animateTo(target, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic));
  }

  @override
  Widget build(BuildContext context) {
    Widget arrow(IconData icon, int direction, String tooltip) =>
        IconButton.filledTonal(tooltip: tooltip, icon: Icon(icon, size: 18), onPressed: () => _page(direction));
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            ListView.separated(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: widget.inset),
              itemCount: widget.children.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => widget.children[i],
            ),
            if (_hover) ...[
              Positioned(
                left: 4,
                top: widget.height * 0.3,
                child: arrow(TablerIcons.chevron_left, -1, context.l10n.desktopStylePrevious),
              ),
              Positioned(
                right: 4,
                top: widget.height * 0.3,
                child: arrow(TablerIcons.chevron_right, 1, context.l10n.desktopStyleNext),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Songs in columns of [rows], scrolled sideways: many reachable in one tap.
class _TrackColumns extends StatelessWidget {
  const _TrackColumns({required this.tracks, required this.inset, required this.rows, required this.width});

  final List<BaseItemDto> tracks;
  final double inset;
  final int rows;
  final double width;

  static const _rowHeight = 60.0;

  @override
  Widget build(BuildContext context) {
    final columns = max(1, (width / 380).floor());
    // On a phone the next column peeks in, to show there is more.
    final columnWidth = columns == 1 ? width - inset * 2 - 28 : (width - inset * 2 - 12 * (columns - 1)) / columns;
    final used = min(rows, tracks.length);
    return _Shelf(
      height: used * _rowHeight,
      inset: inset,
      children: [
        for (var start = 0; start < tracks.length; start += rows)
          SizedBox(
            width: columnWidth,
            child: Column(
              children: [
                for (var i = start; i < min(start + rows, tracks.length); i++) _TrackTile(tracks: tracks, index: i),
              ],
            ),
          ),
      ],
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({required this.tracks, required this.index});

  final List<BaseItemDto> tracks;
  final int index;

  @override
  Widget build(BuildContext context) {
    final track = tracks[index];
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => unawaited(_playTracks(tracks, index, context.l10n.smartHomePicks)),
        onLongPress: () => openItemMenu(context: context, item: track),
        onSecondaryTap: () => openItemMenu(context: context, item: track),
        child: SizedBox(
          height: _TrackColumns._rowHeight,
          child: Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: AlbumImage(item: track, borderRadius: BorderRadius.circular(6)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name ?? "",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      track.artists?.join(", ") ?? track.albumArtist ?? "",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.l10n.menuButtonLabel,
                iconSize: 18,
                icon: const Icon(TablerIcons.dots),
                onPressed: () => openItemMenu(context: context, item: track),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
