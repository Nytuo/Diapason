import 'dart:async';
import 'dart:math';

import 'package:diapason/components/PlayerScreen/spectrum_painter.dart';
import 'package:diapason/components/PlayerScreen/spectrum_visualizer.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';

/// The waveform and spectrum of the assistant's music, computed ahead by `tool/analyze_onboarding_music.py`.
class OnboardingTrackShape {
  OnboardingTrackShape._(this.fps, this.bands, this.peaks, this._levels);

  static const asset = "assets/audio/onboarding.viz";

  final int fps;
  final int bands;
  final Float32List peaks;
  final Uint8List _levels;

  int get frames => _levels.length ~/ bands;

  Duration get duration => Duration(microseconds: frames * 1000000 ~/ fps);

  factory OnboardingTrackShape.parse(ByteData data) {
    final frames = data.getUint32(0, Endian.little);
    final fps = data.getUint8(4);
    final bands = data.getUint8(5);
    final count = data.getUint16(6, Endian.little);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return OnboardingTrackShape._(
      fps,
      bands,
      Float32List.fromList([for (var i = 0; i < count; i++) bytes[8 + i] / 255]),
      Uint8List.sublistView(bytes, 8 + count, 8 + count + frames * bands),
    );
  }

  /// The level of band [band] (0..1) at [position].
  double level(Duration position, int band) {
    if (frames == 0) return 0;
    final frame = (position.inMicroseconds * fps ~/ 1000000) % frames;
    return _levels[frame * bands + band] / 255;
  }
}

/// The song playing through the setup assistant, in a player of its own: the app's queue is never touched.
class OnboardingMusic extends ChangeNotifier {
  OnboardingMusic();

  /// Swapped for [SilentOnboardingMusic] where there is no audio, as in tests.
  static OnboardingMusic Function() create = OnboardingMusic.new;

  static const asset = "assets/audio/onboarding.m4a";
  static const title = "Ready Or Not";
  static const artist = "Infraction";
  static const format = "M4A  ·  44.1kHz  ·  2ch  ·  130kbps";

  static final _log = Logger("OnboardingMusic");

  AudioPlayer? _player;
  OnboardingTrackShape? _shape;
  bool _playing = false;
  bool _muted = false;
  bool _disposed = false;
  double _volume = 0.5;

  OnboardingTrackShape? get shape => _shape;
  bool get playing => _playing;
  bool get muted => _muted;
  double get volume => _volume;
  Duration get duration => _shape?.duration ?? const Duration(seconds: 132);

  Duration get position {
    final position = _player?.position ?? Duration.zero;
    return position > duration ? duration : position;
  }

  /// Loads the song and, with [autoplay], starts it.
  Future<void> start({required bool autoplay}) async {
    try {
      _shape = OnboardingTrackShape.parse(await rootBundle.load(OnboardingTrackShape.asset));
      if (_disposed) return;
      notifyListeners();
      await open();
      if (autoplay && !_disposed) await togglePlay();
    } catch (e) {
      // The assistant is just as good without its song.
      _log.warning("Couldn't play the setup music: $e");
    }
  }

  @protected
  Future<void> open() async {
    final player = _player = AudioPlayer();
    await player.setAsset(asset);
    await player.setLoopMode(LoopMode.one);
    await player.setVolume(_muted ? 0 : _volume);
  }

  @protected
  Future<void> setPlaying(bool value) async {
    // play() completes only once playback ends.
    if (value) {
      unawaited(_player?.play().catchError((Object e) => _log.warning("Setup music stopped: $e")));
    } else {
      await _player?.pause();
    }
  }

  @protected
  Future<void> seekTo(Duration position) async => _player?.seek(position);

  @protected
  Future<void> applyVolume(double volume) async => _player?.setVolume(volume);

  Future<void> togglePlay() async {
    _playing = !_playing;
    notifyListeners();
    await setPlaying(_playing);
  }

  void toggleMute() {
    // A silent, paused song comes back audible.
    if (!_playing) {
      _muted = false;
      unawaited(applyVolume(_volume));
      unawaited(togglePlay());
      return;
    }
    _muted = !_muted;
    unawaited(applyVolume(_muted ? 0 : _volume));
    notifyListeners();
  }

  void setVolume(double value) {
    _volume = value;
    _muted = false;
    unawaited(applyVolume(value));
    notifyListeners();
  }

  void seek(double fraction) {
    unawaited(seekTo(duration * fraction.clamp(0.0, 1.0)));
    notifyListeners();
  }

  void restart() => seek(0);

  @override
  void dispose() {
    _disposed = true;
    final player = _player;
    _player = null;
    if (player != null) unawaited(_fadeOut(player));
    super.dispose();
  }

