import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/recommendation/music_knowledge.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:logging/logging.dart';

/// Where the [RadioEngine] finds candidates. Every method may return nothing.
abstract interface class RadioCatalog {
  /// Tracks standing for an album, artist, genre or playlist seed.
  Future<List<BaseItemDto>> tracksOf(BaseItemDto seed);

  /// What the server itself considers similar to [track].
  Future<List<BaseItemDto>> serverSimilar(BaseItemDto track, int limit);

  Future<List<BaseItemDto>> artistTracks(String artist, int limit);

  Future<List<BaseItemDto>> genreTracks(String genre, int limit);

  /// Random tracks from the whole library, whoever added them.
  Future<List<BaseItemDto>> randomTracks(int limit);

  /// Artists that servers or online services call similar to the artist of [track], best first.
  Future<List<String>> similarArtists(BaseItemDto track, String artist);

  /// Tracks of shared playlists (the listener's and other users') that include [artist].
  Future<List<BaseItemDto>> playlistNeighbours(String artist, int limit);
}

class _Candidate {
  _Candidate(this.item);

  final BaseItemDto item;
  final signals = <double>[];

  /// Found through something related to the seed, not just pulled at random.
  bool related = false;
  double score = 0;
}

/// Builds a radio from any library: candidates come from several independent angles (the server's suggestions, the
/// same and similar artists, genres, shared playlists, random picks), are scored against the seed and the listener's
/// taste, then drawn at random in proportion to their score, with limits so one artist or album can't take over.
class RadioEngine {
  RadioEngine({required this.catalog, required this.knowledge, Random? random}) : _random = random ?? Random();

  static final _log = Logger("RadioEngine");

  final RadioCatalog catalog;
  final MusicKnowledge knowledge;
  final Random _random;

  Future<List<BaseItemDto>> _safe(Future<List<BaseItemDto>> Function() source, String what) async {
    try {
      return await source();
    } catch (e) {
      _log.fine("Radio source '$what' failed: $e");
      return const [];
    }
  }

