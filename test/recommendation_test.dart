import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/playback_event.dart';
import 'package:diapason/services/recommendation/music_knowledge.dart';
import 'package:diapason/services/recommendation/radio_engine.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:diapason/services/backends/item_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

final _map = ItemMapper('src');

BaseItemDto _track(String id, String artist, String genre, {int year = 2000, int playCount = 0, String? album}) =>
    _map.track(
      nativeId: id,
      name: 'song $id',
      artist: artist,
      artistNativeId: artist,
      albumNativeId: album ?? 'album-$id',
      album: album ?? 'album-$id',
      genres: [genre],
      productionYear: year,
      playCount: playCount,
    );

class _Catalog implements RadioCatalog {
  _Catalog(this.library);

  final List<BaseItemDto> library;

  @override
  Future<List<BaseItemDto>> tracksOf(BaseItemDto seed) async =>
      library.where((t) => artistKeysOf(t).contains(tasteKey(seed.name!))).toList();

  /// A server without an online agent, like a bare Navidrome.
  @override
  Future<List<BaseItemDto>> serverSimilar(BaseItemDto track, int limit) async => throw StateError('no agent');

  @override
  Future<List<BaseItemDto>> artistTracks(String artist, int limit) async =>
      library.where((t) => artistKeysOf(t).contains(tasteKey(artist))).take(limit).toList();

  @override
  Future<List<BaseItemDto>> genreTracks(String genre, int limit) async =>
      library.where((t) => genreKeysOf(t).contains(tasteKey(genre))).take(limit).toList();

  @override
  Future<List<BaseItemDto>> randomTracks(int limit) async => library.take(limit).toList();

  @override
  Future<List<String>> similarArtists(BaseItemDto track, String artist) async => const [];

  @override
  Future<List<BaseItemDto>> playlistNeighbours(String artist, int limit) async => const [];
}

PlaybackEvent _listen(String track, String artist, DateTime at, {bool completed = true, double seconds = 200}) =>
    PlaybackEvent(
      trackId: _map.id(track).raw,
      trackTitle: track,
      artistName: artist,
      genre: 'Rock',
      timestamp: at,
      secondsListened: seconds,
      trackSeconds: 200,
      wasCompleted: completed,
    );

void main() {
  final now = DateTime(2026, 6, 1);

  group('TasteProfile', () {
    test('recent listens outweigh old ones and early skips count against', () {
      final taste = TasteProfile.build(
        now: now,
        listens: [
          for (var i = 0; i < 4; i++) _listen('old$i', 'Old Love', now.subtract(const Duration(days: 150))),
          for (var i = 0; i < 2; i++) _listen('new$i', 'New Love', now.subtract(Duration(days: 1, minutes: i * 4))),
          _listen('bad', 'Skipped', now.subtract(const Duration(days: 1)), completed: false, seconds: 5),
        ],
      );

      expect(taste.topArtists(), ['New Love', 'Old Love']);
      expect(taste.artistAffinity('skipped'), lessThan(0));
      expect(taste.isUnheard(_track('new0', 'New Love', 'Rock')), isFalse);
      expect(taste.isUnheard(_track('bad', 'Skipped', 'Rock')), isTrue);
      expect(taste.skips(_track('bad', 'Skipped', 'Rock')), 1);
    });

    test('artists heard in one session are related', () {
      final taste = TasteProfile.build(
        now: now,
        listens: [
          _listen('a', 'A', now.subtract(const Duration(hours: 5))),
          _listen('b', 'B', now.subtract(const Duration(hours: 5, minutes: -4))),
          _listen('c', 'C', now.subtract(const Duration(hours: 1))),
        ],
      );
      expect(taste.heardWith('a').keys, ['b']);
    });
  });

  group('RadioEngine', () {
    final library = [
      for (var i = 0; i < 30; i++) _track('rock$i', 'Rocker ${i % 10}', 'Rock', year: 1995 + i % 10),
      for (var i = 0; i < 60; i++) _track('polka$i', 'Polka ${i % 12}', 'Polka', year: 1950),
    ];

    Future<List<BaseItemDto>> mix(BaseItemDto seed, {int limit = 20}) => RadioEngine(
      catalog: _Catalog(library),
      knowledge: MusicKnowledge(),
      random: Random(4),
    ).mix(seed, taste: TasteProfile.empty, limit: limit, now: now);

    test('without server suggestions the mix still stays in the genre, seed first, nothing twice', () async {
      final result = await mix(library.first);

      expect(result.first.id, library.first.id);
      expect(result, hasLength(20));
      expect(result.map((t) => t.id).toSet(), hasLength(20));
      expect(result.where((t) => t.genres!.single == 'Rock').length, greaterThanOrEqualTo(18));
    });

    test('no artist takes over and none plays twice in a row', () async {
      final result = await mix(library.first);
      final artists = [for (final t in result) t.albumArtist!];
      for (final artist in artists.toSet()) {
        expect(artists.where((a) => a == artist).length, lessThanOrEqualTo(5), reason: artist);
      }
      var repeats = 0;
      for (var i = 1; i < artists.length; i++) {
        if (artists[i] == artists[i - 1]) repeats++;
      }
      expect(repeats, lessThanOrEqualTo(1));
    });

    test('an artist seed opens with one of their tracks', () async {
      final result = await mix(_map.artist(nativeId: 'x', name: 'Rocker 3'), limit: 10);
      expect(result.first.albumArtist, 'Rocker 3');
      expect(result, hasLength(10));
    });
  });

  test('MusicKnowledge relates artists by genre and by what sources say', () {
    final knowledge = MusicKnowledge()
      ..observe([_track('1', 'A', 'Rock'), _track('2', 'B', 'Rock'), _track('3', 'C', 'Polka')])
      ..addSimilar('A', ['Z']);

    expect(knowledge.similarTo('a').keys, containsAll(['z', 'b']));
    expect(knowledge.similarTo('a').keys, isNot(contains('c')));
  });
}
