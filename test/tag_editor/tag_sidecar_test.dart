import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/tag_editor/audio_tags.dart';
import 'package:diapason/services/tag_editor/sidecar/tag_sidecar_client.dart';
import 'package:diapason/services/tag_editor/tag_edit_target.dart';
import 'package:diapason/services/tag_editor/tag_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sidecar_process.dart';
import 'audio_fixtures.dart';

const _token = 'a-long-random-token-for-the-tagger';

/// The app against the tag writer of the real Diapason Sidecar. The files are read back with the app's own codecs.
void main() async {
  final unavailable = await SidecarProcess.unavailableReason();

  late Directory root, library, backups, outside;
  late String binary;
  late SidecarProcess server;
  late TaggerSettings settings;
  late File song;

  Map<String, String> environment({bool readOnly = false}) => {
    'DIAPASON_TAGGER_ENABLED': 'true',
    'DIAPASON_TAGGER_TOKEN': _token,
    'DIAPASON_TAGGER_BACKUP_DIR': backups.path,
    'DIAPASON_TAGGER_READ_ONLY': '$readOnly',
  };

  Future<void> boot({bool readOnly = false}) async {
    server = await SidecarProcess.start(binary, root, env: environment(readOnly: readOnly));
    settings = TaggerSettings(url: server.baseUrl.toString(), token: _token);
  }

  setUpAll(() async {
    if (unavailable != null) return;
    binary = await SidecarProcess.build(await Directory.systemTemp.createTemp('sidecar_build_'));
  });

  setUp(() async {
    if (unavailable != null) return;
    root = await Directory.systemTemp.createTemp('tagger');
    await Directory('${root.path}/music/Artist').create(recursive: true);
    library = Directory('${root.path}/music');
    backups = Directory('${root.path}/backups');
    outside = await Directory('${root.path}/outside').create();
    song = File('${library.path}/Artist/01.flac')..writeAsBytesSync(buildFlac());
    final tags = await TagFile.read(song);
    tags.setOne(TagField.title, 'Before');
    await TagFile.write(song, tags);
    await boot();
  });

  tearDown(() async {
    if (unavailable != null) return;
    await server.stop();
    await root.delete(recursive: true);
  });

  /// What Navidrome says: a path made up from the tags, and the real size.
  Map<String, dynamic> described({String title = 'Before'}) => {
    'id': 'song-1',
    'path': 'Made Up/Album/01 - $title.flac',
    'size': song.lengthSync(),
    'suffix': 'flac',
    'title': title,
  };

  group('tag writer', skip: unavailable, () {
    test('the app edits a song it can only describe, keeps a backup, and can restore it', () async {
      final original = song.readAsBytesSync();
      final target = SidecarTarget(
        BaseItemDto(id: BaseItemId.scoped('s', 'song-1'), name: 'Before', type: 'Audio'),
        TaggerClient(settings),
        (_) async => described(),
      );

      final tags = await target.load();
      expect(tags[TagField.title], 'Before');
      tags.setOne(TagField.title, 'After');
      tags.set(TagField.genres, ['Rock', 'Pop']);
      await target.save(tags, {TagField.title, TagField.genres}, const CoverUnchanged());

      final written = await TagFile.read(song);
      expect(written[TagField.title], 'After');
      expect(written.all(TagField.genres), ['Rock', 'Pop']);
      // The server still reports the old size and title until it rescans: the song is found all the same.
      expect((await target.load())[TagField.title], 'After');

      final audit = File('${backups.path}/audit.jsonl').readAsLinesSync();
      final backup = (jsonDecode(audit.single) as Map)['backup'] as String;
      await TaggerClient(settings).restore(backup);
      expect(song.readAsBytesSync(), original);
    });

    test('a file changed since it was read is not overwritten', () async {
      final client = TaggerClient(settings);
      final read = await client.read(described());
      final tags = await TagFile.read(song);
      tags.setOne(TagField.comment, 'edited elsewhere, so the file grows');
      await TagFile.write(song, tags);

      await expectLater(
        client.write(
          ref: read['ref'] as String,
          version: read['version'] as String,
          tags: {
            'title': ['x'],
          },
        ),
        throwsA(isA<TaggerException>()),
      );
      expect((await TagFile.read(song))[TagField.title], 'Before');
    });

    test('nothing outside the library can be reached, by path or by link', () async {
      final secret = File('${outside.path}/secret.flac')..writeAsBytesSync(buildFlac());
      await Link('${library.path}/escape.flac').create(secret.path);
      final client = TaggerClient(settings);
      for (final ref in ['0:../outside/secret.flac', '0:escape.flac', '7:Artist/01.flac']) {
        final response = await http.post(
          Uri.parse('${settings.url}/api/v1/tagger/read'),
          headers: {'Authorization': 'Bearer $_token'},
          body: jsonEncode({'ref': ref}),
        );
        expect(response.statusCode, isIn([400, 403]), reason: ref);
      }
      await expectLater(
        client.read({'path': secret.path, 'size': secret.lengthSync(), 'suffix': 'flac', 'title': 'nope'}),
        throwsA(isA<TaggerException>()),
      );
    });

    test('two identical candidates are refused rather than guessed', () async {
      await song.copy('${library.path}/Artist/copy.flac');
      await expectLater(TaggerClient(settings).read(described()), throwsA(isA<TaggerException>()));
    });

    test('the token is required, and the upload token does not do', () async {
      for (final token in ['wrong', SidecarProcess.defaultToken]) {
        await expectLater(
          TaggerClient(TaggerSettings(url: settings.url, token: token)).check(),
          throwsA(isA<TaggerException>()),
        );
      }
    });

    test('read-only means read-only', () async {
      await server.stop();
      await boot(readOnly: true);
      final client = TaggerClient(settings);
      expect(await client.check(), isTrue);
      final read = await client.read(described());
      await expectLater(
        client.write(
          ref: read['ref'] as String,
          version: read['version'] as String,
          tags: {
            'title': ['x'],
          },
        ),
        throwsA(isA<TaggerException>()),
      );
    });

    test('switched off unless asked for', () async {
      await server.stop();
      server = await SidecarProcess.start(binary, root);
      await expectLater(
        TaggerClient(TaggerSettings(url: server.baseUrl.toString(), token: _token)).check(),
        throwsA(isA<TaggerException>()),
      );
    });

    test('an unsafe configuration does not start', () async {
      for (final unsafe in [
        {'DIAPASON_TAGGER_TOKEN': 'short'},
        {'DIAPASON_TAGGER_TOKEN': SidecarProcess.defaultToken},
        {'DIAPASON_TAGGER_BACKUP_DIR': '${library.path}/backups'},
        {'DIAPASON_TAGGER_READ_ONLY': 'yes please'},
      ]) {
        await expectLater(
          SidecarProcess.start(binary, root, env: {...environment(), ...unsafe}),
          throwsStateError,
          reason: '$unsafe',
        );
      }
    });

    // The sidecar writes tags with TagLib, the app with its own codecs: both must understand each other's files.
    for (final (name, build) in <(String, Uint8List Function())>[
      ('mp3', () => buildMp3(id3: buildId3v23Tag())),
      ('flac', buildFlac),
      ('opus', buildOpus),
      ('m4a', buildMp4),
    ]) {
      test('every field and the cover survive the round trip in $name', () async {
        final file = File('${library.path}/Artist/all.$name')..writeAsBytesSync(build());
        Map<TagField, List<String>> sample(String suffix, int n) => {
          for (final field in TagField.values)
            field: field.isNumeric
                ? ['${n + field.index}']
                : field == TagField.date
                ? ['200$n-0$n-1$n']
                : field.isMultiValue
                ? ['${field.name} a $suffix', '${field.name} é $suffix']
                : ['${field.name} $suffix'],
        };

        final before = sample('app', 1);
        final tags = await TagFile.read(file);
        before.forEach(tags.set);
        await TagFile.write(file, tags);

        final client = TaggerClient(settings);
        final read = await client.read({'path': 'Artist/all.$name', 'size': file.lengthSync(), 'suffix': name});
        // Compared with what the app itself reads back: ID3v2.3 keeps only the year and joins several names.
        final own = await TagFile.read(file);
        expect(read['tags'], {
          for (final e in own.values.entries) e.key.name: e.value,
        }, reason: 'sidecar reads the app');

        final after = sample('sidecar', 2);
        final cover = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
        final written = await client.write(
          ref: read['ref'] as String,
          version: read['version'] as String,
          tags: {for (final e in after.entries) e.key.name: e.value},
          cover: {'action': 'replace', 'data': base64Encode(cover)},
        );
        final back = await TagFile.read(file);
        for (final field in TagField.values) {
          expect(back.all(field), after[field], reason: 'app reads the sidecar: ${field.name}');
        }
        expect(back.frontCover?.data, cover);

        await client.write(
          ref: written['ref'] as String,
          version: written['version'] as String,
          tags: {'title': [], 'trackTotal': []},
          cover: {'action': 'remove'},
        );
        final cleared = await TagFile.read(file);
        expect(cleared[TagField.title], isNull);
        expect(cleared[TagField.trackTotal], isNull);
        expect(cleared.number(TagField.trackNumber), isNotNull);
        expect(cleared[TagField.album], 'album sidecar');
        expect(cleared.pictures, isEmpty);
      });
    }
  });
}
