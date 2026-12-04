import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/playback_event.dart';

/// Names compared across sources: case and spacing don't count.
String tasteKey(String name) => name.trim().toLowerCase().replaceAll(RegExp(r"\s+"), " ");

/// The artists an item is credited to, as [tasteKey]s.
Set<String> artistKeysOf(BaseItemDto item) => {
  for (final name in [...?item.artists, ?item.albumArtist, ...?item.albumArtists?.map((a) => a.name)])
    if (name != null && name.trim().isNotEmpty) tasteKey(name),
};

Set<String> genreKeysOf(BaseItemDto item) => {
  for (final name in item.genres ?? const <String>[])
    if (name.trim().isNotEmpty) tasteKey(name),
};

/// What the listener likes, learned from their own listening history, favourites and the server's most played albums.
///
/// Recent listens weigh more than old ones, and a track skipped early counts against it.
class TasteProfile {
  TasteProfile._();

  static final empty = TasteProfile._();

  /// How long it takes for a listen to count half as much.
  static const halfLife = Duration(days: 45);

  /// Listens closer together than this belong to the same session, whose artists are then related.
  static const sessionGap = Duration(minutes: 30);

  final _artists = <String, double>{};
  final _genres = <String, double>{};
  final _albums = <String, double>{};
  final _artistNames = <String, String>{};
  final _genreNames = <String, String>{};
  final _plays = <String, int>{};
  final _skips = <String, int>{};
  final _lastPlayed = <String, DateTime>{};
  final _together = <String, Map<String, double>>{};
  final _playedAlbums = <String>{};

  /// Albums listened to lately, newest first, without repeats.
  final recentAlbumIds = <String>[];

  /// Tracks listened to lately, newest first, without repeats.
  final recentTrackIds = <String>[];

  final _albumPlays = <String, int>{};

