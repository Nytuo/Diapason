import 'dart:math';

/// A steady playback clock for lyric animations.
///
/// The player reports its position now and then, and those reports jitter: some are late, some repeat an old value
/// when only the playback state changed. Restarting from each of them makes a word sweep stutter or step back. This
/// clock runs on by itself and eases towards what is reported; only a real jump (a seek) is taken at once.
class LyricClock {
  LyricClock({Stopwatch? stopwatch}) : _since = stopwatch ?? Stopwatch();

  /// Differences larger than this are seeks, not jitter.
  static const seekMicros = 400000;

  /// How quickly a small difference is absorbed (time constant).
  static const _settleSeconds = 0.35;

  /// Never run further than this past the last report: a stall would otherwise race ahead.
  static const _maxAheadMicros = 1000000;

  final Stopwatch _since;
  int _base = 0;
  double _error = 0;
  double _speed = 1;
  bool _playing = false;
  bool _started = false;
  int _last = 0;

  bool get playing => _playing;

  void report(int positionMicros, {required bool playing, double speed = 1}) {
    final shown = now;
    final jumped = !_started || !playing || !_playing || (shown - positionMicros).abs() > seekMicros;
    _base = positionMicros;
    _error = jumped ? 0 : (shown - positionMicros).toDouble();
    _speed = speed <= 0 ? 1 : speed;
    _playing = playing;
    _started = true;
    if (jumped) _last = positionMicros;
    _since
      ..reset()
      ..start();
  }

  /// The position to draw. While playing it never goes backwards, except after a seek.
  int get now {
    if (!_playing) return _started ? _base : 0;
    final elapsed = _since.elapsedMicroseconds;
    final run = min(elapsed * _speed, _maxAheadMicros.toDouble());
    final position = (_base + run + _error * exp(-elapsed / 1e6 / _settleSeconds)).round();
    return _last = max(_last, position);
  }
}
