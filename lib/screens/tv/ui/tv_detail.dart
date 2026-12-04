import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:diapason/components/MusicScreen/sort_and_filter_row.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/tv/ui/tv_actions.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/services/album_screen_provider.dart';
import 'package:diapason/services/artist_content_provider.dart';
import 'package:diapason/services/favorite_provider.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// Artwork, name and actions: the top of an album's, playlist's or artist's page.
class _Header extends ConsumerWidget {
  const _Header({required this.item, required this.subtitle, required this.tracks, this.round = false});

  final BaseItemDto item;
  final String subtitle;
  final List<BaseItemDto> tracks;
  final bool round;

  static const _art = 176.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final favorite = ref.watch(isFavoriteProvider(item));
    final source = QueueItemSource.fromBaseItem(item);
    final radius = BorderRadius.circular(round ? _art / 2 : TvStyle.radius);
    return Padding(
      padding: const EdgeInsets.fromLTRB(TvStyle.marginX, TvStyle.marginY, TvStyle.marginX, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox.square(
            dimension: _art,
            child: AlbumImage(item: item, borderRadius: radius),
          ),
          const SizedBox(width: 26),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item.name ?? "", maxLines: 2, overflow: TextOverflow.ellipsis, style: TvStyle.title),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TvStyle.body.copyWith(color: TvStyle.textDim),
                  ),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    TvButton(
                      icon: TablerIcons.player_play_filled,
                      label: l10n.playButtonLabel,
                      autofocus: true,
                      onPressed: () => unawaited(tvPlay(tracks, source, startingIndex: 0)),
                    ),
                    TvButton(
                      icon: TablerIcons.arrows_shuffle,
                      label: l10n.shuffleButtonLabel,
                      onPressed: () => unawaited(tvPlay(tracks, source, shuffle: true)),
                    ),
                    TvButton(
                      icon: favorite ? TablerIcons.heart_filled : TablerIcons.heart,
                      label: l10n.favorite,
                      iconOnly: true,
                      selected: favorite,
                      onPressed: () => ref.read(isFavoriteProvider(item).notifier).toggleFavorite(),
                    ),
                    TvButton(
                      icon: TablerIcons.dots,
                      label: l10n.menuButtonLabel,
                      iconOnly: true,
                      onPressed: () => tvMenu(context, item),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An album or a playlist.
class TvAlbumScreen extends ConsumerWidget {
  const TvAlbumScreen({super.key, required this.item});

  final BaseItemDto item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlaylist = BaseItemDtoType.fromItem(item) == BaseItemDtoType.playlist;
    final async = isPlaylist
        ? ref.watch(getSortedPlaylistTracksProvider(item, ResolvedSortConfig.defaultInAlbumSort))
        : ref.watch(getAlbumOrPlaylistTracksProvider(item));
    final (all, playable) = async.value ?? (const <BaseItemDto>[], const <BaseItemDto>[]);
    final source = QueueItemSource.fromBaseItem(item);
    final discs = isPlaylist ? const <int>{} : {for (final t in all) ?t.parentIndexNumber};
    final rows = <({int? disc, int index})>[];
    int? disc;
    for (final (i, track) in all.indexed) {
      if (discs.length > 1 && track.parentIndexNumber != disc) {
        disc = track.parentIndexNumber;
        if (disc != null) rows.add((disc: disc, index: i));
      }
      rows.add((disc: null, index: i));
    }
    final subtitle = [
      if (!isPlaylist) ?item.albumArtist,
      if (item.productionYear != null) "${item.productionYear}",
      if (all.isNotEmpty) context.l10n.trackCount(all.length),
    ].join("  ·  ");

    return TvScreen(
      child: TvRows(
        child: CustomScrollView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(500),
          slivers: [
            SliverToBoxAdapter(
              child: _Header(item: item, subtitle: subtitle, tracks: playable),
            ),
            if (async.isLoading && all.isEmpty)
              const SliverToBoxAdapter(child: TvLoading())
            else if (async.hasError && all.isEmpty)
              SliverToBoxAdapter(child: TvMessage(context.l10n.errorLoadingItems))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 0, TvStyle.marginX, TvStyle.marginY),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, row) {
                    final (disc: header, :index) = rows[row];
                    if (header != null) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 14, 0, 4),
                        child: Text(context.l10n.discNumber(header), style: TvStyle.heading),
                      );
                    }
                    final track = all[index];
                    return TvTrackRow(
                      track: track,
                      number: isPlaylist ? null : track.indexNumber ?? index + 1,
                      onPressed: () {
                        final at = playable.indexOf(track);
                        if (at < 0) {
                          GlobalSnackbar.message((c) => c.l10n.notAvailableInOfflineMode);
                          return;
                        }
                        unawaited(tvPlay(playable, source, startingIndex: at));
                      },
                      onLongPress: () => tvMenu(context, track),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class TvArtistScreen extends ConsumerWidget {
  const TvArtistScreen({super.key, required this.artist});

  final BaseItemDto artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tracks = ref.watch(getArtistTracksSectionProvider(artist: artist)).value?.$1 ?? const <BaseItemDto>[];
    final own = ref.watch(getArtistAlbumsProvider(artist: artist));
    final featuring = ref.watch(getPerformingArtistAlbumsProvider(artist: artist));
    final albums = own.value ?? const <BaseItemDto>[];
    final ownIds = {for (final album in albums) album.id};
    final appearsOn = [
      for (final album in featuring.value ?? const <BaseItemDto>[])
        if (!ownIds.contains(album.id)) album,
    ];
    final source = QueueItemSource.fromBaseItem(artist);

    Widget shelf(String title, List<BaseItemDto> items) => TvShelf(
      title: title,
      children: [
        for (final album in items)
          TvItemCard(item: album, onPressed: () => tvOpen(context, album), onLongPress: () => tvMenu(context, album)),
      ],
    );

    return TvScreen(
      child: TvRows(
        child: ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(800),
          padding: const EdgeInsets.only(bottom: TvStyle.marginY),
          children: [
            _Header(item: artist, subtitle: artist.overview?.trim() ?? "", tracks: tracks, round: true),
            if ((own.isLoading || featuring.isLoading) && albums.isEmpty && appearsOn.isEmpty) const TvLoading(),
            if (tracks.isNotEmpty) ...[
              TvHeading(l10n.uiPopularTracks),
              for (final (i, track) in tracks.take(5).indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX),
                  child: TvTrackRow(
                    track: track,
                    onPressed: () => unawaited(tvPlay(tracks, source, startingIndex: i)),
                    onLongPress: () => tvMenu(context, track),
                  ),
                ),
            ],
            if (albums.isNotEmpty) shelf(l10n.albums, albums),
            if (appearsOn.isNotEmpty) shelf(l10n.appearsOnAlbums, appearsOn),
          ],
        ),
      ),
    );
  }
}

