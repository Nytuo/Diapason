import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/recommendation/library_catalog.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/services/recommendation/recommendation_service.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

class BecauseYouListened {
  const BecauseYouListened(this.artist, this.albums);

  final String artist;
  final List<BaseItemDto> albums;
}

/// Everything the smart home page shows.
class HomeFeed {
  const HomeFeed({
    this.jumpBackIn = const [],
    this.oftenPlayed = const [],
    this.mixSeeds = const [],
    this.picks = const [],
    this.recentlyAdded = const [],
    this.because = const [],
    this.newToYou = const [],
    this.rediscover = const [],
    this.genres = const [],
  });

  /// Albums and single tracks listened to lately.
  final List<BaseItemDto> jumpBackIn;

  /// Albums played again and again.
  final List<BaseItemDto> oftenPlayed;

  /// Favourite artists and genres, each the start of a mix.
  final List<BaseItemDto> mixSeeds;

  /// Songs chosen for the listener.
  final List<BaseItemDto> picks;
  final List<BaseItemDto> recentlyAdded;
  final List<BecauseYouListened> because;

  /// Albums close to the listener's taste that they never played, e.g. what other users added.
  final List<BaseItemDto> newToYou;

  /// Favourites not heard in a long while.
  final List<BaseItemDto> rediscover;
  final List<BaseItemDto> genres;

  bool get isEmpty => jumpBackIn.isEmpty && picks.isEmpty && recentlyAdded.isEmpty && genres.isEmpty;

  static const jumpBackInSize = 12;

  /// Mostly albums with a track every third place; either kind fills in when the other runs out.
  static List<BaseItemDto> mixRecent(List<BaseItemDto> albums, List<BaseItemDto> tracks) {
    // A track whose album already has a tile adds less than one from elsewhere.
    final shown = albums.take(jumpBackInSize * 2 ~/ 3).map((a) => a.id).toSet();
    final singles = [
      ...tracks.where((t) => !shown.contains(t.albumId)),
      ...tracks.where((t) => shown.contains(t.albumId)),
    ];
    final out = <BaseItemDto>[];
    var album = 0;
    var track = 0;
    while (out.length < jumpBackInSize && (album < albums.length || track < singles.length)) {
      final wantsTrack = out.length % 3 == 2;
      if (track < singles.length && (wantsTrack || album >= albums.length)) {
        out.add(singles[track++]);
      } else {
        out.add(albums[album++]);
      }
    }
    return out;
  }
}

class HomeFeedBuilder {
  HomeFeedBuilder({LibraryCatalog? catalog, Random? random})
    : _catalog = catalog ?? LibraryCatalog(random: random),
      _random = random ?? Random();

  static const _forgottenAfter = Duration(days: 60);

  final LibraryCatalog _catalog;
  final Random _random;

  Future<T> _or<T>(T fallback, Future<T> Function() load) async {
    try {
      return await load();
    } catch (_) {
      return fallback;
    }
  }