  /// A mix for [seed], at most [limit] tracks long. Like a server's instant mix it starts with the seed itself (or,
  /// for an album, artist or genre, with one of its tracks).
  ///
  /// [discovery] runs from 0 (stick to what the listener knows) to 1 (favour what they never played).
  Future<List<BaseItemDto>> mix(
    BaseItemDto seed, {
    required TasteProfile taste,
    int limit = 50,
    double discovery = 0.5,
    Set<String> exclude = const {},
    DateTime? now,
  }) async {
    final isTrack = seed.type == "Audio";
    final seeds = isTrack ? [seed] : (await _safe(() => catalog.tracksOf(seed), "seed")).toList()
      ..shuffle(_random);
    if (seeds.isEmpty) return const [];
    final opener = seeds.first;
    final samples = seeds.take(isTrack ? 1 : 12).toList();

    knowledge.observe(samples);
    final seedArtistNames = <String, String>{};
    final seedGenreNames = <String, String>{};
    for (final track in samples) {
      final artist = track.albumArtist ?? track.artists?.firstOrNull;
      if (artist != null) seedArtistNames[tasteKey(artist)] = artist;
      for (final genre in track.genres ?? const <String>[]) {
        seedGenreNames[tasteKey(genre)] = genre;
      }
    }
    if (seed.type == "MusicGenre" && seed.name != null) seedGenreNames[tasteKey(seed.name!)] = seed.name!;
    final seedArtists = seedArtistNames.keys.toSet();
    // A track without genre tags borrows what is known of its artist.
    final seedGenres = seedGenreNames.isNotEmpty
        ? seedGenreNames.keys.toSet()
        : {for (final a in seedArtists) ...knowledge.genresOf(a)};
    final years = samples.map((t) => t.productionYear).nonNulls.toList()..sort();
    final year = years.isEmpty ? null : years[years.length ~/ 2];

    final candidates = <String, _Candidate>{};
    final bySong = <String, _Candidate>{};
    void add(Iterable<BaseItemDto> items, double Function(int rank, BaseItemDto item) signal, {bool related = true}) {
      for (final (rank, item) in items.indexed) {
        if (item.type != "Audio" || exclude.contains(item.id.raw) || item.id == opener.id) continue;
        // The same song from two sources or two users' folders counts once.
        final song = "${tasteKey(item.name ?? item.id.raw)}\u0000${artistKeysOf(item).firstOrNull ?? ""}";
        if (isTrack && song == "${tasteKey(seed.name ?? "")}\u0000${artistKeysOf(seed).firstOrNull ?? ""}") continue;
        final candidate = candidates[item.id.raw] ?? bySong[song] ?? (candidates[item.id.raw] = _Candidate(item));
        bySong[song] = candidate;
        candidate.signals.add(signal(rank, item));
        candidate.related |= related;
      }
    }

    // Similar artists: from servers and services, from the knowledge base, and from what the listener plays together.
    final similar = <String, double>{};
    final names = <String, String>{};
    for (final entry in seedArtistNames.entries.take(3)) {
      final track = samples.firstWhere((t) => artistKeysOf(t).contains(entry.key), orElse: () => opener);
      if (knowledge.shouldAsk(entry.value)) {
        try {
          final found = await catalog.similarArtists(track, entry.value);
          if (found.isNotEmpty) knowledge.addSimilar(entry.value, found);
          knowledge.markAsked(entry.value);
        } catch (e) {
          _log.fine("No similar artists for ${entry.value}: $e");
        }
      }
      for (final link in [knowledge.similarTo(entry.value), taste.heardWith(entry.value)]) {
        for (final e in link.entries) {
          if (seedArtists.contains(e.key)) continue;
          similar.update(e.key, (v) => max(v, e.value), ifAbsent: () => e.value);
          names[e.key] = e.key;
        }
      }
    }
    final neighbours = (similar.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(18).toList()
      ..shuffle(_random);

    await Future.wait([
      for (final track in samples.take(3))
        _safe(() => catalog.serverSimilar(track, 40), "server").then((r) => add(r, (rank, _) => 1.0 - rank * 0.01)),
      for (final artist in seedArtistNames.values.take(3))
        _safe(() => catalog.artistTracks(artist, 40), "artist").then((r) => add(r, (_, _) => 0.55)),
      for (final entry in neighbours.take(8))
        _safe(
          () => catalog.artistTracks(names[entry.key]!, 15),
          "similar artist",
        ).then((r) => add(r, (_, _) => 0.4 + 0.5 * entry.value)),
      for (final genre in (seedGenreNames.isNotEmpty ? seedGenreNames.values : seedGenres).take(3))
        _safe(() => catalog.genreTracks(genre, 80), "genre").then((r) => add(r, (_, _) => 0.45)),
      for (final artist in seedArtistNames.values.take(2))
        _safe(() => catalog.playlistNeighbours(artist, 60), "playlists").then((r) => add(r, (_, _) => 0.5)),
    ]);
    final filler = await _safe(() => catalog.randomTracks(max(80, limit * 2)), "random");
    add(filler, (_, _) => 0.05, related: false);

    knowledge.observe(candidates.values.map((c) => c.item));

    final today = now ?? DateTime.now();
    for (final c in candidates.values) {
      final item = c.item;
      c.signals.sort((a, b) => b.compareTo(a));
      var score = c.signals.first + c.signals.skip(1).fold(0.0, (sum, s) => sum + s * 0.25);
      final artists = artistKeysOf(item);
      final genres = genreKeysOf(item).isNotEmpty
          ? genreKeysOf(item)
          : {for (final a in artists) ...knowledge.genresOf(a)};
      if (seedGenres.isNotEmpty && genres.isNotEmpty) {
        final shared = genres.intersection(seedGenres).length;
        if (shared > 0) {
          score += 0.25 + 0.35 * shared / genres.union(seedGenres).length;
          c.related = true;
        } else if (!artists.any((a) => seedArtists.contains(a) || similar.containsKey(a))) {
          score -= 0.45;
        }
      }
      if (year != null && item.productionYear != null) {
        score += 0.15 * max(0, 1 - (item.productionYear! - year).abs() / 20);
      }
      final affinity = taste.affinity(item);
      score += affinity * 0.45 * (1 - discovery * 0.6);
      if (taste.isUnheard(item)) score += discovery * 0.35;
      if (item.userData?.isFavorite ?? false) score += 0.2 * (1 - discovery);
      final last = taste.lastPlayed(item);
      if (last != null) {
        final since = today.difference(last);
        if (since < const Duration(hours: 12)) {
          score -= 0.8;
        } else if (since < const Duration(days: 3)) {
          score -= 0.35;
        }
      }
      score -= min(taste.skips(item), 3) * 0.3;
      c.score = score;
    }

    final picked = _draw(
      candidates.values.toList(),
      count: max(0, limit - 1),
      opener: opener,
      seedArtists: seed.type == "MusicArtist" || seed.type == "Audio" ? seedArtists : const {},
      unheardQuota: ((limit - 1) * discovery * 0.5).round(),
      taste: taste,
    );
    return [opener, ...picked];
  }

  /// Draws [count] candidates, better scores being likelier, then orders them so artists don't repeat back to back.
  List<BaseItemDto> _draw(
    List<_Candidate> pool, {
    required int count,
    required BaseItemDto opener,
    required Set<String> seedArtists,
    required int unheardQuota,
    required TasteProfile taste,
  }) {
    // Weighted sampling without replacement: sort by u^(1/weight).
    final keyed = [for (final c in pool) (c, pow(_random.nextDouble(), 1 / exp(c.score * 3.2)).toDouble())]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    final order = [
      for (final (c, _) in keyed)
        if (c.related) c,
      for (final (c, _) in keyed)
        if (!c.related) c,
    ];

    final chosen = <_Candidate>[];
    final perArtist = <String, int>{};
    final perAlbum = <String, int>{};
    final maxPerArtist = max(2, count ~/ 8);
    final maxSeedArtist = max(2, count ~/ 5);

    bool fits(_Candidate c) {
      final artist = artistKeysOf(c.item).firstOrNull ?? "";
      final album = c.item.albumId?.raw;
      final cap = seedArtists.contains(artist) ? maxSeedArtist : maxPerArtist;
      if (artist.isNotEmpty && (perArtist[artist] ?? 0) >= cap) return false;
      return album == null || (perAlbum[album] ?? 0) < 2;
    }

    void take(_Candidate c) {
      chosen.add(c);
      final artist = artistKeysOf(c.item).firstOrNull ?? "";
      perArtist.update(artist, (v) => v + 1, ifAbsent: () => 1);
      final album = c.item.albumId?.raw;
      if (album != null) perAlbum.update(album, (v) => v + 1, ifAbsent: () => 1);
    }

    // First reserve room for music the listener hasn't heard.
    for (final c in order) {
      if (chosen.length >= min(unheardQuota, count)) break;
      if (c.related && taste.isUnheard(c.item) && fits(c)) take(c);
    }
    for (final c in order) {
      if (chosen.length >= count) break;
      if (!chosen.contains(c) && fits(c)) take(c);
    }
    // A small or narrow library: better repeat artists than stop short.
    for (final c in order) {
      if (chosen.length >= count) break;
      if (!chosen.contains(c)) take(c);
    }

    final remaining = chosen.toList()..shuffle(_random);
    // The closest matches open the radio.
    remaining.sort((a, b) => (b.score + _random.nextDouble()).compareTo(a.score + _random.nextDouble()));
    final out = <BaseItemDto>[];
    var previous = artistKeysOf(opener);
    while (remaining.isNotEmpty) {
      var index = remaining.indexWhere((c) => artistKeysOf(c.item).intersection(previous).isEmpty);
      if (index < 0) index = 0;
      final next = remaining.removeAt(index).item;
      previous = artistKeysOf(next);
      out.add(next);
    }
    return out;
  }
}
