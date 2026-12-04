import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/components/MusicScreen/sort_and_filter_row.dart';
import 'package:diapason/screens/tv/ui/tv_actions.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/screens/tv/ui/tv_search_box.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A search box and, under it, what matches.
class TvSearch extends StatefulWidget {
  const TvSearch({super.key});

  @override
  State<TvSearch> createState() => _TvSearchState();
}

class _TvSearchState extends State<TvSearch> {
  String _query = "";

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(TvStyle.marginX, TvStyle.marginY, TvStyle.marginX, 6),
          child: TvSearchBox(
            hint: context.l10n.search,
            autofocus: true,
            onQuery: (query) => setState(() => _query = query),
          ),
        ),
        Expanded(child: _query.isEmpty ? const SizedBox.shrink() : TvSearchResults(query: _query)),
      ],
    );
  }
}

class TvSearchResults extends ConsumerWidget {
  const TvSearchResults({super.key, required this.query});

  final String query;

  static const _limit = 20;
  static const _trackLimit = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final source = tvListSource(l10n.search);

    AsyncValue<List<BaseItemDto>?> load(ContentType tab) => ref.watch(
      loadHomeSectionItemsProvider(
        request: MusicScreenPlayable(
          tab: tab,
          library: currentLibraryPlaceholder,
          source: source,
          sortConfig: ResolvedSortConfig.defaultSort.copyWithSearch(query),
        ),
        startIndex: 0,
        limit: _limit,
      ),
    );

    final albums = load(ContentType.albums);
    final artists = load(ContentType.performingArtists);
    final playlists = load(ContentType.playlists);
    final tracks = load(ContentType.tracks);
    final all = [albums, artists, playlists, tracks];
    if (all.every((r) => (r.value ?? const []).isEmpty)) {
      return all.any((r) => r.isLoading) ? const TvLoading() : TvMessage(l10n.uiNoResultsFor(query));
    }
    final trackList = tracks.value ?? const <BaseItemDto>[];

    Widget shelf(String title, AsyncValue<List<BaseItemDto>?> result) {
      final items = result.value ?? const <BaseItemDto>[];
      if (items.isEmpty) return const SizedBox.shrink();
      return TvShelf(
        title: title,
        children: [
          for (final item in items)
            TvItemCard(item: item, onPressed: () => tvOpen(context, item), onLongPress: () => tvMenu(context, item)),
        ],
      );
    }

    return ListView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      padding: const EdgeInsets.only(bottom: TvStyle.marginY),
      children: [
        if (trackList.isNotEmpty) ...[
          TvHeading(l10n.tracks),
          for (final (i, track) in trackList.take(_trackLimit).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX),
              child: TvTrackRow(
                track: track,
                onPressed: () => unawaited(tvPlay(trackList, source, startingIndex: i)),
                onLongPress: () => tvMenu(context, track),
              ),
            ),
        ],
        shelf(l10n.artists, artists),
        shelf(l10n.albums, albums),
        shelf(l10n.playlists, playlists),
      ],
    );
  }
}
