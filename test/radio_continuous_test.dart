import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/radio_service_helper.dart';
import 'package:flutter_test/flutter_test.dart';

BaseItemDto _track(String id) => BaseItemDto(id: BaseItemId(id), name: id);

void main() {
  test("continuous mode queues in small batches, one track when nothing is left", () {
    expect(radioBatchSize(RadioMode.continuous, needed: 10, upcoming: 0), 1);
    expect(radioBatchSize(RadioMode.continuous, needed: 9, upcoming: 1), 3);
    expect(radioBatchSize(RadioMode.continuous, needed: 1, upcoming: 9), 1);
    expect(radioBatchSize(RadioMode.similar, needed: 10, upcoming: 0), 10);
  });

  test("tracks found before a failure are kept", () async {
    final tracks = await chainSimilarTracks(
      seed: _track("seed"),
      fallbacks: const [],
      count: 5,
      similar: (reference, chain, relaxed) async {
        if (chain.length == 3) throw Exception("network");
        return [_track("t${chain.length}")];
      },
    );
    expect(tracks.map((t) => t.name), ["t1", "t2"]);
  });

  test("a dead-end seed falls back to an earlier track", () async {
    final tracks = await chainSimilarTracks(
      seed: _track("dead"),
      fallbacks: [_track("earlier")],
      count: 1,
      similar: (reference, chain, relaxed) async => reference.name == "dead" ? [] : [_track("next")],
    );
    expect(tracks.map((t) => t.name), ["next"]);
  });
}
