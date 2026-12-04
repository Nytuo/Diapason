import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/recommendation/taste_profile.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Diapason's own notes about the music it has come across: which genres an artist plays, and which artists go
/// together. Sources like Navidrome without a Last.fm key know nothing of the sort, so it is collected from every
/// track the app sees (and from servers and services that do answer) and kept on disk.
class MusicKnowledge {
  MusicKnowledge({this.file});

  static final _log = Logger("MusicKnowledge");
  static const _version = 1;
  static const _maxArtists = 8000;
  static const _maxLinks = 40;

  File? file;

  final _genres = <String, Map<String, int>>{};
  final _similar = <String, Map<String, double>>{};
  final _asked = <String, int>{};
  Timer? _saveTimer;

  static Future<MusicKnowledge> open() async {
    File? file;
    try {
      file = File(p.join((await getApplicationSupportDirectory()).path, "music_knowledge.json"));
    } catch (_) {}
    final knowledge = MusicKnowledge(file: file);
    await knowledge.load();
    return knowledge;
  }

  /// Learns the genres of the artists of [items].
  void observe(Iterable<BaseItemDto> items) {
    var changed = false;
    for (final item in items) {
      final genres = genreKeysOf(item);
      if (genres.isEmpty) continue;
      for (final artist in artistKeysOf(item)) {
        if (!_genres.containsKey(artist) && _genres.length >= _maxArtists) continue;
        final counts = _genres[artist] ??= {};
        for (final genre in genres) {
          if (counts.containsKey(genre)) continue;
          counts[genre] = 1;
          changed = true;
        }
      }
    }
    if (changed) _scheduleSave();
  }

  /// Records that [others] (best first) are similar to [artist]; [strength] says how much the source is trusted.
  void addSimilar(String artist, Iterable<String> others, {double strength = 1}) {
    final key = tasteKey(artist);
    if (key.isEmpty) return;
    final links = _similar[key] ??= {};
    for (final (rank, other) in others.indexed) {
      final otherKey = tasteKey(other);
      if (otherKey.isEmpty || otherKey == key) continue;
      final value = strength / (1 + rank * 0.08);
      links.update(otherKey, (v) => max(v, value), ifAbsent: () => value);
    }
    if (links.length > _maxLinks) {
      final keep = links.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      _similar[key] = Map.fromEntries(keep.take(_maxLinks));
    }
    _scheduleSave();
  }

  /// Whether outside sources should be asked about [artist] again (at most weekly).
  bool shouldAsk(String artist, {DateTime? now}) {
    final at = _asked[tasteKey(artist)];
    return at == null || (now ?? DateTime.now()).millisecondsSinceEpoch - at > const Duration(days: 7).inMilliseconds;
  }

  void markAsked(String artist, {DateTime? now}) {
    _asked[tasteKey(artist)] = (now ?? DateTime.now()).millisecondsSinceEpoch;
    _scheduleSave();
  }

  Set<String> genresOf(String artist) => _genres[tasteKey(artist)]?.keys.toSet() ?? const {};

  /// Artists similar to [artist] with a 0..1 strength: those a source named, then those sharing its genres.
  Map<String, double> similarTo(String artist, {int limit = 20}) {
    final key = tasteKey(artist);
    final out = <String, double>{...?_similar[key]};
    final mine = _genres[key]?.keys.toSet() ?? const <String>{};
    if (mine.isNotEmpty) {
      for (final entry in _genres.entries) {
        if (entry.key == key) continue;
        final shared = entry.value.keys.where(mine.contains).length;
        if (shared == 0) continue;
        final overlap = shared / (mine.length + entry.value.length - shared) * 0.6;
        out.update(entry.key, (v) => min(1, v + overlap * 0.3), ifAbsent: () => overlap);
      }
    }
    final ranked = out.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(ranked.take(limit));
  }

  Future<void> load() async {
    final source = file;
    if (source == null || !source.existsSync()) return;
    try {
      final json = jsonDecode(await source.readAsString()) as Map<String, dynamic>;
      if (json["version"] != _version) return;
      (json["genres"] as Map<String, dynamic>).forEach((artist, genres) {
        _genres[artist] = Map<String, int>.from(genres as Map);
      });
      (json["similar"] as Map<String, dynamic>).forEach((artist, links) {
        _similar[artist] = {for (final e in (links as Map).entries) e.key as String: (e.value as num).toDouble()};
      });
      _asked.addAll(Map<String, int>.from(json["asked"] as Map));
    } catch (e) {
      _log.warning("Could not read the music knowledge base, starting afresh: $e");
    }
  }

  void _scheduleSave() {
    if (file == null) return;
    _saveTimer ??= Timer(const Duration(seconds: 5), () => unawaited(save()));
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final target = file;
    if (target == null) return;
    try {
      final temp = File("${target.path}.tmp");
      await temp.writeAsString(
        jsonEncode({"version": _version, "genres": _genres, "similar": _similar, "asked": _asked}),
      );
      await temp.rename(target.path);
    } catch (e) {
      _log.fine("Could not save the music knowledge base: $e");
    }
  }
}
