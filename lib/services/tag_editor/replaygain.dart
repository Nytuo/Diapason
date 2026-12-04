import 'dart:io' hide Platform;
import 'dart:math';

import 'package:diapason/utils/platform.dart';
import 'package:path/path.dart' as p;

/// ReplayGain values as tags hold them.
class Loudness {
  const Loudness({required this.gain, required this.peak});

  factory Loudness.fromJson(Map<String, dynamic> json) =>
      Loudness(gain: json["gain"] as String, peak: json["peak"] as String);

  final String gain;
  final String peak;
}

/// What an analysis found: one entry per track (null for silence), and the album's when asked for.
class ReplayGainResult {
  const ReplayGainResult(this.tracks, [this.album]);

  final List<Loudness?> tracks;
  final Loudness? album;
}

class ReplayGainException implements Exception {
  const ReplayGainException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// ReplayGain 2.0 of local files, measured by the ffmpeg installed on a computer. The sidecar does the same for the
/// files of a server (internal/tagger/replaygain.go there).
class FfmpegReplayGain {
  const FfmpegReplayGain(this.ffmpeg);

  final String ffmpeg;

  static const _reference = -18.0;
  static const _silence = -69.9;
  static const _meter = "ebur128=peak=sample:framelog=verbose";

  /// Null on phones, or when no ffmpeg is found.
  static FfmpegReplayGain? find() {
    if (!(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) return null;
    final name = Platform.isWindows ? "ffmpeg.exe" : "ffmpeg";
    final folders = [
      ...?Platform.environment["PATH"]?.split(Platform.isWindows ? ";" : ":"),
      // Apps started from the desktop don't get the shell's PATH.
      if (!Platform.isWindows) ...["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"],
    ];
    for (final folder in folders.where((f) => f.isNotEmpty)) {
      final path = p.join(folder, name);
      if (File(path).existsSync()) return FfmpegReplayGain(path);
    }
    return null;
  }

  Future<ReplayGainResult> analyze(List<String> files, {required bool album}) async {
    final tracks = <Loudness?>[];
    var albumPeak = 0.0;
    for (final file in files) {
      final measured = await _measure([file]);
      tracks.add(measured == null ? null : _tags(measured.lufs, measured.peak));
      albumPeak = max(albumPeak, measured?.peak ?? 0);
    }
    if (!album) return ReplayGainResult(tracks);
    final whole = await _measure(files);
    // Resampling for the joined measure moves peaks; the tracks' own are exact.
    return ReplayGainResult(tracks, whole == null ? null : _tags(whole.lufs, albumPeak));
  }

  static Loudness _tags(double lufs, double peak) =>
      Loudness(gain: "${(_reference - lufs).toStringAsFixed(2)} dB", peak: peak.toStringAsFixed(6));

  Future<({double lufs, double peak})?> _measure(List<String> files) async {
    final graph = [
      for (var i = 0; i < files.length; i++) "[$i:a:0]aformat=sample_rates=48000:channel_layouts=stereo[a$i];",
      for (var i = 0; i < files.length; i++) "[a$i]",
      "concat=n=${files.length}:v=0:a=1,$_meter[out]",
    ].join();
    final result = await Process.run(ffmpeg, [
      "-nostdin", "-hide_banner", "-nostats",
      for (final file in files) ...["-protocol_whitelist", "file,pipe", "-i", "file:$file"],
      if (files.length == 1) ...["-map", "0:a:0", "-af", _meter] else ...["-filter_complex", graph, "-map", "[out]"],
      "-f", "null", "-", //
    ]);
    if (result.exitCode != 0) throw const ReplayGainException("ffmpeg couldn't decode the audio");
    return parseSummary(result.stderr as String);
  }

  /// Reads ebur128's summary; null for silence.
  static ({double lufs, double peak})? parseSummary(String log) {
    final at = log.lastIndexOf("Summary:");
    final summary = at < 0 ? "" : log.substring(at);
    final lufs = RegExp(r"I:\s+(-?[0-9.]+) LUFS").firstMatch(summary)?.group(1);
    final peak = RegExp(r"Peak:\s+(-?[0-9.]+|-inf) dBFS").firstMatch(summary)?.group(1);
    if (lufs == null || peak == null) throw const ReplayGainException("ffmpeg reported no loudness");
    final loudness = double.parse(lufs);
    if (loudness <= _silence || peak == "-inf") return null;
    return (lufs: loudness, peak: pow(10, double.parse(peak) / 20).toDouble());
  }
}
