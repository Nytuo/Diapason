import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/lyrics/lrclib_client.dart';
import 'package:diapason/services/lyrics/lyrics_exporter.dart';
import 'package:diapason/services/lyrics/lyrics_sources.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

/// Lyrics the tag editor can write into a track.
class LyricsCandidate {
  const LyricsCandidate({required this.source, required this.lyrics, this.detail});

  final String source;
  final LyricDto lyrics;

  /// Which upload this is, for results of the free-text search.
  final String? detail;

  LyricsSync get sync => LyricsSync.of(lyrics);

  String get plainText => LyricsExporter.toTxt(lyrics.lyrics ?? const []).trim();

  /// "Enhanced" LRC, with a time before each word. Null when the lyrics have no word timings.
  String? get wordText =>
      sync == LyricsSync.word ? LyricsExporter.toLrc(lyrics.lyrics ?? const [], wordTimings: true).trim() : null;

  /// LRC, as tags hold it. Null when the lyrics have no timings.
  String? get syncedText => sync == LyricsSync.plain ? null : LyricsExporter.toLrc(lyrics.lyrics ?? const []).trim();
}

/// Asks the player's lyrics providers about a track as it is being edited: every enabled database's best answer,
/// then the other uploads LRCLIB has for that title and artist.
class TagLyricsSearch {
  TagLyricsSearch({LyricsSources? sources, LrclibClient? lrclib, List<LyricsOrigin>? databases})
    : _sources = sources,
      _lrclib = lrclib,
      _databases = databases;

  static final _log = Logger("TagLyricsSearch");

  final LyricsSources? _sources;
  final LrclibClient? _lrclib;
  final List<LyricsOrigin>? _databases;

  Future<List<LyricsCandidate>> search(
    BaseItemDto track, {
    required String title,
    required String artist,
    String? album,
  }) async {
    if (title.trim().isEmpty) return const [];
    final sources = _sources ?? GetIt.instance<LyricsSources>();
    final query = BaseItemDto(
      id: track.id,
      type: "Audio",
      name: title.trim(),
      artists: [if (artist.trim().isNotEmpty) artist.trim()],
      album: album,
      runTimeTicks: track.runTimeTicks,
    );

    Future<T?> guard<T>(String name, Future<T?> Function() ask) async {
      try {
        return await ask();
      } catch (e) {
        _log.fine("$name lyrics search failed: $e");
        return null;
      }
    }

    final best = [
      for (final origin in _databases ?? LyricsSources.enabledDatabases)
        guard(origin.databaseName, () => sources.fromOrigin(query, origin)),
    ];
    final uploads = guard(
      "LRCLIB",
      () => (_lrclib ?? GetIt.instance<LrclibClient>()).search("${artist.trim()} ${title.trim()}".trim()),
    );

    final seen = <String>{};
    return [
      for (final option in (await Future.wait(best)).nonNulls)
        LyricsCandidate(source: option.label, lyrics: option.lyrics),
      for (final match in await uploads ?? const <LrclibMatch>[])
        LyricsCandidate(source: "LRCLIB", lyrics: match.lyrics, detail: "${match.artist} – ${match.title}"),
    ].where((c) => c.plainText.isNotEmpty && seen.add(c.wordText ?? c.syncedText ?? c.plainText)).toList();
  }
}
