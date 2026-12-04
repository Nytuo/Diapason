import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:flutter/rendering.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/services/music_providers.dart';
import 'package:diapason/components/MusicScreen/sort_and_filter_row.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/tv/ui/tv_actions.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// The whole library on one page: its kinds of thing as tabs, the chosen one below.
class TvLibrarySection extends StatelessWidget {
  const TvLibrarySection({super.key, required this.tab, required this.onTabChanged});

  static const tabs = [ContentType.albums, ContentType.albumArtists, ContentType.tracks, ContentType.genres];

  final ContentType tab;
  final ValueChanged<ContentType> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(TvStyle.marginX - 14, TvStyle.marginY - 6, TvStyle.marginX, 0),
          child: Row(
            children: [
              for (final each in tabs)
                TvTab(
                  label: each == ContentType.albumArtists ? l10n.artists : each.toLocalisedString(l10n),
                  selected: each == tab,
                  onPressed: () => onTabChanged(each),
                ),
            ],
          ),
        ),
        Expanded(
          child: TvLibrary(key: ValueKey(tab), tab: tab, titled: false),
        ),
      ],
    );
  }
}

/// One kind of thing from the whole library, with its sorting along the top.
class TvLibrary extends ConsumerStatefulWidget {
  const TvLibrary({super.key, required this.tab, this.titled = true});

  final ContentType tab;

  /// Whether to name the page; not needed under the library's tabs.
  final bool titled;

  @override
  ConsumerState<TvLibrary> createState() => _TvLibraryState();
}

class _TvLibraryState extends ConsumerState<TvLibrary> {
  late final _controller = SortAndFilterController.trackSettings(widget.tab);

  /// The sort orders worth a button each; the rest stay in the sorting set elsewhere.
  static const _offered = [
    SortBy.sortName,
    SortBy.dateCreated,
    SortBy.premiereDate,
    SortBy.datePlayed,
    SortBy.playCount,
    SortBy.random,
  ];

  @override
  Widget build(BuildContext context) {
    final sort = ref.watch(resolveSortProvider(_controller));
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final favorites = ref.watch(finampSettingsProvider.onlyShowFavorites);
    final l10n = context.l10n;
    final options = SortBy.defaultsFor(
      type: widget.tab.itemType,
    ).where((s) => _offered.contains(s) && !(offline && s.onlineOnly)).toList();
    final source = QueueItemSource.rawId(
      type: favorites ? QueueItemSourceType.favorites : QueueItemSourceType.allTracks,
      name: QueueItemSourceName(
        type: favorites ? QueueItemSourceNameType.yourLikes : QueueItemSourceNameType.shuffleAll,
      ),
      id: "shuffleAll",
    );
    final displayable = MusicScreenPlayable(
      tab: widget.tab,
      library: currentLibraryPlaceholder,
      source: source,
      sortConfig: sort,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.titled)
          Padding(
            padding: const EdgeInsets.fromLTRB(TvStyle.marginX, TvStyle.marginY, TvStyle.marginX, 4),
            child: Text(widget.tab.toLocalisedString(l10n), style: TvStyle.title),
          ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: 8),
            children: [
              TvButton(
                icon: TablerIcons.heart,
                label: l10n.isFavoriteFilter,
                size: 36,
                selected: favorites,
                onPressed: () => FinampSetters.setOnlyShowFavorites(!favorites),
              ),
              const SizedBox(width: 10),
              TvButton(
                icon: sort.sortOrder == SortOrder.ascending ? TablerIcons.sort_ascending : TablerIcons.sort_descending,
                label: l10n.sortOrder,
                iconOnly: true,
                size: 36,
                onPressed: () => FinampSetters.setTabSortOrder(
                  widget.tab,
                  sort.sortOrder == SortOrder.ascending ? SortOrder.descending : SortOrder.ascending,
                ),
              ),
              for (final option in options) ...[
                const SizedBox(width: 10),
                TvButton(
                  icon: option == SortBy.random ? TablerIcons.arrows_shuffle : TablerIcons.arrows_sort,
                  label: option.toLocalisedString(l10n),
                  size: 36,
                  selected: sort.sortBy == option,
                  onPressed: () => FinampSetters.setTabSortBy(widget.tab, option),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: TvItemGrid(key: ValueKey(displayable), displayable: displayable),
        ),
      ],
    );
  }
}