  Future<HomeFeed> build({required TasteProfile taste, required double discovery, DateTime? now}) async {
    final knowledge = await RecommendationService.instance.knowledge();
    final aggregate = GetIt.instance<AggregateBackend>();
    const none = <BaseItemDto>[];

    final (added, played, frequent, randomAlbums, allGenres, randomTracks, favorites) = await (
      _or(none, () => _catalog.latestAlbums(24)),
      _or(none, () => _catalog.latestAlbums(12, sortBy: "DatePlayed")),
      _or(none, () => _catalog.latestAlbums(24, sortBy: "PlayCount")),
      _or(none, () => _catalog.randomAlbums(200)),
      _or(none, _catalog.genres),
      _or(none, () => _catalog.randomTracks(120)),
      _or(none, () => aggregate.getItems(includeItemTypes: "Audio", filters: "IsFavorite", isFavorite: true)),
    ).wait;
    knowledge.observe([...added, ...randomAlbums, ...randomTracks]);

    final recent = await Future.wait(
      taste.recentAlbumIds.take(8).map((id) => _or<BaseItemDto?>(null, () => aggregate.getItemById(BaseItemId(id)))),
    );
    final recentAlbums = <BaseItemId, BaseItemDto>{
      for (final album in [...recent.nonNulls, ...played]) album.id: album,
    }.values.toList();
    Future<List<BaseItemDto>> resolve(Iterable<String> ids) async => (await Future.wait(
      ids.map((id) => _or<BaseItemDto?>(null, () => aggregate.getItemById(BaseItemId(id)))),
    )).nonNulls.toList();
    var recentTracks = await resolve(taste.recentTrackIds.take(8));
    if (recentTracks.isEmpty) {
      // No history here yet: take the server's, where it dates its plays.
      recentTracks = (await _or(
        none,
        () => aggregate.getItems(includeItemTypes: "Audio", sortBy: "DatePlayed", sortOrder: "Descending", limit: 30),
      )).where((t) => t.userData?.lastPlayedDate != null).take(8).toList();
    }
    final jumpBackIn = HomeFeed.mixRecent(recentAlbums, recentTracks);

    final often = <BaseItemId, BaseItemDto>{
      for (final album in [
        ...await resolve(taste.oftenPlayedAlbumIds(16)),
        ...frequent.where((a) => (a.userData?.playCount ?? 0) > 0),
      ])
        album.id: album,
    }.values.take(20).toList();

    // Mixes: the favourite artists and genres; on a fresh install, a random few.
    final artistNames = taste.topArtists(4);
    if (artistNames.isEmpty) {
      artistNames.addAll({...randomAlbums.map((a) => a.albumArtist).nonNulls}.take(3));
    }
    final artists = (await Future.wait(
      artistNames.map((n) => _or<BaseItemDto?>(null, () => _catalog.artistNamed(n))),
    )).nonNulls.toList();
    final genreByName = {for (final g in allGenres) tasteKey(g.name ?? ""): g};
    final liked = [for (final name in taste.topGenres(16)) ?genreByName[tasteKey(name)]];
    final others = allGenres.where((g) => !liked.contains(g)).toList()
      ..sort((a, b) => (b.childCount ?? 0).compareTo(a.childCount ?? 0));
    final genres = [...liked, ...others].take(16).toList();
    final mixSeeds = [...artists, ...genres.take(3)];

    // Songs: from the liked genres and artists, with a share of the unknown.
    final pool = <BaseItemId, BaseItemDto>{
      for (final t in [
        for (final list in await Future.wait([
          for (final genre in genres.take(3)) _or(none, () => _catalog.genreTracks(genre.name ?? "", 50)),
          for (final name in artistNames.take(3)) _or(none, () => _catalog.artistTracks(name, 15)),
        ]))
          ...list,
        ...randomTracks,
      ])
        t.id: t,
    }.values.toList();
    double score(BaseItemDto item) =>
        taste.affinity(item) * (1 - discovery * 0.6) +
        (taste.isUnheard(item) ? discovery * 0.5 : 0) +
        _random.nextDouble() * 0.6;
    List<BaseItemDto> best(Iterable<BaseItemDto> items, int count, int perArtist) {
      final scored = [for (final i in items) (i, score(i))]..sort((a, b) => b.$2.compareTo(a.$2));
      final seen = <String, int>{};
      return [
        for (final (item, _) in scored)
          if (seen.update(artistKeysOf(item).firstOrNull ?? item.id.raw, (v) => v + 1, ifAbsent: () => 1) <= perArtist)
            item,
      ].take(count).toList();
    }

    final picks = best(pool, 18, 2);
    final newToYou = best(randomAlbums.where(taste.isUnheard), 20, 2);

    final because = <BecauseYouListened>[];
    final shown = <BaseItemId>{...newToYou.map((a) => a.id), ...jumpBackIn.map((a) => a.id)};
    for (final artist in {...taste.recentArtists.take(2), ...artistNames.take(2)}) {
      if (because.length >= 2) break;
      if (knowledge.shouldAsk(artist)) {
        final item = artists.where((a) => tasteKey(a.name ?? "") == tasteKey(artist)).firstOrNull;
        if (item != null) {
          knowledge.addSimilar(artist, await _or(const <String>[], () => _catalog.similarArtists(item, artist)));
          knowledge.markAsked(artist);
        }
      }
      final related = {...knowledge.similarTo(artist, limit: 8).keys, ...taste.heardWith(artist).keys}.take(10);
      final albums = (await Future.wait(
        related.map((name) => _or(none, () => _catalog.albumsOf(name, 3))),
      )).expand((a) => a).where((a) => shown.add(a.id)).toList()..shuffle(_random);
      if (albums.length >= 3) because.add(BecauseYouListened(artist, albums.take(16).toList()));
    }

    final today = now ?? DateTime.now();
    final rediscover = favorites.where((t) {
      final last = taste.lastPlayed(t) ?? DateTime.tryParse(t.userData?.lastPlayedDate ?? "");
      return last == null || today.difference(last) > _forgottenAfter;
    }).toList()..shuffle(_random);

    return HomeFeed(
      jumpBackIn: jumpBackIn.isEmpty ? added.take(8).toList() : jumpBackIn,
      oftenPlayed: often,
      mixSeeds: mixSeeds,
      picks: picks,
      recentlyAdded: added,
      because: because,
      newToYou: newToYou,
      rediscover: rediscover.take(18).toList(),
      genres: genres,
    );
  }
}

/// The smart home page's content. Built once and kept until asked to refresh, so scrolling around or changing tabs
/// never reshuffles the suggestions.
final homeFeedProvider = FutureProvider<HomeFeed>((ref) async {
  ref.watch(finampSettingsProvider.isOffline);
  ref.watch(FinampUserHelper.finampCurrentUserProvider.select((u) => u?.currentViewId));
  final discovery = ref.watch(discoveryLevelProvider);
  final taste = await RecommendationService.instance.taste(fresh: true);
  return HomeFeedBuilder().build(taste: taste, discovery: discovery.value);
});