  static Future<void> _fadeOut(AudioPlayer player) async {
    try {
      final from = player.volume;
      for (var step = 7; step >= 0 && player.playing; step--) {
        await player.setVolume(from * step / 8);
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }
      await player.dispose();
    } catch (e) {
      _log.fine("Closing the setup music: $e");
    }
  }
}

/// The song without its sound.
class SilentOnboardingMusic extends OnboardingMusic {
  Duration _at = Duration.zero;

  @override
  Duration get position => _at;

  @override
  Future<void> open() async {}

  @override
  Future<void> setPlaying(bool value) async {}

  @override
  Future<void> seekTo(Duration position) async => _at = position;

  @override
  Future<void> applyVolume(double volume) async {}
}

/// Rebuilds [builder] with the song's position while it plays.
class OnboardingPosition extends StatefulWidget {
  const OnboardingPosition({super.key, required this.music, required this.builder});

  final OnboardingMusic music;
  final Widget Function(BuildContext context, Duration position) builder;

  @override
  State<OnboardingPosition> createState() => _OnboardingPositionState();
}

class _OnboardingPositionState extends State<OnboardingPosition> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.music.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (widget.music.playing) {
      _timer ??= Timer.periodic(const Duration(milliseconds: 200), (_) => setState(() {}));
    } else {
      _timer?.cancel();
      _timer = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.music.removeListener(_sync);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.music.position);
}

/// The app's spectrum visualizer, in [style], dancing to the assistant's song.
class OnboardingSpectrum extends StatefulWidget {
  const OnboardingSpectrum({
    super.key,
    required this.music,
    required this.style,
    this.placement = SpectrumPlacement.strip,
    this.heightFactor = DefaultSettings.visualizerHeightFactor,
    this.radialInner = 0.45,
  });

  final OnboardingMusic music;
  final VisualizerStyle style;
  final SpectrumPlacement placement;
  final double heightFactor;
  final double radialInner;

  @override
  State<OnboardingSpectrum> createState() => _OnboardingSpectrumState();
}

class _OnboardingSpectrumState extends State<OnboardingSpectrum> with SingleTickerProviderStateMixin {
  final _bars = SpectrumBars();
  final _repaint = ValueNotifier<int>(0);
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _still = false;

  static const _frame = Duration(microseconds: 1000000 ~/ DefaultSettings.visualizerFps);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.music.addListener(_wake);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _wake();
  }

  void _wake() {
    if (_still) {
      _ticker.stop();
    } else if (widget.music.playing && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    if (elapsed - _last < _frame && _last != Duration.zero) return;
    final dt = _last == Duration.zero ? _frame : elapsed - _last;
    _last = elapsed;
    final shape = widget.music.shape;
    if (shape == null) return;
    if (_bars.values.length != shape.bands) _bars.values = Float32List(shape.bands);
    _bars.advance(min(0.2, dt.inMicroseconds / 1e6));
    final playing = widget.music.playing;
    final position = widget.music.position;
    const smoothing = DefaultSettings.visualizerSmoothing;
    var peak = 0.0;
    for (var i = 0; i < shape.bands; i++) {
      final target = playing ? shape.level(position, i) : 0.0;
      final alpha = target > _bars.values[i] ? 1 - smoothing : smoothing * 0.25;
      _bars.values[i] = _bars.values[i] * (1 - alpha) + target * alpha;
      peak = max(peak, _bars.values[i]);
    }
    _repaint.value++;
    if (!playing && peak < 0.002) _ticker.stop();
  }

  @override
  void dispose() {
    widget.music.removeListener(_wake);
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = SpectrumVisualizer.effectiveStyle(widget.style, widget.placement);
    if (style == null) return const SizedBox.shrink();
    final paint = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: SpectrumPainter(
          bars: _bars,
          repaint: _repaint,
          style: style,
          accent: Theme.of(context).colorScheme.primary,
          scale: DefaultSettings.visualizerScale,
          bottomOpacity: DefaultSettings.visualizerBottomOpacity,
          topOpacity: DefaultSettings.visualizerTopOpacity,
          useSplines: DefaultSettings.visualizerUseSplines,
          strokeWidth: DefaultSettings.visualizerStrokeWidth,
          fillEnabled: DefaultSettings.visualizerFillEnabled,
          radialInner: widget.radialInner,
        ),
      ),
    );
    return IgnorePointer(
      child: style == VisualizerStyle.radial
          ? paint
          : FractionallySizedBox(alignment: Alignment.bottomCenter, heightFactor: widget.heightFactor, child: paint),
    );
  }
}
