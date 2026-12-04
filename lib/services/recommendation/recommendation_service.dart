import 'dart:async';
import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/playback_event.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/recommendation/library_catalog.dart';
import 'package:diapason/services/recommendation/music_knowledge.dart';
import 'package:diapason/services/recommendation/radio_engine.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:diapason/utils/isar_availability.dart';
import 'package:get_it/get_it.dart';
import 'package:isar_community/isar.dart';
import 'package:logging/logging.dart';

/// Entry point to taste-based suggestions: keeps the taste profile and the knowledge base, and runs the radio engine.
class RecommendationService {
  RecommendationService({RadioCatalog? catalog, MusicKnowledge? knowledge})
    : _catalog = catalog,
      _knowledge = knowledge;

  static RecommendationService get instance {
    if (!GetIt.instance.isRegistered<RecommendationService>()) {
      GetIt.instance.registerSingleton(RecommendationService());
    }
    return GetIt.instance<RecommendationService>();
  }

  static final _log = Logger("Recommendations");
  static const _tasteAge = Duration(minutes: 10);
  static const _history = Duration(days: 180);

  RadioCatalog? _catalog;
  MusicKnowledge? _knowledge;
  Future<MusicKnowledge>? _opening;
  (DateTime, TasteProfile)? _taste;

  Future<MusicKnowledge> knowledge() async => _knowledge ?? (_knowledge = await (_opening ??= MusicKnowledge.open()));

  Future<RadioEngine> engine() async =>
      RadioEngine(catalog: _catalog ??= LibraryCatalog(), knowledge: await knowledge());

  Future<List<PlaybackEvent>> _listens() async {
    if (!isarAvailable || !GetIt.instance.isRegistered<Isar>()) return const [];
    try {
      return await GetIt.instance<Isar>().playbackEvents
          .filter()
          .timestampGreaterThan(DateTime.now().subtract(_history))
          .findAll();
    } catch (e) {
      _log.warning("Could not read the listening history: $e");
      return const [];
    }
  }

  Future<List<BaseItemDto>> _quietly(Future<List<BaseItemDto>> Function() load) async {
    try {
      return await load();
    } catch (e) {
      _log.fine("A taste source failed: $e");
      return const [];
    }
  }

  /// The listener's taste, rebuilt at most every few minutes unless [fresh].
  Future<TasteProfile> taste({bool fresh = false}) async {
    final cached = _taste;
    if (!fresh && cached != null && DateTime.now().difference(cached.$1) < _tasteAge) return cached.$2;
    final aggregate = GetIt.instance<AggregateBackend>();
    final results = await Future.wait([
      _quietly(
        () => aggregate.getItems(includeItemTypes: "Audio", filters: "IsFavorite", isFavorite: true, limit: 200),
      ),
      _quietly(
        () =>
            aggregate.getItems(includeItemTypes: "MusicAlbum", sortBy: "PlayCount", sortOrder: "Descending", limit: 30),
      ),
    ]);
    (await knowledge()).observe([...results[0], ...results[1]]);
    final profile = TasteProfile.build(
      listens: await _listens(),
      favorites: results[0].take(200),
      frequent: results[1],
    );
    _taste = (DateTime.now(), profile);
    return profile;
  }

  /// A radio for [seed]; see [RadioEngine.mix].
  Future<List<BaseItemDto>> mix(BaseItemDto seed, {int limit = 50, Random? random}) async {
    await RecommendationPrefs.load();
    return (await engine()).mix(
      seed,
      taste: await taste(),
      limit: limit,
      discovery: RecommendationPrefs.discovery.value,
    );
  }

  /// Albums close to [seed] (a track or album), best first, for album radios.
  Future<List<BaseItemDto>> similarAlbums(BaseItemDto seed, {int limit = 20}) async {
    final tracks = await mix(seed, limit: limit * 5);
    final own = seed.type == "MusicAlbum" ? seed.id : seed.albumId;
    final ids = <BaseItemId>{
      for (final track in tracks)
        if (track.albumId != null && track.albumId != own) track.albumId!,
    };
    final aggregate = GetIt.instance<AggregateBackend>();
    final albums = await Future.wait(
      ids.take(limit).map((id) async {
        try {
          return await aggregate.getItemById(id);
        } catch (_) {
          return null;
        }
      }),
    );
    return albums.nonNulls.toList();
  }
}
