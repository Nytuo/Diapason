import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/media_backend.dart';
import 'package:diapason/services/discovery/discovery_service.dart';
import 'package:diapason/services/hidden_items_service.dart';
import 'package:diapason/services/recommendation/radio_engine.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

/// [RadioCatalog] over the configured sources. It only needs what every source offers (search, genres, random,
/// playlists) and uses the extras where they exist.
class LibraryCatalog implements RadioCatalog {
  LibraryCatalog({Random? random}) : _random = random ?? Random();

  static final _log = Logger("LibraryCatalog");
  static const _cacheFor = Duration(minutes: 15);
  static const _playlistsRead = 30;

  final Random _random;
  final _genreIds = <String, (DateTime, Map<String, BaseItemDto>)>{};

  /// Answers kept for a moment: a continuous radio asks for much the same things track after track.
  final _answers = <String, (DateTime, Future<List<BaseItemDto>>)>{};
  static const _answersFor = Duration(minutes: 3);
  static const _maxAnswers = 120;
  (DateTime, List<List<BaseItemDto>>)? _playlists;

  BackendRegistry get _registry => GetIt.instance<BackendRegistry>();
  AggregateBackend get _aggregate => GetIt.instance<AggregateBackend>();

  /// The sources that hold a library of their own (YouTube is a search engine, not a collection).
  Iterable<MediaBackend> get _libraries => _registry.enabled.where((b) => b.config.kind != MediaSourceKind.youtube);

  Future<List<T>> _fromEach<T>(Future<List<T>> Function(MediaBackend) call) async {
    final results = await Future.wait(
      _libraries.map((backend) async {
        try {
          return await call(backend);
        } catch (e) {
          _log.fine("${backend.config.name} gave nothing: $e");
          return <T>[];
        }
      }),
    );
    return results.expand((r) => r).toList();
  }

  List<BaseItemDto> _visible(Iterable<BaseItemDto> items) =>
      items.where((i) => !HiddenItemsService.isHidden(i.id)).toList();

  Future<List<BaseItemDto>> _remembered(String key, Future<List<BaseItemDto>> Function() load) async {
    final now = DateTime.now();
    _answers.removeWhere((_, answer) => now.difference(answer.$1) > _answersFor);
    while (_answers.length >= _maxAnswers) {
      _answers.remove(_answers.keys.first);
    }
    final answer = _answers[key] ??= (now, load());
    try {
      final items = await answer.$2;
      // Nothing may only mean a source was down: ask again next time.
      if (items.isEmpty) _answers.remove(key);
      return List.of(items);
    } catch (_) {
      _answers.remove(key);
      rethrow;
    }
  }

  @override
  Future<List<BaseItemDto>> tracksOf(BaseItemDto seed) async {
    if (seed.type == "MusicGenre") return genreTracks(seed.name ?? "", 40);
    final children = await _aggregate.getItems(parentItem: seed, includeItemTypes: "Audio");
    if (children.isNotEmpty || seed.type != "MusicArtist") return children;
    return artistTracks(seed.name ?? "", 40);
  }

  @override
  Future<List<BaseItemDto>> serverSimilar(BaseItemDto track, int limit) async {
    final backend = _registry.forItem(track);
    if (backend == null || !backend.capabilities.instantMix) return const [];
    return _visible(await backend.getInstantMix(track, limit: limit));
  }

  @override
  Future<List<BaseItemDto>> artistTracks(String artist, int limit) async {
    final key = tasteKey(artist);
    if (key.isEmpty) return const [];
    final found = await _remembered(
      "artist/$key/$limit",
      () => _fromEach((b) => b.getItems(includeItemTypes: "Audio", searchTerm: artist, limit: limit * 2)),
    );
    final own = _visible(found.where((t) => artistKeysOf(t).contains(key)))..shuffle(_random);
    return own.take(limit).toList();
  }

  Future<Map<String, BaseItemDto>> _genresOf(MediaBackend backend) async {
    final cached = _genreIds[backend.sourceId];
    if (cached != null && DateTime.now().difference(cached.$1) < _cacheFor) return cached.$2;
    final genres = await backend.getItems(includeItemTypes: "MusicGenre");
    final byName = {for (final g in genres) tasteKey(g.name ?? ""): g};
    if (byName.isNotEmpty) _genreIds[backend.sourceId] = (DateTime.now(), byName);
    return byName;
  }

