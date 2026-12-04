import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:diapason/services/automix/audio_analysis_decoder.dart';
import 'package:diapason/services/waveform_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

class _Decoder extends AudioAnalysisDecoder {
  final decoded = <String>[];

  @override
  Future<Float32List?> decode(
    AnalysisSource source, {
    required Duration start,
    required Duration length,
    int? sampleRate,
  }) async {
    decoded.add(source.uri);
    return Float32List.fromList(List.generate(sampleRate! * 4, (i) => (i % 100) / 100));
  }
}

MediaItem _item(String id, {Duration duration = const Duration(minutes: 3)}) =>
    MediaItem(id: id, title: id, duration: duration);

void main() {
  late TestEnv env;
  setUp(() async => env = await TestEnv.create());
  tearDown(() => env.dispose());

  test('a stream with no local file is fetched once, decoded and the copy removed', () async {
    final directory = Directory.systemTemp.createTempSync('waveform');
    addTearDown(() => directory.deleteSync(recursive: true));
    final decoder = _Decoder();
    var fetches = 0;
    final copy = File('${directory.path}/copy.mp3');
    final service = WaveformService(
      decoder: decoder,
      fetcher: (_) async {
        fetches++;
        return copy..writeAsBytesSync([1, 2, 3]);
      },
    );

    final both = await Future.wait([service.peaksFor(_item('a')), service.peaksFor(_item('a'))]);

    expect(both.first, hasLength(WaveformService.binCount));
    expect(fetches, 1);
    expect(decoder.decoded, [copy.path]);
    expect(copy.existsSync(), isFalse);
  });

  test('a failed fetch is not repeated by retries, and very long tracks are never fetched', () async {
    var fetches = 0;
    final service = WaveformService(
      decoder: _Decoder(),
      fetcher: (_) async {
        fetches++;
        return null;
      },
    );

    expect(await service.peaksFor(_item('b')), isNull);
    expect(await service.peaksFor(_item('b'), retry: true), isNull);
    expect(await service.peaksFor(_item('long', duration: const Duration(hours: 2))), isNull);
    expect(fetches, 1);
  });
}