class TvGenreScreen extends ConsumerWidget {
  const TvGenreScreen({super.key, required this.genre});

  final BaseItemDto genre;

  static const _limit = 30;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    AsyncValue<List<BaseItemDto>?> load(ContentType tab) {
      final request = MusicScreenPlayable(
        tab: tab,
        library: currentLibraryPlaceholder,
        source: QueueItemSource.fromBaseItem(genre),
        sortConfig: ResolvedSortConfig.defaultSort.copyWithGenre(genre),
      );
      return ref.watch(loadHomeSectionItemsProvider(request: request, startIndex: 0, limit: _limit));
    }

    final albums = load(ContentType.albums);
    final artists = load(ContentType.albumArtists);
    final tracks = load(ContentType.tracks);
    final trackList = tracks.value ?? const <BaseItemDto>[];
    final loading = albums.isLoading || artists.isLoading || tracks.isLoading;
    final empty = [albums, artists, tracks].every((r) => (r.value ?? const []).isEmpty);
    final source = QueueItemSource.fromBaseItem(genre);

    Widget shelf(String title, List<BaseItemDto> items) => TvShelf(
      title: title,
      children: [
        for (final item in items)
          TvItemCard(item: item, onPressed: () => tvOpen(context, item), onLongPress: () => tvMenu(context, item)),
      ],
    );

    return TvScreen(
      child: TvRows(
        child: ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(800),
          padding: const EdgeInsets.symmetric(vertical: TvStyle.marginY),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX),
              child: Text(genre.name ?? "", style: TvStyle.title),
            ),
            if (trackList.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 16, TvStyle.marginX, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TvButton(
                    icon: TablerIcons.arrows_shuffle,
                    label: l10n.shuffleButtonLabel,
                    autofocus: true,
                    onPressed: () => unawaited(tvPlay(trackList, source, shuffle: true)),
                  ),
                ),
              ),
            if (loading && empty) const TvLoading(),
            if (!loading && empty) TvMessage(l10n.watchEmptyList),
            if ((albums.value ?? const []).isNotEmpty) shelf(l10n.albums, albums.value!),
            if ((artists.value ?? const []).isNotEmpty) shelf(l10n.artists, artists.value!),
            if (trackList.isNotEmpty) shelf(l10n.tracks, trackList),
          ],
        ),
      ),
    );
  }
}