/// The items of [displayable], loaded a page at a time as the focus works its way down: covers in a grid, tracks as
/// lines.
class TvItemGrid extends ConsumerWidget {
  const TvItemGrid({super.key, required this.displayable, this.autofocus = true});

  static const _columnWidth = 140.0;

  final FinampDisplayable<FinampDisplayableOrPlayable> displayable;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pagedContentProvider(displayable);
    final page = ref.watch(provider);
    final pager = ref.read(provider.notifier);

    void loadMore() => Future.microtask(() {
      if (context.mounted) ref.read(provider.notifier).newPage();
    });

    final items = page.items;
    if (items == null) {
      if (page.error != null) return TvMessage(context.l10n.errorLoadingItems, onRetry: pager.retry);
      if (!page.isLoading && page.hasNextPage) loadMore();
      return const TvLoading();
    }
    final dtos = [
      for (final item in items)
        if (item is FinampPlayableDto) item.item,
    ];
    if (dtos.isEmpty) return TvMessage(context.l10n.watchEmptyList);

    final source = displayable.source;
    final tracks = dtos.every((i) => BaseItemDtoType.fromItem(i) == BaseItemDtoType.track);
    void nearEnd(int index) {
      if (index >= dtos.length - 18 && page.hasNextPage && !page.isLoading && page.error == null) loadMore();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = EdgeInsets.fromLTRB(TvStyle.marginX, 10, TvStyle.marginX, TvStyle.marginY);
        if (tracks) {
          return ListView.builder(
            padding: padding,
            scrollCacheExtent: const ScrollCacheExtent.pixels(400),
            itemCount: dtos.length,
            itemBuilder: (context, i) {
              nearEnd(i);
              return TvTrackRow(
                track: dtos[i],
                autofocus: autofocus && i == 0,
                onPressed: () => tvOpen(context, dtos[i], list: dtos, source: source),
                onLongPress: () => tvMenu(context, dtos[i]),
              );
            },
          );
        }
        const gap = 18.0;
        final room = constraints.maxWidth - padding.horizontal;
        final columns = (room / (_columnWidth + gap)).floor().clamp(2, 8);
        final width = (room - gap * (columns - 1)) / columns;
        return GridView.builder(
          padding: padding,
          scrollCacheExtent: const ScrollCacheExtent.pixels(400),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: TvItemCard.heightFor(width),
          ),
          itemCount: dtos.length,
          itemBuilder: (context, i) {
            nearEnd(i);
            return TvItemCard(
              item: dtos[i],
              width: width,
              autofocus: autofocus && i == 0,
              onPressed: () => tvOpen(context, dtos[i], list: dtos, source: source),
              onLongPress: () => tvMenu(context, dtos[i]),
            );
          },
        );
      },
    );
  }
}

/// "See all" of one of the home page's sections.
class TvSectionPage extends ConsumerWidget {
  const TvSectionPage({super.key, required this.section});

  final HomeScreenSectionConfiguration section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolved = ref.watch(resolveSectionProvider(section));
    final displayable = resolved.value;
    return TvScreen(
      child: TvRows(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(TvStyle.marginX, TvStyle.marginY, TvStyle.marginX, 4),
              child: Text(section.getTitle(context.l10n), style: TvStyle.title),
            ),
            Expanded(
              child: resolved.isLoading
                  ? const TvLoading()
                  : displayable == null || displayable is UnavailableHomeSectionPlayable
                  ? TvMessage(context.l10n.failedToLoadSection)
                  : TvItemGrid(displayable: displayable),
            ),
          ],
        ),
      ),
    );
  }
}