  @override
  Future<List<BaseItemDto>> genreTracks(String genre, int limit) async {
    final key = tasteKey(genre);
    if (key.isEmpty) return const [];
    final tracks = await _remembered(
      "genre/$key/$limit",
      () => _fromEach<BaseItemDto>((b) async {
        final match = (await _genresOf(b))[key];
        if (match == null) return const [];
        final found = await b.getItems(
          includeItemTypes: "Audio",
          genreFilter: match.id,
          sortBy: "Random",
          limit: limit,
        );
        // Some sources ignore the genre filter; keep what could be in the genre.
        return found.where((t) => genreKeysOf(t).isEmpty || genreKeysOf(t).contains(key)).take(limit).toList();
      }),
    );
    return _visible(tracks);
  }

  @override
  Future<List<BaseItemDto>> randomTracks(int limit) async {
    final share = (limit / max(1, _libraries.length)).ceil();
    final tracks = await _fromEach(
      (b) async => (await b.getItems(includeItemTypes: "Audio", sortBy: "Random", limit: share)).take(share).toList(),
    );
    return _visible(tracks)..shuffle(_random);
  }

  @override
  Future<List<String>> similarArtists(BaseItemDto track, String artist) async {
    final names = <String>[];
    final backend = _registry.forItem(track);
    if (backend is SimilarArtistSource) {
      names.addAll(await (backend as SimilarArtistSource).similarArtistNames(track));
    }
    if (GetIt.instance.isRegistered<DiscoveryService>()) {
      // Only answers with a Last.fm key set.
      names.addAll((await GetIt.instance<DiscoveryService>().similarArtists(artist)).map((a) => a.name));
    }
    return names.toSet().toList();
  }

  /// Every genre of every source, one entry per name.
  Future<List<BaseItemDto>> genres() async {
    final all = await _fromEach((b) async => (await _genresOf(b)).values.toList());
    final byName = <String, BaseItemDto>{};
    for (final genre in all) {
      byName.putIfAbsent(tasteKey(genre.name ?? ""), () => genre);
    }
    return byName.values.toList();
  }

  Future<List<BaseItemDto>> randomAlbums(int limit) async {
    final share = (limit / max(1, _libraries.length)).ceil();
    final albums = await _fromEach(
      (b) async =>
          (await b.getItems(includeItemTypes: "MusicAlbum", sortBy: "Random", limit: share)).take(share).toList(),
    );
    return _visible(albums)..shuffle(_random);
  }

  /// The newest albums, taking turns between sources.
  Future<List<BaseItemDto>> latestAlbums(int limit, {String sortBy = "DateCreated"}) async {
    final lists = await Future.wait(
      _libraries.map((b) async {
        try {
          return (await b.getItems(
            includeItemTypes: "MusicAlbum",
            sortBy: sortBy,
            sortOrder: "Descending",
            limit: limit,
          )).take(limit).toList();
        } catch (_) {
          return <BaseItemDto>[];
        }
      }),
    );
    final out = <BaseItemDto>[
      for (var i = 0; i < limit; i++)
        for (final list in lists)
          if (i < list.length) list[i],
    ];
    return _visible(out.take(limit));
  }

  Future<List<BaseItemDto>> albumsOf(String artist, int limit) async {
    final key = tasteKey(artist);
    final found = await _fromEach((b) => b.getItems(includeItemTypes: "MusicAlbum", searchTerm: artist, limit: 40));
    return _visible(found.where((a) => artistKeysOf(a).contains(key)).take(limit));
  }

  Future<BaseItemDto?> artistNamed(String name) async {
    final key = tasteKey(name);
    final found = await _fromEach((b) => b.getItems(includeItemTypes: "MusicArtist", searchTerm: name, limit: 10));
    return found.where((a) => tasteKey(a.name ?? "") == key).firstOrNull;
  }

  /// The tracks of up to [_playlistsRead] playlists the user can see, other users' public ones included.
  Future<List<List<BaseItemDto>>> _sharedPlaylists() async {
    final cached = _playlists;
    if (cached != null && DateTime.now().difference(cached.$1) < _cacheFor) return cached.$2;
    final lists = await _fromEach((b) async {
      if (!b.capabilities.playlists) return const <List<BaseItemDto>>[];
      final playlists = (await b.getItems(includeItemTypes: "Playlist")).toList()..shuffle(_random);
      return Future.wait(
        playlists.take(_playlistsRead).map((p) => b.getItems(parentItem: p, includeItemTypes: "Audio")),
      );
    });
    _playlists = (DateTime.now(), lists);
    return lists;
  }

  @override
  Future<List<BaseItemDto>> playlistNeighbours(String artist, int limit) async {
    final key = tasteKey(artist);
    final neighbours = [
      for (final playlist in await _sharedPlaylists())
        if (playlist.any((t) => artistKeysOf(t).contains(key)))
          ...playlist.where((t) => !artistKeysOf(t).contains(key)),
    ]..shuffle(_random);
    return _visible(neighbours.take(limit));
  }
}