  /// The albums played again and again, most played first. A single listen doesn't count.
  List<String> oftenPlayedAlbumIds([int count = 20]) {
    final often = _albumPlays.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in often.take(count)) e.key];
  }

  /// Artists listened to lately, newest first, without repeats.
  final recentArtists = <String>[];

  bool get isEmpty => _artists.isEmpty && _genres.isEmpty;

  factory TasteProfile.build({
    Iterable<PlaybackEvent> listens = const [],
    Iterable<BaseItemDto> favorites = const [],
    Iterable<BaseItemDto> frequent = const [],
    DateTime? now,
  }) {
    final profile = TasteProfile._();
    final today = now ?? DateTime.now();
    final ordered = listens.toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final session = <String>[];
    DateTime? previous;
    for (final event in ordered) {
      final age = today.difference(event.timestamp).inHours / 24;
      final decay = pow(0.5, max(age, 0) / halfLife.inDays).toDouble();
      final heard = event.trackSeconds > 0 ? (event.secondsListened / event.trackSeconds).clamp(0.0, 1.0) : 0.5;
      final skipped = !event.wasCompleted && heard < 0.25;
      final weight = decay * (event.wasCompleted ? 1.0 : (skipped ? -0.4 : heard * 0.5));

      final artist = tasteKey(event.artistName);
      if (artist.isNotEmpty) {
        profile._artists.update(artist, (v) => v + weight, ifAbsent: () => weight);
        profile._artistNames[artist] = event.artistName;
      }
      final genre = event.genre;
      if (genre != null && genre.trim().isNotEmpty) {
        profile._genres.update(tasteKey(genre), (v) => v + weight, ifAbsent: () => weight);
        profile._genreNames[tasteKey(genre)] = genre;
      }
      if (skipped) {
        profile._skips.update(event.trackId, (v) => v + 1, ifAbsent: () => 1);
        continue;
      }
      profile._plays.update(event.trackId, (v) => v + 1, ifAbsent: () => 1);
      profile._lastPlayed[event.trackId] = event.timestamp;
      profile.recentTrackIds
        ..remove(event.trackId)
        ..insert(0, event.trackId);
      final album = event.albumId;
      if (album != null && album.isNotEmpty) {
        profile._albums.update(album, (v) => v + weight, ifAbsent: () => weight);
        profile._playedAlbums.add(album);
        profile._albumPlays.update(album, (v) => v + 1, ifAbsent: () => 1);
        profile.recentAlbumIds
          ..remove(album)
          ..insert(0, album);
      }
      if (artist.isEmpty) continue;
      profile.recentArtists
        ..remove(event.artistName)
        ..insert(0, event.artistName);
      if (previous != null && event.timestamp.difference(previous) > sessionGap) session.clear();
      previous = event.timestamp;
      for (final other in session.toSet()) {
        if (other != artist) profile._relate(artist, other, decay);
      }
      session.add(artist);
      if (session.length > 8) session.removeAt(0);
    }

    void like(BaseItemDto item, double weight) {
      for (final name in [?item.albumArtist, if (item.albumArtist == null) ...?item.artists]) {
        final key = tasteKey(name);
        if (key.isEmpty) continue;
        profile._artists.update(key, (v) => v + weight, ifAbsent: () => weight);
        profile._artistNames.putIfAbsent(key, () => name);
      }
      for (final name in item.genres ?? const <String>[]) {
        final key = tasteKey(name);
        if (key.isEmpty) continue;
        profile._genres.update(key, (v) => v + weight, ifAbsent: () => weight);
        profile._genreNames.putIfAbsent(key, () => name);
      }
    }

    for (final item in favorites) {
      like(item, 1.5);
    }
    for (final (rank, item) in frequent.indexed) {
      like(item, 1.2 / (1 + rank * 0.15));
    }
    return profile;
  }

  void _relate(String a, String b, double weight) {
    (_together[a] ??= {}).update(b, (v) => v + weight, ifAbsent: () => weight);
    (_together[b] ??= {}).update(a, (v) => v + weight, ifAbsent: () => weight);
  }

  static double _share(Map<String, double> scores, String key) {
    final value = scores[key];
    if (value == null || scores.isEmpty) return 0;
    final top = scores.values.fold(0.0, max);
    return top <= 0 ? min(value, 0) : (value / top).clamp(-1.0, 1.0);
  }

  /// -1..1: how much [artist] is liked, 1 being the favourite one.
  double artistAffinity(String artist) => _share(_artists, tasteKey(artist));

  double genreAffinity(String genre) => _share(_genres, tasteKey(genre));

  /// -1..1: how well [item] fits the listener's taste.
  double affinity(BaseItemDto item) {
    final artist = artistKeysOf(item).fold(0.0, (best, a) => max(best, _share(_artists, a)));
    final genres = genreKeysOf(item);
    final genre = genres.fold(0.0, (best, g) => max(best, _share(_genres, g)));
    final album = _share(_albums, item.id.raw);
    return (artist * 0.65 + genre * 0.35 + album * 0.15).clamp(-1.0, 1.0);
  }

  List<String> _top(Map<String, double> scores, Map<String, String> names, int count) {
    final ranked = scores.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in ranked.take(count)) names[e.key] ?? e.key];
  }

  List<String> topArtists([int count = 10]) => _top(_artists, _artistNames, count);

  List<String> topGenres([int count = 10]) => _top(_genres, _genreNames, count);

  /// Artists often heard in the same sessions as [artist], with a 0..1 strength.
  Map<String, double> heardWith(String artist) {
    final links = _together[tasteKey(artist)];
    if (links == null || links.isEmpty) return const {};
    final top = links.values.fold(0.0, max);
    return {for (final e in links.entries) e.key: e.value / top};
  }

  /// Whether the listener has never played [item] themselves, e.g. something another user added to the library.
  bool isUnheard(BaseItemDto item) {
    if ((item.userData?.playCount ?? 0) > 0) return false;
    if (item.type == "MusicAlbum") return !_playedAlbums.contains(item.id.raw);
    return !_plays.containsKey(item.id.raw);
  }

  DateTime? lastPlayed(BaseItemDto item) => _lastPlayed[item.id.raw];

  int skips(BaseItemDto item) => _skips[item.id.raw] ?? 0;
}
