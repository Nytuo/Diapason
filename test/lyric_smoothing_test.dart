import 'package:diapason/components/lyrics/lyric_text.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/lyrics/lyric_clock.dart';
import 'package:flutter_test/flutter_test.dart';

int _t(int ms) => ms * 10000;

/// A stopwatch the test turns by hand.
class _Watch extends Fake implements Stopwatch {
  @override
  int elapsedMicroseconds = 0;

  @override
  void reset() => elapsedMicroseconds = 0;

  @override
  void start() {}

  void elapse(int milliseconds) => elapsedMicroseconds += milliseconds * 1000;
}

void main() {
  // A phrase of four words of uneven pace, a pause, then a last word.
  final line = LyricLine(
    text: "one slooow quick end last",
    start: 0,
    cues: [
      LyricLineCue(position: 0, start: _t(0), end: _t(500)),
      LyricLineCue(position: 4, start: _t(500), end: _t(2500)),
      LyricLineCue(position: 11, start: _t(2500), end: _t(3000)),
      LyricLineCue(position: 17, start: _t(3000), end: _t(3500)),
      LyricLineCue(position: 21, start: _t(4500), end: _t(5000)),
    ],
  );

  /// Characters lit at [ms].
  double lit(int ms) {
    final f = LyricFill.at(line, ms * 1000);
    if (f.wordEnd <= f.wordStart) return f.litEnd.toDouble();
    return f.wordStart + (f.wordEnd - f.wordStart) * f.progress;
  }

  test('the sweep only moves forward', () {
    var previous = 0.0;
    for (var ms = 0; ms <= 5200; ms += 5) {
      final now = lit(ms);
      expect(now, greaterThanOrEqualTo(previous - 1e-6), reason: '$ms ms');
      previous = now;
    }
  });

  test('the words opening and closing a phrase run straight, with clean edges', () {
    for (final (from, to, word) in [(0, 500, 0), (3000, 3500, 17), (4500, 5000, 21)]) {
      for (final part in [0.1, 0.25, 0.5, 0.75, 0.9]) {
        final fill = LyricFill.at(line, (from + (to - from) * part).round() * 1000);
        expect(fill.wordStart, word);
        expect(fill.progress, closeTo(part, 0.001), reason: 'word at $word, $part');
      }
    }
    expect(LyricFill.at(line, 100000).opensPhrase, isTrue);
    expect(LyricFill.at(line, 3200000).closesPhrase, isTrue);
    expect(LyricFill.at(line, 4600000).opensPhrase, isTrue);
  });

  test('words inside a phrase still pass their speed on smoothly', () {
    // From the quick first word into the slow second one.
    final before = lit(500) - lit(480);
    final after = lit(520) - lit(500);
    expect(after / before, greaterThan(0.6));
  });

  test('a pause rests exactly at the end of the phrase, and the line ends fully lit', () {
    expect(LyricFill.at(line, 4000000), const LyricFill(litEnd: 21));
    expect(LyricFill.at(line, 6000000), const LyricFill(litEnd: 25));
  });

  test('the clock absorbs late reports without stepping back, and takes seeks at once', () {
    final watch = _Watch();
    final clock = LyricClock(stopwatch: watch)..report(1000000, playing: true);
    watch.elapse(200);
    expect(clock.now, 1200000);
    // A stale report (150 ms behind).
    clock.report(1050000, playing: true);
    var previous = clock.now;
    expect(previous, 1200000);
    for (var i = 0; i < 40; i++) {
      watch.elapse(16);
      if (i % 10 == 9) clock.report(1200000 + (i + 1) * 16000, playing: true);
      expect(clock.now, greaterThanOrEqualTo(previous));
      previous = clock.now;
    }
    expect((clock.now - (1200000 + 40 * 16000)).abs(), lessThan(60000));
    clock.report(60000000, playing: true);
    expect(clock.now, 60000000);
    clock.report(5000000, playing: false);
    expect(clock.now, 5000000);
  });
}
