import 'dart:convert';
import 'dart:io';

import 'package:diapason/components/TagEditor/lyrics_search_dialog.dart';
import 'package:diapason/l10n/app_localizations.dart';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/lyrics/lrc_parser.dart';
import 'package:diapason/services/lyrics/lrclib_client.dart';
import 'package:diapason/services/lyrics/lyrics_sources.dart';
import 'package:diapason/services/lyrics/word_sync_parser.dart';
import 'package:diapason/services/tag_editor/audio_tags.dart';
import 'package:diapason/services/tag_editor/lyrics_search.dart';
import 'package:diapason/services/tag_editor/replaygain.dart';
import 'package:diapason/services/tag_editor/tag_edit_session.dart';
import 'package:diapason/services/tag_editor/tag_edit_target.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'audio_fixtures.dart';

void main() {
  final track = BaseItemDto(id: const BaseItemId("sub~1"), name: "Old title", type: "Audio");

  TagLyricsSearch search(List<Map<String, dynamic>> uploads) => TagLyricsSearch(
    sources: LyricsSources(),
    lrclib: LrclibClient(httpClient: MockClient((_) async => http.Response.bytes(utf8.encode(jsonEncode(uploads)), 200))),
    databases: const [],
  );

  test("found lyrics can be written synced or as plain text", () async {
    final found = await search([
      {"trackName": "Song", "artistName": "Band", "syncedLyrics": "[00:01.00]One\n[00:02.50]Two"},
      {"trackName": "Song", "artistName": "Band", "plainLyrics": "Just words"},
      {"trackName": "Song", "artistName": "Band", "plainLyrics": "Just words"},
    ]).search(track, title: "Song", artist: "Band");

    expect(found, hasLength(2), reason: "identical uploads are listed once");
    expect(found.first.syncedText, "[00:01.00]One\n[00:02.50]Two");
    expect(found.first.plainText, "One\nTwo");
    expect(found.last.syncedText, isNull);
    expect(found.last.plainText, "Just words");
  });

  test("nothing is searched without a title", () async {
    expect(await search(const []).search(track, title: " ", artist: "Band"), isEmpty);
  });

  testWidgets("picking a result hands its synced text back", (tester) async {
    final session = TagEditSession(item: track, tracks: [ReadOnlyTarget(track, TagReadOnlyReason.subsonic)]);
    await tester.runAsync(session.load);
    session.edited.first.set(TagField.artists, ["Band"]);
    String? picked;
    final provider = search([
      {"trackName": "Song", "artistName": "Band", "syncedLyrics": "[00:01.00]One"},
    ]);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showDialog<String>(
              context: context,
              builder: (_) => LyricsSearchDialog(session: session, search: provider),
            ),
            child: const Text("open"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining("Band – Song"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Use synced"));
    await tester.pumpAndSettle();

    expect(picked, "[00:01.00]One");
  });

  test("saving lyrics asks for a refresh after the rescan", () async {
    final dir = await Directory.systemTemp.createTemp("diapason_lyrics_");
    addTearDown(() => dir.delete(recursive: true));
    final file = File("${dir.path}/a.flac")..writeAsBytesSync(buildFlac());
    final calls = <String>[];
    final session = TagEditSession(
      item: track,
      tracks: [LocalFileTarget(track, file)],
      rescan: () async => calls.add("rescan"),
      onLyricsSaved: (t, {required removed}) async => calls.add("lyrics removed=$removed"),
    );
    await session.load();

    session.setTrack(0, TagField.title, ["Renamed"]);
    await session.save();
    expect(calls, ["rescan"]);

    session.setTrack(0, TagField.lyrics, ["[00:01.00]One"]);
    await session.save();
    expect(calls, ["rescan", "rescan", "lyrics removed=false"]);

    session.setTrack(0, TagField.lyrics, [""]);
    await session.save();
    expect(calls.last, "lyrics removed=true");
  });

  test("word timings are kept, written and read back from a local file", () async {
    const enhanced = "[00:01.00]<00:01.00>Hé <00:01.50>toi<00:02.00>";
    final found = await search([
      {"trackName": "Song", "artistName": "Band", "syncedLyrics": enhanced},
    ]).search(track, title: "Song", artist: "Band");
    expect(found.single.wordText, enhanced);
    expect(found.single.syncedText, "[00:01.00]Hé toi");
    expect(WordSyncParser.hasWordCues(LrcParser.parse(found.single.wordText!)), isTrue);
  });

  test("ReplayGain measured by ffmpeg fills track and album fields", () async {
    final ffmpeg = FfmpegReplayGain.find();
    if (ffmpeg == null) return markTestSkipped("no ffmpeg");
    final dir = await Directory.systemTemp.createTemp("diapason_rg_");
    addTearDown(() => dir.delete(recursive: true));
    Future<File> tone(String name, String volume) async {
      final path = "${dir.path}/$name.flac";
      final made = await Process.run(ffmpeg.ffmpeg, [
        "-v", "error", "-f", "lavfi", "-i", "sine=frequency=1000:duration=3,volume=$volume", path, //
      ]);
      expect(made.exitCode, 0, reason: "${made.stderr}");
      return File(path);
    }

    final album = BaseItemDto(id: const BaseItemId("loc~album"), type: "MusicAlbum");
    final session = TagEditSession(
      item: album,
      tracks: [LocalFileTarget(track, await tone("loud", "4")), LocalFileTarget(track, await tone("quiet", "1"))],
    );
    await session.load();
    expect(session.canCalculateReplayGain, isTrue);
    expect(await session.calculateReplayGain(), 2);

    double gain(int i) => double.parse(session.edited[i][TagField.replayGainTrackGain]!.split(" ").first);
    expect(gain(1) - gain(0), closeTo(12.04, 0.2));
    expect(session.shared(TagField.replayGainAlbumGain)!.single, endsWith(" dB"));
    expect(session.shared(TagField.replayGainAlbumPeak)!.single, session.edited[0][TagField.replayGainTrackPeak]);
    expect(await session.save(), isEmpty);
    expect(session.edited[0][TagField.replayGainTrackGain], isNotNull);
  });
}
