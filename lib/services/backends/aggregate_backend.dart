import 'package:collection/collection.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/backends/media_backend.dart';
import 'package:diapason/services/hidden_items_service.dart';
import 'package:diapason/services/recommendation/recommendation_service.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

class AggregateBackend {
  static final _log = Logger("AggregateBackend");

  BackendRegistry get _registry => GetIt.instance<BackendRegistry>();

  Iterable<MediaBackend> get sources => _registry.enabled;

  Future<List<T>> _fanOut<T>(Future<List<T>> Function(MediaBackend) call) async {
    final backends = sources.toList();
    if (backends.isEmpty) return const [];

    final results = await Future.wait(
      backends.map((backend) async {
        try {
          return await call(backend);
        } catch (e) {
          _log.warning("Source ${backend.config.name} failed; skipping it: $e");
          return <T>[];
        }
      }),
    );
    return results.expand((r) => r).toList();
  }

  /// Fetches items across all enabled backends, then hides items the user
  /// has locally marked as "not interested" (see [HiddenItemsService]).
  /// Hiding is intentionally skipped when [searchTerm] is set, so a search
  /// still surfaces items the user has hidden from browse/home views.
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
  }) async {
    final items = await _getItemsUnfiltered(
      parentItem: parentItem,
      libraryFilter: libraryFilter,
      includeItemTypes: includeItemTypes,
      sortBy: sortBy,
      sortOrder: sortOrder,
      searchTerm: searchTerm,
      filters: filters,
      genreFilter: genreFilter,
      isFavorite: isFavorite,
      artistType: artistType,
      startIndex: startIndex,
      limit: limit,
    );

    if (searchTerm != null && searchTerm.trim().isNotEmpty) return items;
    return items.where((item) => !HiddenItemsService.isHidden(item.id)).toList();
  }

  Future<List<BaseItemDto>> _getItemsUnfiltered({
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
  }) async {
    if (parentItem != null) {
      final backend = _registry.forItem(parentItem);
      if (backend == null) return const [];
      return backend.getItems(
        parentItem: parentItem,
        libraryFilter: libraryFilter,
        includeItemTypes: includeItemTypes,
        sortBy: sortBy,
        sortOrder: sortOrder,
        searchTerm: searchTerm,
        filters: filters,
        genreFilter: genreFilter,
        isFavorite: isFavorite,
        artistType: artistType,
        startIndex: startIndex,
        limit: limit,
      );
    }

    final backends = sources.toList();
    if (backends.isEmpty) return const [];

    if (backends.length == 1) {
      return backends.single.getItems(
        libraryFilter: libraryFilter,
        includeItemTypes: includeItemTypes,
        sortBy: sortBy,
        sortOrder: sortOrder,
        searchTerm: searchTerm,
        filters: filters,
        genreFilter: genreFilter,
        isFavorite: isFavorite,
        artistType: artistType,
        startIndex: startIndex,
        limit: limit,
      );
    }

    final offset = startIndex ?? 0;
    final window = limit == null ? null : offset + limit;

    final items = await _fanOut(
      (backend) => backend.getItems(
        libraryFilter: libraryFilter,
        includeItemTypes: includeItemTypes,
        sortBy: sortBy,
        sortOrder: sortOrder,
        searchTerm: searchTerm,
        filters: filters,
        genreFilter: genreFilter,
        isFavorite: isFavorite,
        artistType: artistType,
        startIndex: 0,
        limit: window,
      ),
    );

    items.sort((a, b) => (a.nameForSorting ?? "").compareTo(b.nameForSorting ?? ""));
    if (sortOrder?.toLowerCase().contains("desc") ?? false) {
      final reversed = items.reversed.toList();
      items
        ..clear()
        ..addAll(reversed);
    }

    if (offset >= items.length) return const [];
    return items.sublist(offset, window == null ? items.length : window.clamp(0, items.length));
  }

  Future<BaseItemDto?> getItemById(BaseItemId id) async => _registry.forItemId(id)?.getItemById(id);

  /// Fewer similar tracks than this from a server aren't a mix.
  static const _usefulMix = 5;

  /// Tracks similar to [item]. Jellyfin and YouTube have their own recommendations; for everything else (Subsonic
  /// servers only know similar songs with an online agent configured), and whenever those come up short, Diapason's
  /// own [RadioEngine] builds the mix from the whole library.
  Future<List<BaseItemDto>> getInstantMix(BaseItemDto item, {int? limit}) async {
    final backend = _registry.forItem(item);
    if (backend == null) return const [];

    final kind = backend.config.kind;
    var server = const <BaseItemDto>[];
    if (kind == MediaSourceKind.jellyfin || kind == MediaSourceKind.youtube) {
      try {
        if (backend.capabilities.instantMix) server = await backend.getInstantMix(item, limit: limit);
      } catch (e) {
        _log.warning("Instant mix from ${backend.config.name} failed: $e");
      }
      if (server.length >= _usefulMix || kind == MediaSourceKind.youtube) return server;
    }

    try {
      final mix = await RecommendationService.instance.mix(item, limit: limit ?? 50);
      return mix.length > server.length ? mix : server;
    } catch (e, stack) {
      _log.warning("Could not build a mix for ${item.name}", e, stack);
      return server;
    }
  }

  Future<List<BaseItemDto>> getRadioStations() => _fanOut((backend) => backend.getRadioStations());

  Future<PlayableSource> resolveStream(BaseItemDto item, {required bool transcode, String? playSessionId}) =>
      _registry.backendFor(item).resolveStream(item, transcode: transcode, playSessionId: playSessionId);

  Future<PlayableSource> resolveDownload(BaseItemDto item, {DownloadProfile? transcodingProfile}) =>
      _registry.backendFor(item).resolveDownload(item, transcodingProfile: transcodingProfile);

  Uri? imageUrl(BaseItemDto item, {int? maxWidth, int? maxHeight, int? quality, String? format}) => _registry
      .forItem(item)
      ?.imageUrl(item, maxWidth: maxWidth, maxHeight: maxHeight, quality: quality, format: format);

  /// Headers [imageUrl] needs for [item]; non-empty only for backends whose images are authenticated.
  Map<String, String> imageHeaders(BaseItemDto item) => _registry.forItem(item)?.imageHeaders ?? const {};

  Future<LyricDto?> getLyrics(BaseItemDto item) async => _registry.forItem(item)?.getLyrics(item);

  Future<bool> setFavorite(BaseItemDto item, {required bool isFavorite}) async {
    final backend = _registry.forItem(item);
    if (backend == null || !backend.capabilities.favorites) return false;

    await backend.setFavorite(item, isFavorite: isFavorite);
    return true;
  }

  Iterable<MediaBackend> get playlistCapableSources => sources.where((b) => b.capabilities.playlists);

  Future<BaseItemDto?> createPlaylist(
    String name, {
    List<BaseItemId> itemIds = const [],
    MediaBackend? source,
    bool isPublic = true,
  }) async {
    // The first item's source, unless it can't hold playlists (YouTube): then the first source that can.
    final backend =
        source ??
        itemIds.map(_registry.forItemId).nonNulls.where((b) => b.capabilities.playlists).firstOrNull ??
        playlistCapableSources.firstOrNull;
    if (backend == null || !backend.capabilities.playlists) return null;

    final ownItemIds = itemIds.where((id) => _registry.forItemId(id) == backend).toList();
    return backend.createPlaylist(name, itemIds: ownItemIds, isPublic: isPublic);
  }

  Future<bool> addToPlaylist(BaseItemDto playlist, List<BaseItemId> itemIds) async {
    final backend = _registry.forItem(playlist);
    if (backend == null || !backend.capabilities.playlists) return false;

    final ownItemIds = itemIds.where((id) => _registry.forItemId(id) == backend).toList();
    if (ownItemIds.isEmpty) return false;

    await backend.addToPlaylist(playlist, ownItemIds);
    return true;
  }

  Future<bool> removeFromPlaylist(BaseItemDto playlist, List<String> playlistItemIds) async {
    final backend = _registry.forItem(playlist);
    if (backend == null || !backend.capabilities.playlists) return false;

    await backend.removeFromPlaylist(playlist, playlistItemIds);
    return true;
  }

  Future<bool> updatePlaylistMetadata(BaseItemDto playlist, {String? name, bool? isPublic}) async {
    final backend = _registry.forItem(playlist);
    if (backend == null || !backend.capabilities.playlists) return false;

    await backend.updatePlaylistMetadata(playlist, name: name, isPublic: isPublic);
    return true;
  }

  Future<bool> reorderPlaylist(BaseItemDto playlist, List<BaseItemId> orderedItemIds) async {
    final backend = _registry.forItem(playlist);
    if (backend == null || !backend.capabilities.playlists) return false;

    final ownItemIds = orderedItemIds.where((id) => _registry.forItemId(id) == backend).toList();
    await backend.reorderPlaylist(playlist, ownItemIds);
    return true;
  }
}
