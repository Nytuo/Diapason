// ignore_for_file: experimental_member_use (audio_session's AudioDeviceType, see _bluetoothOutputTypes)
import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Platform;
import 'package:diapason/utils/platform.dart';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/equalizer_presets.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/services/automix_planner.dart';
import 'package:diapason/services/automix/beat_analyzer.dart';
import 'package:diapason/services/automix/track_analysis_service.dart';
import 'package:diapason/services/connect/remote_playback.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/stream_cache_service.dart';
import 'package:diapason/services/youtube_service.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/models/jellyfin_models.dart' as jellyfin_models;
import 'package:diapason/services/current_track_metadata_provider.dart';
import 'package:diapason/services/favorite_provider.dart';
import 'package:diapason/services/tvos/appletv_audio_channel.dart';
import 'package:diapason/services/playback_history_service.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/services/radio_service_helper.dart' as RadioServiceHelper;
import 'package:diapason/models/radio_station.dart';
import 'package:diapason/services/backends/radio_backend.dart';
import 'package:diapason/services/radio/icy_metadata.dart';
import 'package:diapason/services/radio/radio_now_playing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:logging/logging.dart';
import 'package:rxdart/rxdart.dart';

import 'package:diapason/services/friendly_error.dart';
import 'package:path/path.dart' as p;

import 'android_auto_helper.dart';
import 'hifi/dsd_audio_source.dart';
import 'hifi/hifi_service.dart';
import 'finamp_settings_helper.dart';
import 'ios_helpers.dart';
import 'metadata_provider.dart';

enum FadeDirection { fadeIn, fadeOut, none }

class FadeState {
  // current fade volume
  late final double fadeVolume;

  // volume step sizes for fade-in and fade-out
  final double volumeFadeOutStepSize;
  final double volumeFadeInStepSize;

  // current fade direction
  final FadeDirection fadeDirection;

  FadeState({
    required this.fadeVolume,
    this.volumeFadeInStepSize = 0.0,
    this.volumeFadeOutStepSize = 0.0,
    this.fadeDirection = FadeDirection.none,
  });

  FadeState copyWith({
    double? recoverVolume,
    double? fadeVolume,
    double? volumeFadeInStepSize,
    double? volumeFadeOutStepSize,
    FadeDirection? fadeDirection,
  }) {
    return FadeState(
      fadeVolume: fadeVolume ?? this.fadeVolume,
      volumeFadeInStepSize: volumeFadeInStepSize ?? this.volumeFadeInStepSize,
      volumeFadeOutStepSize: volumeFadeOutStepSize ?? this.volumeFadeOutStepSize,
      fadeDirection: fadeDirection ?? this.fadeDirection,
    );
  }
}

class PlayerVolumeController {
  static final _volumeLogger = Logger("Volume");

  PlayerVolumeController(this._player) {
    _updateVolume();
  }

  final AudioPlayer _player;

  double _internalVolume = FinampSettingsHelper.finampSettings.currentVolume;
  double _replayGainVolume = 1.0;
  double _fadeVolume = 1.0;
  bool isDucked = false;

  Future<void> setInternalVolume(double volume) {
    if (volume == _internalVolume) return Future.value();
    _internalVolume = volume;
    FinampSetters.setCurrentVolume(volume);
    return _updateVolume();
  }

  Future<void> setReplayGainVolume(double volume) {
    if (volume == _replayGainVolume) return Future.value();
    _replayGainVolume = volume;
    return _updateVolume();
  }

  Future<void> setFadeVolume(double volume) {
    if (volume == _fadeVolume) return Future.value();
    _fadeVolume = volume;
    return _updateVolume();
  }

  void duck() {
    if (isDucked) return;
    isDucked = true;
    _updateVolume();
  }

  void unduck() {
    if (!isDucked) return;
    isDucked = false;
    _updateVolume();
  }

  /// Re-applies the volume (bit-perfect mode was switched).
  Future<void> refresh() => _updateVolume();

  Future<void> _updateVolume() {
    if (HifiService.instance.bitPerfectActive) {
      // Bit-perfect: unity gain, so no sample is scaled. User volume, ReplayGain, fades and ducking are bypassed.
      _volumeLogger.info("Bit-perfect output: volume held at 100%");
      return _player.setVolume(1.0);
    }
    var vol1 = _internalVolume.clamp(0.0, 1.0);
    var vol2 = _replayGainVolume.clamp(0.0, 1.0);
    var vol3 = _fadeVolume.clamp(0.0, 1.0);
    var duckingFactor = isDucked ? 0.3 : 1.0;
    var totalVol = vol1 * vol2 * vol3 * duckingFactor;
    _volumeLogger.info(
      "Setting volume to $totalVol - user: $_internalVolume gain: $_replayGainVolume fade: $_fadeVolume, ducking: $isDucked",
    );
    return _player.setVolume(totalVol.clamp(0.0, 1.0));
  }
}

// AudioDeviceType is marked experimental in audio_session; it is the only way to tell Bluetooth outputs apart.
const _bluetoothOutputTypes = {
  AudioDeviceType.bluetoothA2dp,
  AudioDeviceType.bluetoothSco,
  AudioDeviceType.bluetoothLe,
};

/// This provider handles the currently playing music so that multiple widgets
/// can control music.
class MusicPlayerBackgroundTask extends BaseAudioHandler with SeekHandler, QueueHandler {
  final _androidAutoHelper = GetIt.instance<AndroidAutoHelper>();

  AppLocalizations? _appLocalizations;

  late final AudioPlayer _playerA;
  late final AudioPlayer _playerB;
  final _activePlayerIndexSubject = BehaviorSubject<int>.seeded(0);
  int get _activePlayerIndex => _activePlayerIndexSubject.value;
  AudioPlayer get _player => _activePlayerIndex == 0 ? _playerA : _playerB;
  AudioPlayer get _standbyPlayer => _activePlayerIndex == 0 ? _playerB : _playerA;

  Stream<PlaybackEvent> get _activePlaybackEventStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).playbackEventStream);
  Stream<PlayerException> get _activeErrorStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).errorStream);
  Stream<Duration> get _activePositionStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).positionStream);
  Stream<ProcessingState> get _activeProcessingStateStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).processingStateStream);
  Stream<int?> get _activeCurrentIndexStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).currentIndexStream);
  Stream<Duration?> get _activeDurationStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).durationStream);

  Stream<int?> get androidAudioSessionIdStream =>
      _activePlayerIndexSubject.switchMap((i) => (i == 0 ? _playerA : _playerB).androidAudioSessionIdStream);

  // AudioPipeline/AudioEffect instances bind to a single AudioPlayer at
  // construction and cannot be reattached, so every effect needs one
  // instance per physical player (A and B), each in its own pipeline, or it
  // silently drops out on every other track once crossfade swaps the active
  // player.
  late final AudioPipeline _audioPipelineA;
  late final AudioPipeline _audioPipelineB;
  late final List<AndroidAudioEffect> _androidAudioEffectsA;
  late final List<AndroidAudioEffect> _androidAudioEffectsB;
  late final List<DarwinAudioEffect> _iosAudioEffectsA;
  late final List<DarwinAudioEffect> _iosAudioEffectsB;

  AndroidLoudnessEnhancer? _loudnessEnhancerEffectA;
  AndroidLoudnessEnhancer? _loudnessEnhancerEffectB;

  AndroidEqualizer? _androidEqualizerA;
  AndroidEqualizer? _androidEqualizerB;
  DarwinEqualizer? _darwinEqualizerA;
  DarwinEqualizer? _darwinEqualizerB;

  /// Whether a real platform equalizer effect is available on this platform.
  bool get equalizerAvailable => _androidEqualizerA != null || _darwinEqualizerA != null;

  final _audioServiceBackgroundTaskLogger = Logger("MusicPlayerBackgroundTask");
  final _volumeNormalizationLogger = Logger("VolumeNormalization");
  final _outputLogger = Logger("Output");

  static const Duration _skipPlayPauseGuardWindow = Duration(milliseconds: 50);

  /// Timestamp of the most recent explicit skip command (next/previous).
  DateTime? _lastSkipCommandAt;

  DateTime? _lastManualSeekAt;
  static const Duration _crossfadeSeekGuardWindow = Duration(seconds: 1);

  void _markManualSeek() => _lastManualSeekAt = DateTime.now();

  // Init the new sleep timer with a length of 0
  // SleepTimer sleepTimer = SleepTimer(SleepTimerType.duration, 0);

  /// Holds the current sleep timer, if any. This is a ValueNotifier so that
  /// widgets like SleepTimerButton can update when the sleep timer is/isn't
  /// null.
  final ValueNotifier<SleepTimer?> _timer = ValueNotifier<SleepTimer?>(null);
  ValueListenable<SleepTimer?> get timer => _timer;

  Future<bool> Function()? _queueCallbackPreviousTrack;

  List<int> get shuffleIndices => _player.shuffleIndices;
  List<AudioSource> get audioSources => _player.audioSources;

  double iosBaseVolumeGainFactor = 1.0;
  late final PlayerVolumeController _volumeA;
  late final PlayerVolumeController _volumeB;
  PlayerVolumeController get _volume => _activePlayerIndex == 0 ? _volumeA : _volumeB;
  PlayerVolumeController get _standbyVolume => _activePlayerIndex == 0 ? _volumeB : _volumeA;
  Duration minBufferDuration = Duration(seconds: 90);

  final _audioFadeStepDuration = Duration(milliseconds: 50);
  late final BehaviorSubject<FadeState> fadeState;

  // ---------------------------------------------------------------------
  // tvOS playback (see AppleTvAudioChannel)
  //
  // just_audio/audio_service have no tvOS implementation, so on tvOS _player
  // is kept permanently idle (never played/activated - see just_audio's
  // AudioPlayer.seek(), which only engages the real native platform when
  // `playing` is true) and used purely as the existing Dart-side queue data
  // structure QueueService already reads via [sequenceState]. Actual audio
  // decode/output is driven separately through [AppleTvAudioChannel], with
  // these fields tracking the state that would normally come from _player.
  // ---------------------------------------------------------------------
  bool _tvPlaying = false;
  Duration _tvPosition = Duration.zero;
  DateTime _tvPositionAt = DateTime.now();
  Duration? _tvDuration;
  bool _tvBuffering = false;
  String? _tvLoadedItemId;
  int _tvLoadGeneration = 0;

  /// The tvOS position between the native player's updates (it reports twice a second): the last reported position
  /// plus the time since, while playing. Lets progress bars move smoothly instead of in half-second steps.
  Duration get tvLivePosition {
    if (!_tvPlaying || _tvBuffering) return _tvPosition;
    final live = _tvPosition + DateTime.now().difference(_tvPositionAt);
    final total = _tvDuration;
    return total != null && live > total ? total : live;
  }

  bool get _effectivePlaying => AppleTvAudioChannel.isSupported
      ? _tvPlaying
      : (_player.playing && fadeState.value.fadeDirection != FadeDirection.fadeOut);

  FinampQueueItem? get _tvCurrentQueueItem => _player.sequenceState.currentSource?.tag as FinampQueueItem?;

  final outputSwitcherChannel = MethodChannel('fr.nytuo.diapason/output_switcher');

  bool get _shouldIgnorePlayPauseAfterRecentSkip {
    final lastSkipCommandAt = _lastSkipCommandAt;
    if (lastSkipCommandAt == null) return false;

    final elapsed = DateTime.now().difference(lastSkipCommandAt);
    if (elapsed <= _skipPlayPauseGuardWindow) {
      _audioServiceBackgroundTaskLogger.fine(
        "Ignoring play/pause because skip was ${elapsed.inMilliseconds}ms ago (threshold ${_skipPlayPauseGuardWindow.inMilliseconds}ms)",
      );
      return true;
    }
    return false;
  }

  Future<void> showOutputSwitcherDialog() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      _outputLogger.fine("Showing output switcher dialog");
      await outputSwitcherChannel.invokeMethod('showOutputSwitcherDialog');
      _outputLogger.finer("Output switcher dialog shown");
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to show output switcher dialog: ${e.message}");
    } catch (e) {
      _outputLogger.severe("Failed to show output switcher dialog: $e");
    }
  }

  Future<void> openBluetoothSettings() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      _outputLogger.fine("Opening Bluetooth settings");
      await outputSwitcherChannel.invokeMethod('openBluetoothSettings');
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to open Bluetooth settings: ${e.message}");
    } catch (e) {
      _outputLogger.severe("Failed to open Bluetooth settings: $e");
    }
  }

  Future<List<FinampOutputRoute>> getRoutes() async {
    if (!Platform.isAndroid) {
      return [];
    }
    try {
      final List<Object?>? rawObjects = await outputSwitcherChannel.invokeMethod<List<Object?>>('getRoutes');

      final routes =
          rawObjects
              ?.map((obj) => Map<String, dynamic>.from(obj as Map))
              .map((route) => FinampOutputRoute.fromJson(route))
              .toList() ??
          [];
      return routes;
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to get routes: ${e.message}");
      return [];
    } catch (e) {
      _outputLogger.severe("Failed to get routes: $e");
      return [];
    }
  }

  Future<void> setOutputToDeviceSpeaker() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await outputSwitcherChannel.invokeMethod('setOutputToDeviceSpeaker');
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to switch output: ${e.message}");
    } catch (e) {
      _outputLogger.severe("Failed to switch output: $e");
    }
  }

  Future<void> setOutputToBluetoothDevice() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await outputSwitcherChannel.invokeMethod('setOutputToBluetoothDevice');
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to switch output: ${e.message}");
    } catch (e) {
      _outputLogger.severe("Failed to switch output: $e");
    }
  }

  Future<void> setOutputToRoute(FinampOutputRoute route) async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await outputSwitcherChannel.invokeMethod('setOutputToRouteByName', {'name': route.name});
    } on PlatformException catch (e) {
      _outputLogger.severe("Failed to switch output: ${e.message}");
    } catch (e) {
      _outputLogger.severe("Failed to switch output: $e");
    }
  }

  static Future<void> configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(
      FinampSettingsHelper.finampSettings.duckOnAudioInterruption
          ? const AudioSessionConfiguration.music()
          : const AudioSessionConfiguration.music().copyWith(
              // disable Android automatic ducking (https://developer.android.com/media/optimize/audio-focus#automatic_ducking)
              // so that we can handle it manually, by setting the content type to "speech"
              // if we instead set `willPauseOnDucked` to `true`, Android will send us pause events instead of duck events
              // and then we don't know how to properly handle them (is this just a notification or a phone call?)
              androidAudioAttributes: const AndroidAudioAttributes(
                contentType: AndroidAudioContentType.speech,
                usage: AndroidAudioUsage.media,
              ),
            ),
    );
  }

  MusicPlayerBackgroundTask() {
    _audioServiceBackgroundTaskLogger.info("Starting audio service");
    HifiService.instance.init();

    if (Platform.isWindows || Platform.isLinux) {
      _audioServiceBackgroundTaskLogger.info("Initializing media-kit for Windows/Linux");
      JustAudioMediaKit.title = "Diapason";
      JustAudioMediaKit.prefetchPlaylist = true; // cache upcoming tracks, enable gapless playback
      JustAudioMediaKit.bufferSize = FinampSettingsHelper.finampSettings.bufferSizeMegabytes * 1024 * 1024;
      JustAudioMediaKit.ensureInitialized(linux: true, windows: true, macOS: false, iOS: false, android: false);
    }

    _androidAudioEffectsA = [];
    _androidAudioEffectsB = [];
    _iosAudioEffectsA = [];
    _iosAudioEffectsB = [];

    if (Platform.isAndroid && FinampSettingsHelper.finampSettings.useAndroidGainEffect) {
      _loudnessEnhancerEffectA = AndroidLoudnessEnhancer();
      _loudnessEnhancerEffectB = AndroidLoudnessEnhancer();
      _androidAudioEffectsA.add(_loudnessEnhancerEffectA!);
      _androidAudioEffectsB.add(_loudnessEnhancerEffectB!);
    } else {
      _loudnessEnhancerEffectA = null;
      _loudnessEnhancerEffectB = null;
    }

    if (Platform.isAndroid) {
      _androidEqualizerA = AndroidEqualizer();
      _androidEqualizerB = AndroidEqualizer();
      _androidAudioEffectsA.add(_androidEqualizerA!);
      _androidAudioEffectsB.add(_androidEqualizerB!);
    } else if (!AppleTvAudioChannel.isSupported && (Platform.isIOS || Platform.isMacOS)) {
      // just_audio has no tvOS platform implementation (Platform.isIOS is
      // also true on tvOS), so DarwinEqualizer would have nothing to attach
      // to there.
      _darwinEqualizerA = DarwinEqualizer();
      _darwinEqualizerB = DarwinEqualizer();
      _iosAudioEffectsA.add(_darwinEqualizerA!);
      _iosAudioEffectsB.add(_darwinEqualizerB!);
    }

    _audioPipelineA = AudioPipeline(androidAudioEffects: _androidAudioEffectsA, darwinAudioEffects: _iosAudioEffectsA);
    _audioPipelineB = AudioPipeline(androidAudioEffects: _androidAudioEffectsB, darwinAudioEffects: _iosAudioEffectsB);

    Duration maxBufferDuration = Duration(
      seconds: max(minBufferDuration.inSeconds, FinampSettingsHelper.finampSettings.bufferDuration.inSeconds),
    );

    AudioSession.instance.then((session) {
      bool wasPlayingBeforeInterruption = false;
      session.interruptionEventStream.listen((event) {
        // Interruptions of this device's audio say nothing about a device we control.
        if (RemotePlayback.isForwarding) return;
        bool customInterruptionHandlingNeeded = !FinampSettingsHelper.finampSettings.duckOnAudioInterruption;
        if (!customInterruptionHandlingNeeded) {
          return;
        }
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              // if we are in here, then ducking should be disabled anyway, so this is a no-op
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              // Another app started playing audio and we should pause.
              wasPlayingBeforeInterruption = _player.playing;
              pause();
              break;
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              // The interruption ended and we should unduck.
              // keeping this in here won't hurt, and ensures we never become stuck in a ducked state
              _volume.unduck();
              break;
            case AudioInterruptionType.pause:
              // The interruption ended and we should resume.
              if (wasPlayingBeforeInterruption) {
                play();
              }
              break;
            case AudioInterruptionType.unknown:
              // The interruption ended but we should not resume.
              break;
          }
        }
      });
      session.becomingNoisyEventStream.listen((_) {
        if (RemotePlayback.isForwarding) return;
        // The user unplugged/disconnected the headphones/speaker/car, so we should pause ~~or lower~~ the volume.
        if (FinampSettingsHelper.finampSettings.duckOnAudioInterruption) {
          // if this is enabled, we let the [AudioPlayer] handle this automatically, via [handleInterruptions]
        } else {
          // if ducking is disabled, the audio player doesn't handle interruptions on its own, so we need to make sure to pause
          pause();
        }
      });
      session.devicesChangedEventStream.listen((event) {
        if (RemotePlayback.isForwarding) return;
        _outputLogger.info('Devices added:   ${event.devicesAdded}');
        _outputLogger.info('Devices removed: ${event.devicesRemoved}');

        final addedBluetoothOutputDevices = event.devicesAdded.where(
          (device) => device.isOutput && _bluetoothOutputTypes.contains(device.type),
        );
        if (addedBluetoothOutputDevices.isNotEmpty && FinampSettingsHelper.finampSettings.resumeOnBluetoothConnect) {
          _audioServiceBackgroundTaskLogger.info(
            "Resuming playback due to added bluetooth device(s): $addedBluetoothOutputDevices",
          );
          play();
        }
      });
    });

    _playerA = _buildPlayer(audioPipeline: _audioPipelineA, maxBufferDuration: maxBufferDuration);
    _playerB = _buildPlayer(audioPipeline: _audioPipelineB, maxBufferDuration: maxBufferDuration);
    _volumeA = PlayerVolumeController(_playerA);
    _volumeB = PlayerVolumeController(_playerB);

    try {
      _loudnessEnhancerEffectA?.setEnabled(
        FinampSettingsHelper.finampSettings.volumeNormalizationActive && !HifiService.instance.bitPerfectActive,
      );
      _loudnessEnhancerEffectA?.setTargetGain(0.0);
      _loudnessEnhancerEffectB?.setEnabled(
        FinampSettingsHelper.finampSettings.volumeNormalizationActive && !HifiService.instance.bitPerfectActive,
      );
      _loudnessEnhancerEffectB?.setTargetGain(0.0);
    } catch (_) {
      // Assume we've hit https://github.com/UnicornsOnLSD/finamp/issues/1343 and disable loudness enhancer effect permanently
      FinampSetters.setUseAndroidGainEffect(false);
      _loudnessEnhancerEffectA = null;
      _loudnessEnhancerEffectB = null;
      GlobalSnackbar.message((context) => AppLocalizations.of(context)!.androidGainDisabled);
    }

    // calculate base volume gain for iOS as a linear factor, because just_audio doesn't yet support AudioEffect on iOS
    iosBaseVolumeGainFactor =
        pow(10.0, FinampSettingsHelper.finampSettings.volumeNormalizationIOSBaseGain / 20.0)
            as double; // https://sound.stackexchange.com/questions/38722/convert-db-value-to-linear-scale
    if (_loudnessEnhancerEffectA == null) {
      _volumeNormalizationLogger.info("non-Android base volume gain factor: $iosBaseVolumeGainFactor");
    }

    _restoreEqualizerState();

    // Propagate all events from the audio player to AudioService clients.
    int? replayQueueIndex;
    _activePlaybackEventStream.listen((event) async {
      final playerSequence = _player.sequenceState.sequence;
      if (playerSequence.isNotEmpty) {
        if (event.currentIndex != replayQueueIndex) {
          replayQueueIndex = event.currentIndex;
          if (replayQueueIndex != null && playerSequence.elementAtOrNull(replayQueueIndex!) != null) {
            var queueItem =
                // event.currentIndex is based on the original sequence, not the effectiveSequence
                playerSequence[replayQueueIndex!].tag as FinampQueueItem?;
            if (queueItem != null) {
              _applyVolumeNormalization(queueItem.item);
            }
          }
        }
      }
      playbackState.add(_transformEvent(event));
    });

    double prevIosGain = FinampSettingsHelper.finampSettings.volumeNormalizationIOSBaseGain;
    bool? prevNormActive = FinampSettingsHelper.finampSettings.volumeNormalizationActive;
    VolumeNormalizationMode prevNormMode = FinampSettingsHelper.finampSettings.volumeNormalizationMode;
    FinampSettingsHelper.finampSettingsListener.addListener(() {
      var iosGain = FinampSettingsHelper.finampSettings.volumeNormalizationIOSBaseGain;
      var normalizationActive = FinampSettingsHelper.finampSettings.volumeNormalizationActive;
      var normalizationMode = FinampSettingsHelper.finampSettings.volumeNormalizationMode;
      if (iosGain == prevIosGain && normalizationActive == prevNormActive && normalizationMode == prevNormMode) {
        return;
      }
      prevIosGain = iosGain;
      prevNormActive = normalizationActive;
      prevNormMode = normalizationMode;
      // update replay gain settings every time settings are changed
      iosBaseVolumeGainFactor =
          pow(10.0, iosGain / 20.0)
              as double; // https://sound.stackexchange.com/questions/38722/convert-db-value-to-linear-scale
      if (normalizationActive) {
        _loudnessEnhancerEffectA?.setEnabled(!HifiService.instance.bitPerfectActive);
        _loudnessEnhancerEffectB?.setEnabled(!HifiService.instance.bitPerfectActive);
        _applyVolumeNormalization(mediaItem.valueOrNull);
      } else {
        _loudnessEnhancerEffectA?.setEnabled(false);
        _loudnessEnhancerEffectB?.setEnabled(false);
        _volume.setReplayGainVolume(1.0); // disable replay gain on iOS
        _volumeNormalizationLogger.info("Replay gain disabled");
      }
    });

    // This is called each time queue (or at least previous and next items in it) changes
    // This unintended behavior is actually used to recalculate the `Dynamic`
    // normalization gain mode.
    // if user adds a track from the same album next to queue or makes previous
    // and next track in the queue not from the same album anymore (e.g. by
    // removing them from queue), volume gain is recalculated instantly so that
    // it is not changed on track change (where gapless playback will regress to
    // audible volume change).
    // This is possible because this callback is called on each queue change
    mediaItem.listen((currentTrack) {
      _applyVolumeNormalization(currentTrack);
    });

    // But sleepTimer doesn't want to listen on queue changes
    mediaItem.distinct().listen((currentTrack) {
      sleepTimer?.onTrackCompleted();
    });

    _setupBitPerfect();

    _activeErrorStream.listen((error) {
      _audioServiceBackgroundTaskLogger.severe("Player error: $error", error);
    });

    // trigger sleep timer early if we're almost at the end of the final track
    _activePositionStream.listen((position) {
      if (sleepTimer?.remainingTracks == 1 &&
          ((mediaItem.value?.duration ?? Duration.zero) - position).inMilliseconds / _player.speed <=
              // even if fade out is disabled, we stop a bit early to avoid advancing to the next track
              max(
                Duration(milliseconds: 500).inMilliseconds,
                FinampSettingsHelper.finampSettings.audioFadeOutDuration.inMilliseconds,
              )) {
        sleepTimer?.onTrackCompleted();
      }
    });

    // Special processing for state transitions.
    _activeProcessingStateStream.listen((event) async {
      if (event == ProcessingState.completed && _currentIsLive && !AppleTvAudioChannel.isSupported) {
        // A live stream only "completes" when the connection dropped.
        unawaited(_reconnectLive("stream ended"));
        return;
      }
      if (event == ProcessingState.completed) {
        await handleEndOfQueue();
      }
    });

    fadeState = BehaviorSubject.seeded(FadeState(fadeVolume: 1.0));

    _setupCrossfade();
    _setupStreamCacheProgressTracking();
    _setupDurationReconciliation();
    _setupStuckAtEndWatchdog();
    _setupLiveRadio();

    if (AppleTvAudioChannel.isSupported) {
      _setupTvOSPlayback();
    }
  }

  // ---------------------------------------------------------------------
  // tvOS playback wiring
  // ---------------------------------------------------------------------

  void _setupTvOSPlayback() {
    final channel = AppleTvAudioChannel.instance;

    // _player's currentIndex changes on every skip/skipToIndex/initial queue
    // population (all safe, idle-only operations - see the field doc above),
    // so this is the single place that needs to react to "the track that
    // should be playing changed" and load it into the real native player.
    _player.currentIndexStream.distinct().listen((index) {
      if (index == null) return;
      unawaited(_tvLoadCurrentTrack(autoplay: _tvPlaying));
    });

    channel.onReady.listen((duration) {
      _tvDuration = duration;
      _tvBuffering = false;
      _pushTvPlaybackState();
      final current = mediaItem.valueOrNull;
      if (current != null) mediaItem.add(current.copyWith(duration: duration));
      _tvPushNowPlayingInfo();
    });

    channel.onPositionChanged.listen((position) {
      _tvPosition = position;
      _tvPositionAt = DateTime.now();
      _pushTvPlaybackState();
    });

    channel.onComplete.listen((_) async {
      final hasNext = _player.loopMode != LoopMode.off || _player.hasNext;
      if (hasNext) {
        await skipToNext();
      } else {
        await handleEndOfQueue();
      }
    });

    channel.onError.listen((message) {
      _audioServiceBackgroundTaskLogger.warning("tvOS native playback error: $message");
      GlobalSnackbar.message((scaffold) => message);
    });

    channel.onRemoteCommand.listen((event) {
      switch (event.command) {
        case AppleTvRemoteCommand.play:
          unawaited(play());
        case AppleTvRemoteCommand.pause:
          unawaited(pause());
        case AppleTvRemoteCommand.next:
          unawaited(skipToNext());
        case AppleTvRemoteCommand.previous:
          unawaited(skipToPrevious());
        case AppleTvRemoteCommand.seek:
          if (event.position != null) unawaited(seek(event.position!));
      }
    });
  }

  void _pushTvPlaybackState() {
    playbackState.add(_transformEvent(_player.playbackEvent));
  }

  void _tvPushNowPlayingInfo() {
    final current = mediaItem.valueOrNull;
    if (current == null) return;
    unawaited(
      AppleTvAudioChannel.instance.setNowPlayingInfo(
        title: current.title,
        artist: current.artist,
        album: current.album,
        artworkUrl: current.artUri?.toString(),
        duration: _tvDuration,
        position: _tvPosition,
      ),
    );
  }

  /// Loads the current queue item's stream URL into the native tvOS player.
  /// Safe to call repeatedly - a stale in-flight load is dropped if a newer
  /// one (another skip) supersedes it before it finishes.
  Future<void> _tvLoadCurrentTrack({required bool autoplay}) async {
    final queueItem = _tvCurrentQueueItem;
    if (queueItem == null) return;
    final myGeneration = ++_tvLoadGeneration;
    final channel = AppleTvAudioChannel.instance;

    _tvDuration = null;
    _tvPosition = Duration.zero;
    _tvPositionAt = DateTime.now();
    _tvBuffering = true;
    _tvLoadedItemId = null;
    _pushTvPlaybackState();

    try {
      final source = await _resolveStream(queueItem.item);
      if (myGeneration != _tvLoadGeneration) return;
      await channel.load(source.uri.toString(), headers: source.headers.isEmpty ? null : source.headers);
      if (myGeneration != _tvLoadGeneration) return;
      await channel.setVolume(volume);
      _tvLoadedItemId = queueItem.id;
      if (autoplay) {
        _tvPlaying = true;
        await channel.play();
      }
      _tvBuffering = false;
      _pushTvPlaybackState();
      _tvPushNowPlayingInfo();
    } catch (e, st) {
      if (myGeneration != _tvLoadGeneration) return;
      _audioServiceBackgroundTaskLogger.severe("tvOS: failed to load '${queueItem.item.title}'", e, st);
      _tvBuffering = false;
      _pushTvPlaybackState();
      GlobalSnackbar.error(e);
    }
  }

  Future<void> _tvPlay() async {
    if (_shouldIgnorePlayPauseAfterRecentSkip) return;
    final queueItem = _tvCurrentQueueItem;
    if (queueItem == null) {
      _tvPlaying = false;
      _pushTvPlaybackState();
      return;
    }
    if (_tvLoadedItemId != queueItem.id) {
      await _tvLoadCurrentTrack(autoplay: true);
    } else {
      _tvPlaying = true;
      await AppleTvAudioChannel.instance.play();
      _pushTvPlaybackState();
    }
  }

  Future<void> _tvPause() async {
    if (_shouldIgnorePlayPauseAfterRecentSkip) return;
    _tvPlaying = false;
    await AppleTvAudioChannel.instance.pause();
    _pushTvPlaybackState();
  }

  AudioPlayer _buildPlayer({required AudioPipeline audioPipeline, required Duration maxBufferDuration}) {
    final player = _newPlayer(audioPipeline: audioPipeline, maxBufferDuration: maxBufferDuration);
    if (kIsWeb) {
      // Fetch audio in CORS mode, like the API calls. Without it the browser loads the cross-origin stream "opaque",
      // and Chrome's Opaque Response Blocking intermittently rejects one of the range requests ("Failed to load URL").
      unawaited(player.setWebCrossOrigin(WebCrossOrigin.anonymous));
    }
    return player;
  }

  AudioPlayer _newPlayer({required AudioPipeline audioPipeline, required Duration maxBufferDuration}) {
    return AudioPlayer(
      maxSkipsOnError: 0,
      handleInterruptions: FinampSettingsHelper.finampSettings.duckOnAudioInterruption,
      androidAudioOffloadPreferences: AndroidAudioOffloadPreferences(
        audioOffloadMode: FinampSettingsHelper.finampSettings.forceAudioOffloadingOnAndroid
            ? AndroidAudioOffloadMode.enabled
            : AndroidAudioOffloadMode.disabled,
        isGaplessSupportRequired: true,
        isSpeedChangeSupportRequired: true,
      ),
      audioLoadConfiguration: AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          targetBufferBytes: FinampSettingsHelper.finampSettings.bufferDisableSizeConstraints
              ? null
              : 1024 * 1024 * FinampSettingsHelper.finampSettings.bufferSizeMegabytes,
          minBufferDuration: FinampSettingsHelper.finampSettings.bufferDisableSizeConstraints
              ? maxBufferDuration
              : minBufferDuration,
          maxBufferDuration: FinampSettingsHelper.finampSettings.bufferDisableSizeConstraints
              ? (maxBufferDuration + Duration(seconds: 90))
              : maxBufferDuration,
          prioritizeTimeOverSizeThresholds: FinampSettingsHelper
              .finampSettings
              .bufferDisableSizeConstraints, // targetBufferBytes sets the absolute maximum, but if this false and maxBufferDuration is reached, buffering will end
          bufferForPlaybackDuration: Duration(seconds: 5),
          bufferForPlaybackAfterRebufferDuration: Duration(seconds: 10),
        ),
        darwinLoadControl: DarwinLoadControl(
          preferredForwardBufferDuration: FinampSettingsHelper.finampSettings.bufferDisableSizeConstraints
              ? FinampSettingsHelper.finampSettings.bufferDuration
              : null, // let system decide
        ),
      ),
      audioPipeline: audioPipeline,
    );
  }

  /// How long playback may sit at the end of a track without the player saying it finished.
  static const _stuckAtEndGrace = Duration(milliseconds: 2500);

  /// When only the metadata knows the length (the player doesn't), it may be off by a second or two.
  static const _stuckAtEndGraceMetadataOnly = Duration(seconds: 4);

  /// Moves on when a track has played to its end but the player never reported it finished.
  ///
  /// Streams that go through just_audio's caching proxy (YouTube in particular) can stall right at the end on Apple
  /// platforms: the audio stops, the player stays "playing", "completed" never comes, and the queue never advances
  /// while the clock keeps running.
  // ---------------------------------------------------------------------
  // Live radio
  //
  // Station items have no duration and cannot be seeked. Their ICY
  // StreamTitle (from just_audio on Android/iOS/macOS, from a Dart poller on
  // the media_kit platforms and tvOS) replaces the title and artist of the
  // media item, so the notification, lock screen and player show the song on
  // air; the station stays the album. A dropped stream is reconnected a few
  // times with a growing delay.
  // ---------------------------------------------------------------------

  static const _maxLiveReconnects = 5;
  int _liveReconnects = 0;
  bool _liveReconnecting = false;
  IcyPoller? _icyPoller;
  String? _liveMediaItemId;
  Timer? _liveStableTimer;

  bool _isLiveQueueItem(FinampQueueItem? queueItem) => queueItem != null && RadioStation.isLiveItem(queueItem.baseItem);

  jellyfin_models.BaseItemDto? _baseItemOf(MediaItem? item) {
    final json = item?.extras?["itemJson"];
    return json is Map<String, dynamic> ? jellyfin_models.BaseItemDto.fromJson(json) : null;
  }

  bool get _currentIsLive {
    final tag = _player.sequenceState.currentSource?.tag;
    if (tag is FinampQueueItem) return _isLiveQueueItem(tag);
    return RadioStation.isLiveItem(_baseItemOf(mediaItem.valueOrNull));
  }

  void _setupLiveRadio() {
    for (final player in [_playerA, _playerB]) {
      player.icyMetadataStream.listen((icy) {
        if (player != _player || !_currentIsLive) return;
        final title = icy?.info?.title;
        if (title == null) return;
        _applyNowPlaying(IcyNowPlaying.parse(title));
      });
    }

    mediaItem.listen((item) {
      final baseItem = _baseItemOf(item);
      final live = RadioStation.isLiveItem(baseItem);
      if (item?.id != _liveMediaItemId) {
        _liveMediaItemId = item?.id;
        _liveReconnects = 0;
        RadioNowPlaying.set(null);
        unawaited(_icyPoller?.close());
        _icyPoller = null;
        if (live && baseItem != null && (Platform.isWindows || Platform.isLinux || AppleTvAudioChannel.isSupported)) {
          unawaited(_startIcyPoller(baseItem));
        }
        // The notification's seek controls depend on whether this is live.
        playbackState.add(_transformEvent(_player.playbackEvent));
        return;
      }
      // Something re-published the plain station item: put the song on air back.
      final nowPlaying = RadioNowPlaying.current;
      if (live && item != null && nowPlaying != null && item.title != nowPlaying.title) {
        _applyNowPlaying(nowPlaying);
      }
    });

    _activeErrorStream.listen((error) {
      if (_currentIsLive && !AppleTvAudioChannel.isSupported) unawaited(_reconnectLive("player error: $error"));
    });

    // Once a station has played fine for a while, a later drop gets a fresh set of retries.
    _activeProcessingStateStream.listen((state) {
      _liveStableTimer?.cancel();
      if (state == ProcessingState.ready && _currentIsLive) {
        _liveStableTimer = Timer(const Duration(seconds: 30), () {
          if (_player.playing) _liveReconnects = 0;
        });
      }
    });
  }

  Future<void> _startIcyPoller(jellyfin_models.BaseItemDto item) async {
    Uri? url;
    try {
      final station = RadioStation.fromBaseItem(item);
      url = station != null ? (await RadioBackend.resolveStationUrl(station)).uri : Uri.tryParse(item.path ?? "");
    } catch (e) {
      _audioServiceBackgroundTaskLogger.fine("No ICY polling for '${item.name}': $e");
    }
    if (url == null || url.path.toLowerCase().endsWith(".m3u8")) return;
    final myId = _liveMediaItemId;
    if (myId != mediaItem.valueOrNull?.id) return;
    final poller = _icyPoller = IcyPoller(url);
    poller.stream.listen((nowPlaying) {
      if (_liveMediaItemId == myId && nowPlaying != null) _applyNowPlaying(nowPlaying);
    });
    poller.start();
  }

  void _applyNowPlaying(IcyNowPlaying? nowPlaying) {
    if (nowPlaying == null) return;
    RadioNowPlaying.set(nowPlaying);
    final current = mediaItem.valueOrNull;
    final station = _baseItemOf(current);
    if (current == null || station == null) return;
    final stationName = station.album ?? station.name ?? current.album;
    if (current.title == nowPlaying.title && current.artist == (nowPlaying.artist ?? stationName)) return;
    mediaItem.add(
      current.copyWith(title: nowPlaying.title, artist: nowPlaying.artist ?? stationName, album: stationName),
    );
    if (AppleTvAudioChannel.isSupported) _tvPushNowPlayingInfo();
  }

  Future<void> _reconnectLive(String why) async {
    if (_liveReconnecting || RemotePlayback.isForwarding) return;
    final index = _player.currentIndex;
    if (index == null) return;
    if (_liveReconnects >= _maxLiveReconnects) {
      _audioServiceBackgroundTaskLogger.warning("Live stream lost ($why); giving up after $_liveReconnects attempts");
      return;
    }
    _liveReconnecting = true;
    _liveReconnects++;
    final itemId = mediaItem.valueOrNull?.id;
    var failed = false;
    try {
      _audioServiceBackgroundTaskLogger.info("Live stream lost ($why); reconnecting (attempt $_liveReconnects)");
      await Future<void>.delayed(Duration(seconds: 2 * _liveReconnects));
      if (mediaItem.valueOrNull?.id != itemId || _player.currentIndex != index) return;
      await _player.seek(Duration.zero, index: index);
      await _player.load();
      await _player.play();
    } catch (e) {
      _audioServiceBackgroundTaskLogger.warning("Reconnecting the live stream failed: $e");
      failed = true;
    } finally {
      _liveReconnecting = false;
    }
    if (failed) unawaited(_reconnectLive(why));
  }

  void _setupStuckAtEndWatchdog() {
    if (AppleTvAudioChannel.isSupported) return;
    DateTime? atEndSince;
    int? atEndIndex;
    Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (!_player.playing || (_transition?.running ?? false) || RemotePlayback.isForwarding) {
        atEndSince = null;
        return;
      }
      if (_player.processingState == ProcessingState.completed || _player.processingState == ProcessingState.idle) {
        atEndSince = null;
        return;
      }
      final playerDuration = _player.duration;
      final duration = playerDuration ?? mediaItem.valueOrNull?.duration;
      if (duration == null || duration <= Duration.zero) return;

      final index = _player.currentIndex;
      final atEnd = _player.position >= duration - const Duration(milliseconds: 300);
      if (!atEnd || index != atEndIndex) {
        atEndIndex = index;
        atEndSince = atEnd ? DateTime.now() : null;
        return;
      }
      atEndSince ??= DateTime.now();
      final grace = playerDuration == null ? _stuckAtEndGraceMetadataOnly : _stuckAtEndGrace;
      if (DateTime.now().difference(atEndSince!) < grace) return;

      atEndSince = null;
      _audioServiceBackgroundTaskLogger.warning(
        "Track ${_player.currentIndex} reached its end (${_player.position} of $duration) but the player never "
        "finished it; moving on",
      );
      try {
        if (_player.loopMode == LoopMode.one) {
          await _player.seek(Duration.zero);
        } else if (_player.hasNext) {
          await _player.seekToNext();
        } else {
          await handleEndOfQueue();
        }
      } catch (e) {
        _audioServiceBackgroundTaskLogger.warning("Could not move past a stuck track: $e");
      }
    });
  }

  void _setupStreamCacheProgressTracking() {
    final cache = GetIt.instance<StreamCacheService>();
    _activeCurrentIndexStream.listen((index) {
      final currentSource = _player.sequenceState.currentSource;
      if (currentSource is LockCachingAudioSource) {
        final title = (currentSource.tag as FinampQueueItem?)?.item.title;
        cache.trackProgressOf(currentSource, title: title);
        unawaited(currentSource.cacheFile.then((file) => cache.prune(keep: file)).catchError((_) {}));
      } else {
        cache.stopTracking();
      }
    });
  }

  void _setupDurationReconciliation() {
    _activeDurationStream.listen((duration) {
      if (duration == null || duration == Duration.zero) return;
      final current = mediaItem.valueOrNull;
      if (current == null || current.duration == duration) return;
      if (current.extras?["downloadedTrackPath"] == null) return;

      final currentSourceTag = _player.sequenceState.currentSource?.tag as FinampQueueItem?;
      final currentTrackJson = current.extras?["itemJson"] as Map<String, dynamic>?;
      if (currentSourceTag == null || currentTrackJson == null) return;
      final displayedTrackId = jellyfin_models.BaseItemDto.fromJson(currentTrackJson).id;
      if (currentSourceTag.baseItem.id != displayedTrackId) return;

      mediaItem.add(current.copyWith(duration: duration));
    });
  }

  // ---------------------------------------------------------------------
  // Crossfade / Automix
  //
  // _player always owns the queue: it is the only player QueueService,
  // shuffle, repeat and playback history ever see. For a transition, the
  // standby player is loaded with just the outgoing track, a few seconds
  // early, positioned where the transition starts. When the time comes it
  // takes over the tail of that track while _player moves on to the next
  // one and fades it in; it is stopped once the fade is done. The queue is
  // never mirrored to the standby player, so shuffle orders, queue edits and
  // the active player can no longer drift apart.
  // ---------------------------------------------------------------------

  /// How long before its start a transition is planned: enough to decode and analyse both tracks' ends.
  static const _planHorizon = Duration(seconds: 75);

  /// How long before a transition the tail is loaded, so it is buffered by then.
  static const _tailPrepareLead = Duration(seconds: 8);

  /// How early the handover starts: the tail has to be audibly playing before the incoming track is moved in.
  static const _handoverLead = Duration(milliseconds: 150);

  /// How long the incoming track takes to glide from its matched tempo back to normal after a beat-matched mix.
  static const _tempoGlide = Duration(seconds: 4);

  _Transition? _transition;

  /// Normalization gain of the current track on Android, so the tail can keep the outgoing track's gain while
  /// _player has already moved on.
  double _enhancerGain = 0.0;

  TrackAnalysisService? get _analysis =>
      GetIt.instance.isRegistered<TrackAnalysisService>() ? GetIt.instance<TrackAnalysisService>() : null;

  /// Bit-perfect mode (see `HifiService`): bypasses the stages that change samples, and matches the output to each
  /// track's format.
  void _setupBitPerfect() {
    var active = HifiService.instance.bitPerfectActive;
    FinampSettingsHelper.finampSettingsListener.addListener(() {
      final now = HifiService.instance.bitPerfectActive;
      if (now == active) return;
      active = now;
      final settings = FinampSettingsHelper.finampSettings;
      for (final effect in [_loudnessEnhancerEffectA, _loudnessEnhancerEffectB]) {
        unawaited(effect?.setEnabled(settings.volumeNormalizationActive && !now));
      }
      unawaited(_applyEqualizerEnabled(settings.equalizerEnabled));
      unawaited(_volumeA.refresh());
      unawaited(_volumeB.refresh());
      if (now) {
        unawaited(_abortCrossfadeIfInProgress());
        if (_player.speed != 1.0) unawaited(_player.setSpeed(1.0));
      }
    });

    String? lastId;
    mediaItem.listen((_) {
      final queueItem = _player.sequenceState.currentSource?.tag;
      if (queueItem is! FinampQueueItem || queueItem.id == lastId) return;
      lastId = queueItem.id;
      final dsd = dsdTrackInfo[queueItem.id];
      final format = dsd != null
          ? SourceFormat(
              container: dsd.container,
              sampleRate: dsd.outputRate,
              bitDepth: dsd.outputRate == null ? null : 24,
            )
          : SourceFormat.of(queueItem.baseItem);
      unawaited(HifiService.instance.onTrackChanged(format));
    });
  }

  void _setupCrossfade() {
    if (AppleTvAudioChannel.isSupported) return;

    _activePositionStream.listen((position) {
      final pending = _transition;
      if (pending != null && pending.running) return;

      final settings = FinampSettingsHelper.finampSettings;
      // Bit-perfect: no crossfade (it mixes two tracks); tracks change gaplessly.
      if ((settings.crossfadeSeconds <= 0 && !settings.automixEnabled) || HifiService.instance.bitPerfectActive) {
        if (pending != null) unawaited(_abortCrossfadeIfInProgress());
        return;
      }
      if (!_player.playing || fadeState.value.fadeDirection != FadeDirection.none) return;

      final lastManualSeekAt = _lastManualSeekAt;
      if (lastManualSeekAt != null && DateTime.now().difference(lastManualSeekAt) < _crossfadeSeekGuardWindow) {
        return;
      }

      final duration = _player.duration;
      final index = _player.currentIndex;
      if (duration == null || duration == Duration.zero || index == null) return;
      final remaining = duration - position;

      if (pending != null && (pending.fromIndex != index || remaining > _planHorizon + _tailPrepareLead)) {
        // The track changed or the user went back: whatever was planned no longer applies.
        unawaited(_abortCrossfadeIfInProgress());
        return;
      }

      if (pending == null) {
        if (remaining > _planHorizon) return;
        final plan = _planTransition(duration);
        final analysis = _analysis;
        final transition = _Transition(
          fromIndex: index,
          plan: plan,
          userSpeed: _player.speed,
          planning: plan != null && plan.isAutomix && analysis != null && analysis.supported,
        );
        _transition = transition;
        _audioServiceBackgroundTaskLogger.fine("Planned transition out of index $index: $plan");
        if (transition.planning) unawaited(_refinePlan(transition, duration));
        return;
      }

      final plan = pending.plan;
      if (plan == null) return;
      if (pending.planning) {
        // Analysis is taking too long: go with the plan we have.
        if (position >= plan.outStart - _tailPrepareLead) pending.planning = false;
        return;
      }

      if (!pending.preparing && position >= plan.outStart - _tailPrepareLead) {
        pending.preparing = true;
        unawaited(_prepareTail(pending, position));
        return;
      }
      if (position < plan.outStart - _handoverLead) return;
      if (pending.ready) {
        unawaited(_runCrossfade(pending));
      } else if (position > plan.outStart + plan.duration * 0.3) {
        // The tail never finished loading; let the tracks follow each other normally.
        _audioServiceBackgroundTaskLogger.info("Crossfade tail was not ready in time; playing gaplessly instead");
        pending.plan = null;
      }
    });
  }

  TransitionPlan? _planTransition(Duration currentDuration) {
    if (_player.loopMode == LoopMode.one || !_player.hasNext) return null;
    final nextIndex = _player.nextIndex;
    if (nextIndex == null || nextIndex == _player.currentIndex) return null;

    final sources = _player.audioSources;
    if (nextIndex >= sources.length) return null;
    final settings = FinampSettingsHelper.finampSettings;
    return AutomixPlanner.plan(
      current: _player.sequenceState.currentSource?.tag as FinampQueueItem?,
      next: (sources[nextIndex] as IndexedAudioSource).tag as FinampQueueItem?,
      currentDuration: currentDuration,
      crossfadeSeconds: settings.crossfadeSeconds,
      automix: settings.automixEnabled,
    );
  }

  /// Listens to the end of this track and the start of the next one, and plans the mix from what is heard there.
  Future<void> _refinePlan(_Transition transition, Duration duration) async {
    final analysis = _analysis!;
    try {
      final nextIndex = _player.nextIndex;
      final current = _player.sequenceState.currentSource;
      final sources = _player.audioSources;
      if (nextIndex == null || nextIndex >= sources.length || current is! IndexedAudioSource) return;
      final next = sources[nextIndex] as IndexedAudioSource;
      final currentItem = current.tag as FinampQueueItem?;
      final nextItem = next.tag as FinampQueueItem?;
      final outSource = await TrackAnalysisService.sourceFor(current);
      final inSource = await TrackAnalysisService.sourceFor(next);
      if (currentItem == null || nextItem == null || outSource == null || inSource == null) return;

      final nextDuration = nextItem.item.duration ?? nextItem.baseItem.runTimeTicksDuration() ?? Duration.zero;
      final results = await Future.wait([
        analysis.analyze(
          id: currentItem.baseItemId.raw,
          source: outSource,
          duration: duration,
          window: AnalysisWindow.tail,
        ),
        analysis.analyze(
          id: nextItem.baseItemId.raw,
          source: inSource,
          duration: nextDuration,
          window: AnalysisWindow.head,
        ),
      ]).timeout(const Duration(seconds: 40));
      if (transition.cancelled || !transition.planning) return;

      final refined = AutomixPlanner.refine(
        transition.plan!,
        currentDuration: duration,
        outTail: results[0],
        inHead: results[1],
      );
      // Too late to use a plan that starts before where we already are.
      if (_player.position > refined.outStart - const Duration(seconds: 1)) return;
      transition.plan = refined;
      _audioServiceBackgroundTaskLogger.info("Automix: $refined");
    } catch (e) {
      _audioServiceBackgroundTaskLogger.fine("Automix analysis failed; using the basic transition: $e");
    } finally {
      transition.planning = false;
    }
  }

  /// A plain copy of the current track's source. Never a second [LockCachingAudioSource] on the same cache file:
  /// two of those writing one file at once corrupt it.
  Future<AudioSource?> _tailSourceForCurrent() async {
    final current = _player.sequenceState.currentSource;
    if (current is LockCachingAudioSource) {
      final file = await current.cacheFile;
      if (file.existsSync() && !File("${file.path}.part").existsSync()) {
        return AudioSource.file(file.path, tag: current.tag);
      }
      return AudioSource.uri(current.uri, headers: current.headers, tag: current.tag);
    }
    if (current is UriAudioSource) return AudioSource.uri(current.uri, headers: current.headers, tag: current.tag);
    return null;
  }

  Future<void> _prepareTail(_Transition transition, Duration position) async {
    final plan = transition.plan!;
    try {
      final source = await _tailSourceForCurrent();
      if (source == null || transition.cancelled) {
        transition.plan = null;
        return;
      }
      final tail = _standbyPlayer;
      var at = plan.outStart - const Duration(seconds: 1);
      if (at < position) at = position;
      await tail.setAudioSource(source, initialPosition: at, preload: true);
      await tail.setLoopMode(LoopMode.off);
      if (tail.speed != transition.userSpeed) await tail.setSpeed(transition.userSpeed);

      // The tail must sound exactly like the outgoing track does now.
      await _standbyVolume.setInternalVolume(_volume._internalVolume);
      await _standbyVolume.setReplayGainVolume(_volume._replayGainVolume);
      await _standbyVolume.setFadeVolume(1.0);
      await _loudnessEnhancerEffectB?.setTargetGain(_enhancerGain);

      if (transition.cancelled) {
        await tail.stop();
        return;
      }
      transition.ready = true;
    } catch (e, stack) {
      _audioServiceBackgroundTaskLogger.warning("Could not prepare the crossfade tail", e, stack);
      transition.plan = null;
    }
  }

  static double _seconds(Duration d) => d.inMicroseconds / 1e6;

  /// The length of the beat around [time] in [beats], in seconds of that track.
  static double _beatLengthAt(List<double> beats, double time) {
    if (beats.length < 2) return 0.5;
    final i = BeatAnalysis.phaseIn(beats, time).floor().clamp(0, beats.length - 2);
    return beats[i + 1] - beats[i];
  }

  Future<void> _runCrossfade(_Transition transition) async {
    transition.running = true;
    final plan = transition.plan!;
    final tail = _standbyPlayer;
    final tailVolume = _standbyVolume;
    final mainVolume = _volume;
    final nextIndex = _player.nextIndex;
    final baseSpeed = transition.userSpeed;

    try {
      if (nextIndex == null) return;
      // Line the tail up with where the outgoing track actually is.
      final drift = tail.position - _player.position;
      if (drift.abs() > const Duration(milliseconds: 120)) await tail.seek(_player.position);
      final from = tail.position;
      unawaited(tail.play());

      // Only hand over once the tail is really producing sound, or the handover would leave a gap.
      final audible = await tail.positionStream
          .firstWhere((p) => tail.playing && p > from + const Duration(milliseconds: 30))
          .timeout(const Duration(milliseconds: 1500))
          .then((_) => true, onError: (_) => false);
      if (!audible || transition.cancelled) {
        _audioServiceBackgroundTaskLogger.info("Crossfade tail did not start; playing gaplessly instead");
        await tail.stop();
        return;
      }

      // The tail now carries the outgoing track; move _player on to the next one, silently at first, placed so its
      // cue point lands exactly on the outgoing track's [outStart].
      await mainVolume.setFadeVolume(0.0);
      final speed = plan.beatMatched ? baseSpeed * plan.speed : baseSpeed;
      if (speed != _player.speed) await _player.setSpeed(speed);
      final lead = _seconds(plan.outStart) - _seconds(tail.position);
      var target = _seconds(plan.inCue) - lead * (plan.beatMatched ? plan.speed : 1.0);
      if (target < 0) target = 0;
      await _player.seek(Duration(microseconds: (target * 1e6).round()), index: nextIndex);

      final outStart = _seconds(plan.outStart);
      final outEnd = _seconds(plan.outEnd);
      final length = max(0.05, outEnd - outStart);
      final watch = Stopwatch()..start();
      final timeout = Duration(milliseconds: (length * 1600).round() + 3000);
      var currentSpeed = speed;
      var lastSpeedChange = Duration.zero;
      var lastJump = Duration.zero;
      var jumps = 0;

      while (!transition.cancelled) {
        final outPos = _seconds(tail.position);
        final t = ((outPos - outStart) / length).clamp(0.0, 1.0);
        await Future.wait([tailVolume.setFadeVolume(plan.fadeOut(t)), mainVolume.setFadeVolume(plan.fadeIn(t))]);
        if (t >= 1.0 || tail.processingState == ProcessingState.completed || watch.elapsed > timeout) break;

        if (plan.beatMatched) {
          // Keep the two in phase: how far (in beats) the incoming track is from where its beats should be.
          final inPos = _seconds(_player.position);
          final error =
              (BeatAnalysis.phaseIn(plan.inBeats, inPos) - plan.inAnchor) -
              (BeatAnalysis.phaseIn(plan.outBeats, outPos) - plan.outAnchor);
          final now = watch.elapsed;
          if (error.abs() > 0.15 && jumps < 2 && now - lastJump > const Duration(milliseconds: 500) && t < 0.4) {
            // Far off (start-up latency): jump into place while the incoming track is still quiet.
            final fix = Duration(microseconds: (-error * _beatLengthAt(plan.inBeats, inPos) * 1e6).round());
            await _player.seek(_player.position + fix);
            jumps++;
            lastJump = now;
          } else if (now - lastSpeedChange > const Duration(milliseconds: 150)) {
            // Close: nudge the tempo, like a DJ riding the pitch fader.
            final wanted = speed * (1 - (error * 0.6).clamp(-0.04, 0.04));
            if ((wanted - currentSpeed).abs() > 0.002) {
              await _player.setSpeed(wanted);
              currentSpeed = wanted;
              lastSpeedChange = now;
            }
          }
        }
        await Future<void>.delayed(_audioFadeStepDuration);
      }
      if (transition.cancelled) return;

      await tail.stop();
      await tailVolume.setFadeVolume(1.0);
      await mainVolume.setFadeVolume(1.0);

      // Let the next track drift back to its own tempo, slowly enough not to be heard.
      if (_player.speed != baseSpeed) {
        const steps = 40;
        final start = _player.speed;
        for (var step = 1; step <= steps && !transition.cancelled; step++) {
          await Future<void>.delayed(_tempoGlide ~/ steps);
          await _player.setSpeed(start + (baseSpeed - start) * step / steps);
        }
      }
    } catch (e, stack) {
      _audioServiceBackgroundTaskLogger.warning("Crossfade failed", e, stack);
    } finally {
      if (identical(_transition, transition)) _transition = null;
      if (!transition.cancelled) {
        await tail.stop();
        await tailVolume.setFadeVolume(1.0);
        await mainVolume.setFadeVolume(1.0);
        if (_player.speed != baseSpeed) await _player.setSpeed(baseSpeed);
      }
    }
  }

  /// Cancels a planned or running transition: the tail stops and _player plays at full volume and normal speed.
  Future<void> _abortCrossfadeIfInProgress() async {
    final transition = _transition;
    if (transition == null) return;
    transition.cancelled = true;
    _transition = null;

    final wasRunning = transition.running;
    if (wasRunning) {
      // Let an in-flight fade step land before restoring the volume over it.
      await Future<void>.delayed(_audioFadeStepDuration);
    }
    if (transition.ready || wasRunning) await _standbyPlayer.stop();
    await _standbyVolume.setFadeVolume(1.0);
    if (wasRunning) {
      await _volume.setFadeVolume(1.0);
      if (_player.speed != transition.userSpeed) await _player.setSpeed(transition.userSpeed);
    }
  }

  SleepTimer? get sleepTimer => _timer.value;

  /// this could be useful for updating queue state from this player class, but isn't used right now due to limitations with just_audio
  void setQueueCallbacks({required Future<bool> Function() previousTrackCallback}) {
    _queueCallbackPreviousTrack = previousTrackCallback;
  }

  Future<Duration?> setQueueItems(
    List<FinampQueueItem> queueItems, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    try {
      final result = await _player.setAudioSources(
        await Future.wait(queueItems.map(_queueItemToAudioSource)),
        preload: preload,
        initialIndex: initialIndex,
        initialPosition: initialPosition,
        shuffleOrder: shuffleOrder,
      );
      return result;
    } on PlayerException catch (e) {
      _audioServiceBackgroundTaskLogger.severe("Player error code ${e.code}: ${e.message}");
      GlobalSnackbar.error(e);
    } on PlayerInterruptedException catch (e) {
      _audioServiceBackgroundTaskLogger.warning("Player interrupted: ${e.message}");
      GlobalSnackbar.error(e);
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe("Player error ${e.toString()}");
      GlobalSnackbar.error(e);
    }
    return null;
  }

  Future<void> appendFinampQueueItem(FinampQueueItem queueItem) async {
    return _player.addAudioSource(await _queueItemToAudioSource(queueItem));
  }

  Future<void> appendFinampQueueItems(List<FinampQueueItem> queueItems) async {
    return _player.addAudioSources(await Future.wait(queueItems.map(_queueItemToAudioSource)));
  }

  Future<void> insertFinampQueueItemAt(int index, FinampQueueItem queueItem) async {
    return _player.insertAudioSource(index, await _queueItemToAudioSource(queueItem));
  }

  Future<void> insertFinampQueueItems(int index, List<FinampQueueItem> queueItems) async {
    return _player.insertAudioSources(index, await Future.wait(queueItems.map(_queueItemToAudioSource)));
  }

  Future<void> moveFinampQueueItem(int currentIndex, int newIndex) {
    return _player.moveAudioSource(currentIndex, newIndex);
  }

  Future<void> removeFinampQueueItemAt(int index) {
    return _player.removeAudioSourceAt(index);
  }

  Future<void> removeFinampQueueItemRange(int start, int end) {
    return _player.removeAudioSourceRange(start, end);
  }

  Future<void> clearFinampQueueItems() {
    return _player.clearAudioSources();
  }

  Future<void> dispose() => Future.wait([_playerA.dispose(), _playerB.dispose()]);

  @override
  Future<void> play({bool disableFade = false}) async {
    _awaitingRadioAfter = null;
    _audioServiceBackgroundTaskLogger.fine(
      "play() start: disableFade=$disableFade, playing=${_player.playing}, fadeDirection=${fadeState.value.fadeDirection}, currentIndex=${_player.currentIndex}, position=${_player.position}",
    );
    if (_shouldIgnorePlayPauseAfterRecentSkip) {
      return;
    }
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.play();
    // Mirroring the controlled device's queue: never start the local player, the device is the one playing.
    if (RemotePlayback.isActive) return;
    if (AppleTvAudioChannel.isSupported) {
      return _tvPlay();
    }
    if (!disableFade && FinampSettingsHelper.finampSettings.audioFadeInDuration > Duration.zero) {
      return fadeInAndPlay();
    } else {
      await _volume.setFadeVolume(1.0);
      return _player.play();
    }
  }

  double get speed => _player.speed;

  @override
  Future<void> setSpeed(final double speed) async {
    if (HifiService.instance.bitPerfectActive && speed != 1.0) {
      // Changing the speed resamples or time-stretches: refused while bit-perfect output is on.
      _audioServiceBackgroundTaskLogger.info("Speed $speed ignored: bit-perfect output is on");
      await _player.setSpeed(1.0);
      return HifiService.instance.apply();
    }
    return _player.setSpeed(speed);
  }

  Future<void> setPitch(final double pitch) async {
    return _player.setPitch(pitch);
  }

  void setVolume(final double volume) async {
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.setVolume(volume);
    await _standbyVolume.setInternalVolume(volume);
    return _volume.setInternalVolume(volume);
  }

  // ---------------------------------------------------------------------
  // Equalizer
  // ---------------------------------------------------------------------

  Future<void> _forEachEqualizerPlayer(
    Future<void> Function(AndroidEqualizer? android, DarwinEqualizer? darwin) action,
  ) async {
    await action(_androidEqualizerA, _darwinEqualizerA);
    await action(_androidEqualizerB, _darwinEqualizerB);
  }

  /// The center frequency (Hz) of each equalizer band, in order. Empty if no
  /// equalizer is available on this platform. Android bands are
  /// device-reported; iOS/macOS use the fixed `darwinEqualizerCenterFrequencies`.
  Future<List<double>> getEqualizerBandFrequencies() async {
    if (_androidEqualizerA != null) {
      final params = await _androidEqualizerA!.parameters;
      return params.bands.map((band) => band.centerFrequency).toList();
    }
    if (_darwinEqualizerA != null) {
      final params = await _darwinEqualizerA!.parameters;
      return params.bands.map((band) => band.centerFrequency).toList();
    }
    return [];
  }

  Future<void> _applyEqualizerEnabled(bool enabled) async {
    // Bit-perfect: the EQ stays off whatever its setting.
    enabled = enabled && !HifiService.instance.bitPerfectActive;
    await _forEachEqualizerPlayer((android, darwin) async {
      await android?.setEnabled(enabled);
      await darwin?.setEnabled(enabled);
    });
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    FinampSetters.setEqualizerEnabled(enabled);
    await _applyEqualizerEnabled(enabled);
  }

  Future<void> _applyEqualizerBandGain(int bandIndex, double gainDb) async {
    gainDb = gainDb.clamp(-12.0, 12.0);
    FinampSetters.setEqualizerBandGains(bandIndex, gainDb);
    await _forEachEqualizerPlayer((android, darwin) async {
      if (android != null) {
        final params = await android.parameters;
        if (bandIndex < params.bands.length) {
          await params.bands[bandIndex].setGain(gainDb);
        }
      }
      if (darwin != null) {
        final params = await darwin.parameters;
        if (bandIndex < params.bands.length) {
          await params.bands[bandIndex].setGain(gainDb);
        }
      }
    });
  }

  /// Sets a single band's gain (clamped to +/-12 dB), persists it, and marks
  /// the active preset as custom (cleared).
  Future<void> setEqualizerBandGain(int bandIndex, double gainDb) async {
    await _applyEqualizerBandGain(bandIndex, gainDb);
    FinampSetters.setEqualizerActivePreset(null);
  }

  /// Applies a named preset (see `equalizerPresets` in equalizer_presets.dart)
  /// to every available band, mapping preset gains onto this platform's
  /// actual band frequencies.
  Future<void> applyEqualizerPreset(String presetName) async {
    final frequencies = await getEqualizerBandFrequencies();
    for (var i = 0; i < frequencies.length; i++) {
      await _applyEqualizerBandGain(i, equalizerPresetGainForFrequency(presetName, frequencies[i]));
    }
    FinampSetters.setEqualizerActivePreset(presetName);
  }

  /// Restores the persisted equalizer enabled/gain state onto freshly
  /// constructed effect instances. Some devices throw when equalizer effects
  /// are attached (mirrors the loudness enhancer's fallback above; see
  /// https://github.com/UnicornsOnLSD/finamp/issues/1343), so this disables
  /// the equalizer permanently for this install rather than crashing.
  void _restoreEqualizerState() {
    if (!equalizerAvailable) return;
    try {
      final settings = FinampSettingsHelper.finampSettings;
      for (final entry in settings.equalizerBandGains.entries) {
        unawaited(_applyEqualizerBandGain(entry.key, entry.value));
      }
      unawaited(_applyEqualizerEnabled(settings.equalizerEnabled));
    } catch (e, st) {
      _audioServiceBackgroundTaskLogger.warning("Disabling equalizer after initialization error", e, st);
      _androidEqualizerA = null;
      _androidEqualizerB = null;
      _darwinEqualizerA = null;
      _darwinEqualizerB = null;
      FinampSetters.setEqualizerEnabled(false);
    }
  }

  @override
  Future<void> pause({bool disableFade = false}) async {
    _awaitingRadioAfter = null;
    _audioServiceBackgroundTaskLogger.fine(
      "pause() start: disableFade=$disableFade, playing=${_player.playing}, fadeDirection=${fadeState.value.fadeDirection}, currentIndex=${_player.currentIndex}, position=${_player.position}",
    );
    if (_shouldIgnorePlayPauseAfterRecentSkip) {
      return;
    }
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.pause();
    if (AppleTvAudioChannel.isSupported) {
      return _tvPause();
    }
    await _abortCrossfadeIfInProgress();
    if (!disableFade && FinampSettingsHelper.finampSettings.audioFadeOutDuration > Duration.zero) {
      return fadeOutAndPause();
    } else {
      return _player.pause();
    }
  }

  int getFadeSteps(Duration fadeDuration) {
    final steps = (fadeDuration.inMilliseconds / _audioFadeStepDuration.inMilliseconds).toInt();
    return steps < 1 ? 1 : steps;
  }

  double _getVolumeFadeInStepSize([Duration? overrideDuration]) {
    final steps = getFadeSteps(overrideDuration ?? FinampSettingsHelper.finampSettings.audioFadeInDuration);
    return 1.0 / steps;
  }

  double _getVolumeFadeOutStepSize([Duration? overrideDuration]) {
    final steps = getFadeSteps(overrideDuration ?? FinampSettingsHelper.finampSettings.audioFadeOutDuration);
    return 1.0 / steps;
  }

  int _fadeGeneration = 0;

  Future<void> _fadeAudio(FadeDirection direction, {bool pauseOnFadeOutComplete = true, Duration? fadeDuration}) async {
    final myGeneration = ++_fadeGeneration;

    fadeState.add(
      FadeState(
        fadeVolume: direction == FadeDirection.fadeIn ? 0.0 : 1.0,
        volumeFadeInStepSize: _getVolumeFadeInStepSize(fadeDuration),
        volumeFadeOutStepSize: _getVolumeFadeOutStepSize(fadeDuration),
        fadeDirection: direction,
      ),
    );

    // Prepare fade-in
    Future<void>? fut;
    if (direction == FadeDirection.fadeIn) {
      await _volume.setFadeVolume(0.0);
      fut = _player.play();
    }

    bool cancelled = false;
    await Stream.periodic(
      _audioFadeStepDuration,
      (_) => fadeState.value,
    ).takeWhile((fade) => fade.fadeDirection != FadeDirection.none && !cancelled).forEach((state) async {
      if (myGeneration != _fadeGeneration) {
        cancelled = true;
        return;
      }
      switch (state.fadeDirection) {
        case FadeDirection.fadeIn:
          var newVolume = state.fadeVolume + state.volumeFadeInStepSize;
          await _volume.setFadeVolume(newVolume);
          fadeState.add(state.copyWith(fadeVolume: newVolume));
          if (newVolume >= 1.0) {
            fadeState.add(state.copyWith(fadeDirection: FadeDirection.none));
            cancelled = true;
          }
          break;
        case FadeDirection.fadeOut:
          var newVolume = state.fadeVolume - state.volumeFadeOutStepSize;
          await _volume.setFadeVolume(newVolume);
          fadeState.add(state.copyWith(fadeVolume: newVolume));
          if (newVolume <= 0.0) {
            fadeState.add(state.copyWith(fadeDirection: FadeDirection.none));
            cancelled = true;

            if (pauseOnFadeOutComplete) {
              fut = _player.pause();
            }
          }
          break;
        default:
          break;
      }
    });

    return fut;
  }

  Future<void> fadeOutAndPause() async {
    switch (fadeState.value.fadeDirection) {
      case FadeDirection.fadeOut:
        return;
      case FadeDirection.fadeIn:
        // change fade direction
        fadeState.add(fadeState.value.copyWith(fadeDirection: FadeDirection.fadeOut));
        return;
      case FadeDirection.none:
        return _fadeAudio(FadeDirection.fadeOut);
    }
  }

  Future<void> fadeInAndPlay() async {
    switch (fadeState.value.fadeDirection) {
      case FadeDirection.fadeIn:
        return;
      case FadeDirection.fadeOut:
        // change fade direction
        fadeState.add(fadeState.value.copyWith(fadeDirection: FadeDirection.fadeIn));
        return;
      case FadeDirection.none:
        return _fadeAudio(FadeDirection.fadeIn);
    }
  }

  Future<void> togglePlayback() {
    if (RemotePlayback.isForwarding) {
      final remote = RemotePlayback.current!;
      return remote.playing ? remote.pause() : remote.play();
    }
    if (_effectivePlaying) {
      return pause();
    } else {
      return play();
    }
  }

  @override
  Future<void> stop() async {
    try {
      _audioServiceBackgroundTaskLogger.info("Audio service received stop command");

      if (FinampSettingsHelper.finampSettings.clearQueueOnStopEvent) {
        await GetIt.instance<QueueService>().stopAndClearQueue();
      } else {
        // stop the player to release native assets but do not clear queue or reset playback state
        await stopPlayback();
      }
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  Future<void> stopPlayback() async {
    _awaitingRadioAfter = null;
    try {
      clearSleepTimer();
      await _abortCrossfadeIfInProgress();

      if (AppleTvAudioChannel.isSupported) {
        _tvPlaying = false;
        _tvLoadedItemId = null;
        await AppleTvAudioChannel.instance.stop();
        _pushTvPlaybackState();
      }
      await _player.stop();
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  /// The track the radio ran out on while playing. Any playback command from the listener clears it.
  String? _awaitingRadioAfter;

  /// Carries on playing once the radio delivers tracks after the queue ran dry.
  Future<void> resumeAfterRadioRefill() async {
    final waitingAfter = _awaitingRadioAfter;
    if (waitingAfter == null || !_player.hasNext) return;
    _awaitingRadioAfter = null;
    final current = _player.sequenceState.currentSource?.tag;
    if (current is! FinampQueueItem || current.id != waitingAfter) return;
    _audioServiceBackgroundTaskLogger.info("Radio refilled the queue, resuming playback.");
    await _player.seekToNext();
    await play();
  }

  Future<void> handleEndOfQueue() async {
    try {
      _audioServiceBackgroundTaskLogger.info("Queue completed.");
      final wasPlaying = _player.playing || _tvPlaying || _awaitingRadioAfter != null;
      final lastItem = _player.sequenceState.currentSource?.tag;
      // A full stop will trigger a re-shuffle with an unshuffled first
      // item, so only pause.
      await pause(disableFade: true);
      if (FinampSettingsHelper.finampSettings.radioEnabled) {
        // Skipping to zero with empty queue re-triggers queue complete event
        // while radio is enable, we should never reach the end of the queue
        // if we end up reaching it, e.g. because the current radio mode becomes available (offline, etc.), we want to pause without resetting the queue, so that the user can fix the radio issue and resume, if desired.
        // Seek back a bit to avoid resetting the track to position zero when the queue is updated
        final seekBackTarget = playbackPosition - Duration(milliseconds: 500);
        await seek(seekBackTarget.isNegative ? Duration.zero : seekBackTarget);
        // set last: pausing and seeking clear it
        if (wasPlaying && lastItem is FinampQueueItem) _awaitingRadioAfter = lastItem.id;
      } else {
        if (_player.effectiveIndices.isNotEmpty) {
          await skipToIndex(0);
        }
      }
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  int getPlayPositionInSeconds() {
    return _player.position.inSeconds;
  }

  @override
  Future<void> skipToPrevious({bool forceSkip = false}) async {
    _awaitingRadioAfter = null;
    _audioServiceBackgroundTaskLogger.fine(
      "skipToPrevious() start: forceSkip=$forceSkip, playing=${_player.playing}, fadeDirection=${fadeState.value.fadeDirection}, hasPrevious=${_player.hasPrevious}, loopMode=${_player.loopMode}, currentIndex=${_player.currentIndex}, position=${_player.position}",
    );
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.previous();
    _lastSkipCommandAt = DateTime.now();
    bool doSkip = true;

    _markManualSeek();
    await _abortCrossfadeIfInProgress();
    try {
      if (_queueCallbackPreviousTrack != null) {
        doSkip = await _queueCallbackPreviousTrack!();
      } else {
        doSkip = _player.position.inSeconds < 5;
      }

      // This can only be true if on first track while loop mode is off
      if (!_player.hasPrevious) {
        await _player.seek(Duration.zero);
      } else {
        if (doSkip || forceSkip) {
          if (_player.loopMode == LoopMode.one) {
            // if the user manually skips to the previous track, they probably want to actually skip to the previous track
            await skipByOffset(-1); //!!! don't use _player.previousIndex here, because that adjusts based on loop mode
          } else {
            await _player.seekToPrevious();
          }
        } else {
          await _player.seek(Duration.zero);
        }
      }
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  @override
  Future<void> skipToNext() async {
    _awaitingRadioAfter = null;
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.next();
    _audioServiceBackgroundTaskLogger.fine(
      "skipToNext() start: playing=${_player.playing}, fadeDirection=${fadeState.value.fadeDirection}, hasNext=${_player.hasNext}, loopMode=${_player.loopMode}, currentIndex=${_player.currentIndex}, position=${_player.position}",
    );
    _lastSkipCommandAt = DateTime.now();
    _markManualSeek();
    await _abortCrossfadeIfInProgress();
    try {
      if (_player.loopMode == LoopMode.one || !_player.hasNext) {
        // if the user manually skips to the next track, they probably want to actually skip to the next track
        await skipByOffset(1); //!!! don't use _player.nextIndex here, because that adjusts based on loop mode
      } else {
        await _player.seekToNext();
      }
      _audioServiceBackgroundTaskLogger.finer("_player.nextIndex: ${_player.nextIndex}");
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  Future<void> skipByOffset(int offset) async {
    _awaitingRadioAfter = null;
    _audioServiceBackgroundTaskLogger.fine("skipping by offset: $offset");
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.skipByOffset(offset);

    _markManualSeek();
    await _abortCrossfadeIfInProgress();
    try {
      int queueIndex = _player.shuffleModeEnabled
          ? shuffleIndices.indexOf((_player.currentIndex ?? 0)) + offset
          : (_player.currentIndex ?? 0) + offset;
      if (queueIndex >= _player.effectiveIndices.length) {
        if (_player.loopMode == LoopMode.off) {
          //!!! seek to end of track to for the player to handle the end of queue
          // this is hacky, but seems to be the only way to get the proper events that the playback history service needs
          //TODO Finamp should probably use its own event system that is able to convey the necessary information
          return await _player.seek(_player.duration);
        }
        queueIndex %= (_player.effectiveIndices.length);
      }
      if (queueIndex < 0) {
        if (_player.loopMode == LoopMode.off) {
          queueIndex = 0;
        } else {
          queueIndex %= (_player.effectiveIndices.length);
        }
      }
      await _player.seek(Duration.zero, index: _player.shuffleModeEnabled ? shuffleIndices[queueIndex] : queueIndex);
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  Future<void> skipToIndex(int index) async {
    _awaitingRadioAfter = null;
    _audioServiceBackgroundTaskLogger.fine("skipping to index: $index");
    if (RemotePlayback.isForwarding) {
      final current = queueIndex;
      return RemotePlayback.current!.skipByOffset(current == null ? index : index - current);
    }

    _markManualSeek();
    await _abortCrossfadeIfInProgress();
    try {
      await _player.seek(Duration.zero, index: _player.shuffleModeEnabled ? shuffleIndices[index] : index);
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    _awaitingRadioAfter = null;
    if (RemotePlayback.isForwarding) return RemotePlayback.current!.seek(position);
    if (_currentIsLive) return; // live radio: nothing to seek in
    _markManualSeek();
    await _abortCrossfadeIfInProgress();
    try {
      await _player.seek(position);
      if (AppleTvAudioChannel.isSupported) {
        _tvPosition = position;
        _tvPositionAt = DateTime.now();
        await AppleTvAudioChannel.instance.seek(position);
        _pushTvPlaybackState();
      }
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  Future<void> shuffle() async {
    await _abortCrossfadeIfInProgress();
    try {
      await _player.shuffle();
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    try {
      switch (shuffleMode) {
        case AudioServiceShuffleMode.all:
          await _player.setShuffleModeEnabled(true);
          break;
        case AudioServiceShuffleMode.none:
          await _player.setShuffleModeEnabled(false);
          break;
        default:
          return Future.error(
            "Unsupported AudioServiceRepeatMode! Received ${shuffleMode.toString()}, requires all or none.",
          );
      }
      _audioServiceBackgroundTaskLogger.info("Set shuffle mode to $shuffleMode");
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    try {
      switch (repeatMode) {
        case AudioServiceRepeatMode.all:
          await _player.setLoopMode(LoopMode.all);
          break;
        case AudioServiceRepeatMode.none:
          await _player.setLoopMode(LoopMode.off);
          break;
        case AudioServiceRepeatMode.one:
          await _player.setLoopMode(LoopMode.one);
          break;
        default:
          return Future.error(
            "Unsupported AudioServiceRepeatMode! Received ${repeatMode.toString()}, requires all, none, or one.",
          );
      }
      _audioServiceBackgroundTaskLogger.info("Set repeat mode to $repeatMode");
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return Future.error(e);
    }
  }

  /// Returns the top-level browsable categories for use in a media browser.
  List<MediaItem> _getRootMenu() {
    return [
      MediaItem(
        id: MediaItemId(contentType: ContentType.albums, parentType: MediaItemParentType.rootCollection).toString(),
        // ignore: deprecated_member_use_from_same_package
        title: _appLocalizations?.albums ?? ContentType.albums.toString(),
        playable: false,
      ),
      MediaItem(
        id: MediaItemId(
          contentType: ContentType.performingArtists,
          parentType: MediaItemParentType.rootCollection,
        ).toString(),
        // ignore: deprecated_member_use_from_same_package
        title: _appLocalizations?.artists ?? ContentType.performingArtists.toString(),
        playable: false,
      ),
      MediaItem(
        id: MediaItemId(contentType: ContentType.playlists, parentType: MediaItemParentType.rootCollection).toString(),
        // ignore: deprecated_member_use_from_same_package
        title: _appLocalizations?.playlists ?? ContentType.playlists.toString(),
        playable: false,
      ),
      MediaItem(
        id: MediaItemId(contentType: ContentType.genres, parentType: MediaItemParentType.rootCollection).toString(),
        // ignore: deprecated_member_use_from_same_package
        title: _appLocalizations?.genres ?? ContentType.genres.toString(),
        playable: false,
      ),
      MediaItem(
        id: MediaItemId(contentType: ContentType.tracks, parentType: MediaItemParentType.rootCollection).toString(),
        // ignore: deprecated_member_use_from_same_package
        title: _appLocalizations?.tracks ?? ContentType.tracks.toString(),
        playable: false,
      ),
    ];
  }

  /// Implements a media browser, like used in Android Auto.
  /// Called with the ID of a non-playable (and therefore browsable) [MediaItem], and returns a list of its children.
  /// We jerry-rig the [parentMediaId] to be a JSON string that can be parsed into a [MediaItemId] object, otherwise we don't have a way to tell which item the parentMediaId refers to.
  /// There are some special IDs that might be passed to this method:
  /// - [AudioService.browsableRootId] is passed when the client requests the root menu (the list of top-level categories)
  /// - [AudioService.recentRootId] is passed when the client requests the recent items (e.g. in the "For you" section of Android Auto).
  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    // display root category/parent
    if (parentMediaId == AudioService.browsableRootId) {
      _appLocalizations ??= await AppLocalizations.delegate.load(
        FinampSettingsHelper.finampSettings.locale ?? const Locale("en", "US"),
      );

      return _getRootMenu();
    } else if (parentMediaId == AudioService.recentRootId) {
      // return await _androidAutoHelper.getRecentItems();
      // return playlists for now
      return await _androidAutoHelper.getMediaItems(
        MediaItemId(contentType: ContentType.playlists, parentType: MediaItemParentType.rootCollection),
      );
    } else {
      try {
        final itemId = MediaItemId.fromJson(jsonDecode(parentMediaId) as Map<String, dynamic>);

        return await _androidAutoHelper.getMediaItems(itemId);
      } catch (e) {
        _audioServiceBackgroundTaskLogger.severe(e);
        return super.getChildren(parentMediaId);
      }
    }
  }

  /// Called when a media item is requested to be played.
  /// We jerry-rig the [mediaId] to be a JSON string that can be parsed into a [MediaItemId] object, otherwise we don't have a way to tell which item the mediaId refers to.
  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    try {
      if (mediaId == QueueItemSourceNameType.shuffleAll.name) {
        return await _androidAutoHelper.shuffleAllTracks();
      }
      final mediaItemId = MediaItemId.fromJson(jsonDecode(mediaId) as Map<String, dynamic>);

      return await _androidAutoHelper.playFromMediaId(mediaItemId);
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe(e);
      return super.playFromMediaId(mediaId, extras);
    }
  }

  /// Called when a media browser performs a search, e.g. using a search bar or to correct a voice search.
  /// Currently, the [extras] parameter isn't passed correctly by AudioService, so some of the metadata available during a voice search isn't available here, that's why we store the [lastSearchQuery] to use it here.
  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async {
    _audioServiceBackgroundTaskLogger.info("search: $query ; extras: $extras");

    final previousItemTitle = _androidAutoHelper.lastSearchQuery?.extras?["android.intent.extra.title"] as String?;

    final currentSearchQuery = AndroidAutoSearchQuery(query, extras);

    if (previousItemTitle != null) {
      // when voice searching for a track with title + artist, Android Auto / Google Assistant combines the title and artist into a single query, with no way to differentiate them
      // so we try to instead use the title provided in the extras right after the voice search, and just search for that
      if (query.contains(previousItemTitle)) {
        // if the the title is fully contained in the query, we can assume that the user clicked on the "Search Results" button on the player screen
        currentSearchQuery.rawQuery = previousItemTitle;
        currentSearchQuery.extras = _androidAutoHelper.lastSearchQuery?.extras;
      } else {
        // otherwise, we assume they're searching for something else, and discard the previous search query
        _androidAutoHelper.setLastSearchQuery(null);
      }
    }

    final results = await _androidAutoHelper.searchItems(currentSearchQuery);
    return results;
  }

  /// Called when the user asks for an item to be played based on a query.
  /// In this case, the search needs to be performed and the "best" result should be played immediately.
  /// [extras] can contain additional information about the search, like the original query, a title, artist, or album (all optional and filled in by e.g. the Voice Assistant for popular items. Provided fields can indicate which type of item was requested).
  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    _audioServiceBackgroundTaskLogger.info("playFromSearch: $query ; extras: $extras");
    final searchQuery = AndroidAutoSearchQuery(query, extras);
    _androidAutoHelper.setLastSearchQuery(searchQuery);
    await _androidAutoHelper.playFromSearch(searchQuery);
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    try {
      final action = CustomPlaybackActions.values.firstWhere((element) => element.name == name);
      switch (action) {
        case CustomPlaybackActions.shuffle:
          final queueService = GetIt.instance<QueueService>();
          return queueService.togglePlaybackOrder();
        case CustomPlaybackActions.radio:
          RadioServiceHelper.toggleRadio();
        case CustomPlaybackActions.toggleFavorite:
          return toggleFavoriteStatusOfCurrentTrack();
        case CustomPlaybackActions.dbusVolume:
          final volume = extras?["value"] as double?;
          if (volume != null) {
            _audioServiceBackgroundTaskLogger.info("Setting volume to $volume from dbus.");
            await _volume.setInternalVolume(volume);
          }
      }
    } catch (e) {
      _audioServiceBackgroundTaskLogger.severe("Custom action '$name' not found.", e);
    }

    // only called if no custom action was found
    return await super.customAction(name, extras);
  }

  Future<void> toggleFavoriteStatusOfCurrentTrack() async {
    final ref = GetIt.instance<ProviderContainer>();
    jellyfin_models.BaseItemDto? currentItem;

    if (mediaItem.valueOrNull?.extras?["itemJson"] != null) {
      currentItem = jellyfin_models.BaseItemDto.fromJson(
        mediaItem.valueOrNull?.extras!["itemJson"] as Map<String, dynamic>,
      );
    } else {
      return;
    }

    bool isFavorite = currentItem.userData?.isFavorite ?? false;
    // get current favorite status from the provider
    isFavorite = ref.read(isFavoriteProvider(currentItem));
    // update favorite status with the value returned by the provider
    isFavorite = ref.read(isFavoriteProvider(currentItem).notifier).updateFavorite(!isFavorite);
    return refreshPlaybackStateAndMediaNotification();
  }

  bool _pendingLoad = false;

  /// Shows the player's normal loading state immediately, before the player has
  /// actually started loading. Used when resolving a stream takes a while (yt-dlp)
  /// so the UI reacts to the tap. Real player events can't undo it: it stays until
  /// [endPendingLoad] (the player has taken over, or starting failed).
  void showPendingLoad() {
    _pendingLoad = true;
    unawaited(refreshPlaybackStateAndMediaNotification());
  }

  void endPendingLoad() {
    if (!_pendingLoad) return;
    _pendingLoad = false;
    unawaited(refreshPlaybackStateAndMediaNotification());
  }

  Future<void> refreshPlaybackStateAndMediaNotification() async {
    // re-trigger the playbackState update to update the notification
    final event = _transformEvent(_player.playbackEvent);
    return playbackState.add(event);
  }

  // triggers when skipping to specific item in android auto queue
  @override
  Future<void> skipToQueueItem(int index) async {
    return skipToIndex(index);
  }

  void _applyVolumeNormalization(MediaItem? currentTrack) {
    if (FinampSettingsHelper.finampSettings.volumeNormalizationActive && currentTrack != null) {
      final baseItem = jellyfin_models.BaseItemDto.fromJson(currentTrack.extras?["itemJson"] as Map<String, dynamic>);

      double? effectiveGainChange = getGainForCurrentPlayback(currentTrack, baseItem);

      _volumeNormalizationLogger.info(
        "normalization gain for '${baseItem.name}': $effectiveGainChange (track gain change: ${baseItem.normalizationGain})",
      );
      if (effectiveGainChange != null) {
        if (_loudnessEnhancerEffectA != null) {
          _enhancerGain = effectiveGainChange;
          _loudnessEnhancerEffectA?.setTargetGain(effectiveGainChange);
          // The standby player may be playing the previous track's tail; it keeps that track's gain.
          if (_transition == null) _loudnessEnhancerEffectB?.setTargetGain(effectiveGainChange);
        } else {
          final newVolume =
              iosBaseVolumeGainFactor *
              pow(
                10.0,
                effectiveGainChange / 20.0,
              ); // https://sound.stackexchange.com/questions/38722/convert-db-value-to-linear-scale
          _volumeNormalizationLogger.finer("new volume: $newVolume");
          _volume.setReplayGainVolume(newVolume);
        }
      } else {
        if (_loudnessEnhancerEffectA != null) {
          // reset gain offset
          _enhancerGain = 0;
          _loudnessEnhancerEffectA?.setTargetGain(0);
          if (_transition == null) _loudnessEnhancerEffectB?.setTargetGain(0);
        }
        _volume.setReplayGainVolume(
          iosBaseVolumeGainFactor,
        ); //!!! it's important that the base gain is used instead of 1.0, so that any tracks without normalization gain information don't fall back to full volume, but to the base volume for iOS
      }
    }
  }

  /// Handles a sleep timer triggering, pausing play and clearing the timer
  void completeSleepTimer() {
    pause();
    _timer.value?.cancel();
    _timer.value = null;
    // stop playback reporting, since the playback is not expected to resume in the near future
    GetIt.instance<PlaybackHistoryService>().reportPlaybackStopped();
  }

  /// Starts the new sleep timer
  void startSleepTimer(SleepTimer newSleepTimer) {
    _timer.value = newSleepTimer;
    sleepTimer?.start(completeSleepTimer);
  }

  /// Cancels the sleep timer and clears it.
  void clearSleepTimer() {
    _timer.value?.cancel();
    _timer.value = null;
  }

  // Duration get sleepTimerRemaining {
  //   return sleepTimer.getRemaining();
  // }

  /// Transform a just_audio event into an audio_service state.
  ///
  /// This method is used from the constructor. Every event received from the
  /// just_audio player will be transformed into an audio_service state so that
  /// it can be broadcast to audio_service clients.
  PlaybackState _transformEvent(PlaybackEvent event) {
    jellyfin_models.BaseItemDto? currentItem;
    bool isFavorite = false;
    final isTvOS = AppleTvAudioChannel.isSupported;

    if (!isTvOS) {
      // Sync playback state to iOS for CarPlay Now Playing screen
      IosPlaybackStateSync.setPlaybackState(isPlaying: _player.playing);
    }

    if (mediaItem.valueOrNull?.extras?["itemJson"] != null) {
      currentItem = jellyfin_models.BaseItemDto.fromJson(
        mediaItem.valueOrNull?.extras!["itemJson"] as Map<String, dynamic>,
      );
      isFavorite = GetIt.instance<ProviderContainer>().read(isFavoriteProvider(currentItem));
    }

    final radioEnabled = FinampSettingsHelper.finampSettings.radioEnabled;
    final radioActive = GetIt.instance<ProviderContainer>()
        .read(RadioServiceHelper.currentRadioAvailabilityStatusProvider)
        .isAvailable;

    // On tvOS _player is kept idle (see the tvOS playback fields above), so
    // playing/position/duration/processingState come from AppleTvAudioChannel
    // instead - everything else (queue index, shuffle, repeat) still comes
    // from _player, which stays the source of truth for the queue itself.
    final remote = RemotePlayback.current;
    final mirroring = remote != null && remote.active;
    final playing = mirroring ? remote.playing : (isTvOS ? _tvPlaying : _player.playing);

    var reportedPosition = mirroring ? remote.position : (isTvOS ? _tvPosition : _player.position);
    final trackDuration = isTvOS ? _tvDuration : _player.duration;
    if (trackDuration != null && trackDuration > Duration.zero && reportedPosition > trackDuration) {
      reportedPosition = trackDuration;
    }

    final processingState = mirroring
        ? (_player.audioSources.isEmpty ? AudioProcessingState.idle : AudioProcessingState.ready)
        : isTvOS
        ? (_tvBuffering
              ? AudioProcessingState.buffering
              : (_tvCurrentQueueItem == null ? AudioProcessingState.idle : AudioProcessingState.ready))
        : const {
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[_player.processingState]!;

    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        if (FinampSettingsHelper.finampSettings.showFavoriteButtonOnMediaNotification &&
            !FinampSettingsHelper.finampSettings.isOffline)
          MediaControl.custom(
            name: CustomPlaybackActions.toggleFavorite.name,
            androidIcon: isFavorite ? "drawable/baseline_heart_filled_24" : "drawable/baseline_heart_24",
            label: isFavorite ? GlobalSnackbar.requireL10n.removeFavorite : GlobalSnackbar.requireL10n.addFavorite,
          ),
        if (FinampSettingsHelper.finampSettings.showShuffleButtonOnMediaNotification)
          //TODO eventually we probably want separate settings for this, and not store them as individual booleans in Hive
          radioEnabled
              ? MediaControl.custom(
                  name: CustomPlaybackActions.radio.name,
                  androidIcon: radioActive ? "drawable/tabler_icons_radio_24" : "drawable/tabler_icons_radio_off_24",
                  label: radioActive
                      ? GlobalSnackbar.requireL10n.radioModeActiveTitle
                      : GlobalSnackbar.requireL10n.radioModeInactiveTitle,
                )
              : MediaControl.custom(
                  name: CustomPlaybackActions.shuffle.name,
                  androidIcon: _player.shuffleModeEnabled
                      ? "drawable/baseline_shuffle_on_24"
                      : "drawable/baseline_shuffle_24",
                  label: _player.shuffleModeEnabled
                      ? GlobalSnackbar.requireL10n.playbackOrderShuffledButtonLabel
                      : GlobalSnackbar.requireL10n.playbackOrderLinearButtonLabel,
                ),
        if (FinampSettingsHelper.finampSettings.showStopButtonOnMediaNotification)
          MediaControl.stop.copyWith(androidIcon: "drawable/baseline_stop_24"),
      ],
      systemActions: FinampSettingsHelper.finampSettings.showSeekControlsOnMediaNotification && !_currentIsLive
          ? const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward}
          : {},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: _pendingLoad ? AudioProcessingState.loading : processingState,
      playing: playing,
      //!!! use the current player position, since there might be a delay before this event is processed.
      // Do **not** use [event.updatePosition] or [event.bufferedPosition], since that could lead to a discontinuity in the playback position (resetting to 0) and cause incorrect history entries
      updatePosition: _pendingLoad ? Duration.zero : reportedPosition,
      bufferedPosition: isTvOS ? reportedPosition : _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _player.shuffleModeEnabled && shuffleIndices.isNotEmpty && event.currentIndex != null
          ? shuffleIndices.indexOf(event.currentIndex!)
          : event.currentIndex,
      shuffleMode: _player.shuffleModeEnabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: _audioServiceRepeatMode(_player.loopMode),
    );
  }

  int? get queueIndex => _player.shuffleModeEnabled && shuffleIndices.isNotEmpty && _player.currentIndex != null
      ? shuffleIndices.indexOf(_player.currentIndex!)
      : _player.currentIndex;
  SequenceState get sequenceState => _player.sequenceState;
  double get volume => RemotePlayback.current?.active ?? false
      ? RemotePlayback.current!.volume
      : (_volume._internalVolume * 100).roundToDouble() / 100;
  bool get paused => RemotePlayback.current?.active ?? false ? !RemotePlayback.current!.playing : !_effectivePlaying;

  // ---------------------------------------------------------------------
  // Diapason Connect mirroring
  //
  // While another device is controlled, the local queue mirrors its queue
  // (see ConnectRemoteController), the local player stays paused, and the
  // playback state everything reads is the remote device's.
  // ---------------------------------------------------------------------

  /// Re-publishes the playback state, e.g. when the controlled device reported a change.
  void refreshRemoteState() => playbackState.add(_transformEvent(_player.playbackEvent));

  /// Moves the (silent) mirror to the track the controlled device is on, without telling that device.
  Future<void> mirrorToLinearIndex(int index, Duration position) async {
    if (index < 0 || index >= _player.audioSources.length) return;
    await _player.seek(position, index: index);
  }

  Duration get playbackPosition => AppleTvAudioChannel.isSupported ? _tvPosition : _player.position;

  void onQueueServiceAvailable() {
    // Moved here because currentTrackMetadataProvider depends on queueService
    // If metadataProvider is sloooooow, this allows it to catch up
    GetIt.instance<ProviderContainer>().listen(currentTrackMetadataProvider, (previous, next) {
      // update media notification to reflect favorite state
      refreshPlaybackStateAndMediaNotification();

      if (FinampSettingsHelper.finampSettings.volumeNormalizationMode != VolumeNormalizationMode.albumBased &&
          FinampSettingsHelper.finampSettings.volumeNormalizationMode != VolumeNormalizationMode.hybrid) {
        return;
      }
      if (previous?.value?.parentNormalizationGain != next.value?.parentNormalizationGain) {
        _applyVolumeNormalization(mediaItem.valueOrNull);
      }
    });
  }

  /// Syncs the list of MediaItems (_queue) with the internal queue of the player.
  /// Called by onAddQueueItem and onUpdateQueue.
  /// DSF, DFF and SACD image tracks: a [DsdAudioSource] (PCM, DoP or DST re-wrap), or null to let the player
  /// open the file itself (mpv decodes DSD). Errors (DST without a decoder) are reported and fail the track.
  Future<AudioSource?> _dsdAudioSource(FinampQueueItem queueItem, Uri uri, Map<String, String>? headers) async {
    try {
      return await DsdAudioSource.create(
        uri: uri,
        headers: headers,
        queueItemId: queueItem.id,
        backend: HifiService.instance.backend,
        bitPerfect: HifiService.instance.bitPerfectActive,
        dsdMode: HifiService.instance.dsdMode,
        tag: queueItem,
      );
    } catch (e, stack) {
      final message = FriendlyError.report(
        _audioServiceBackgroundTaskLogger,
        "Opening DSD track '${queueItem.item.title}'",
        e,
        stack,
      );
      GlobalSnackbar.message((_) => message);
      rethrow;
    }
  }

  Future<AudioSource> _queueItemToAudioSource(FinampQueueItem queueItem) async {
    final extras = queueItem.item.extras!;
    final downloadedPath = extras["downloadedTrackPath"] as String?;
    final offline = extras["isOffline"] as bool? ?? false;
    final transcoding = extras["shouldTranscode"] as bool? ?? false;
    final dsdContainer = downloadedPath != null
        ? p.extension(downloadedPath).replaceFirst(".", "")
        : (transcoding ? null : queueItem.baseItem.container);
    if (isDsdContainer(dsdContainer) && (downloadedPath != null || !offline)) {
      final source = downloadedPath != null ? null : await _resolveStream(queueItem.item);
      final uri = downloadedPath != null ? Uri.file(downloadedPath) : source!.uri;
      final headers = source == null || source.headers.isEmpty ? null : source.headers;
      final dsd = await _dsdAudioSource(queueItem, uri, headers);
      if (dsd != null) return dsd;
      // mpv opens a file URI without its fragment.
      return AudioSource.uri(uri.removeFragment(), headers: headers, tag: queueItem);
    }
    if (queueItem.item.extras!["downloadedTrackPath"] == null) {
      // If downloadedTrack wasn't passed, we assume that the item is not
      // downloaded.

      // If offline, we throw an error so that we don't accidentally stream from
      // the internet. See the big comment in _trackUri() to see why this was
      // passed in extras.
      if (queueItem.item.extras!["isOffline"] as bool) {
        return Future.error("Offline mode enabled but downloaded track not found.");
      } else {
        final source = await _resolveStream(queueItem.item);
        final headers = source.headers.isEmpty ? null : source.headers;

        if (_isLiveQueueItem(queueItem)) {
          // A live stream never ends: no caching proxy, which would try to store it whole.
          return source.container == "hls"
              ? HlsAudioSource(source.uri, headers: headers, tag: queueItem)
              : AudioSource.uri(source.uri, headers: headers, tag: queueItem);
        }

        final transcoding = queueItem.item.extras!["shouldTranscode"] as bool;
        final isYouTube = queueItem.baseItemId.sourceId == YouTubeService.sourceId;
        final cache = GetIt.instance<StreamCacheService>();

        // Runs once per track in the queue, so keep it off the default level.
        _audioServiceBackgroundTaskLogger.finer(
          "_queueItemToAudioSource: '${queueItem.item.title}' transcoding=$transcoding "
          "container=${queueItem.baseItem.container}",
        );
        if (isYouTube && !source.isLocalFile) {
          try {
            final file = await cache.fileForId(queueItem.baseItemId.raw, source.container ?? "m4a");
            // Already fully cached: play the file directly, without the caching proxy in between.
            if (file.existsSync() && !File("${file.path}.part").existsSync() && file.lengthSync() > 0) {
              return AudioSource.file(file.path, tag: queueItem);
            }
            return LockCachingAudioSource(source.uri, cacheFile: file, headers: headers, tag: queueItem);
          } catch (e, stack) {
            _audioServiceBackgroundTaskLogger.warning(
              "Could not prepare '${queueItem.item.title}' for playback",
              e,
              stack,
            );
            return Future.error(e);
          }
        }

        if (cache.enabled && !transcoding && !source.isLocalFile) {
          try {
            final item = jellyfin_models.BaseItemDto.fromJson(
              queueItem.item.extras!["itemJson"] as Map<String, dynamic>,
            );
            final cacheFile = await cache.fileFor(item);
            if (cacheFile.existsSync() && !File("${cacheFile.path}.part").existsSync() && cacheFile.lengthSync() > 0) {
              return AudioSource.file(cacheFile.path, tag: queueItem);
            }
            return LockCachingAudioSource(
              source.uri,
              cacheFile: cacheFile,
              headers: headers,
              tag: queueItem,
              // AVFoundation seeks a FLAC by a bitrate estimate unless it can scan the whole file, which is only
              // safe on a finished download: load in the background (progress bar), then play from the cache.
              waitForFullDownload: item.container?.toLowerCase() == "flac",
            );
          } catch (e, stack) {
            _audioServiceBackgroundTaskLogger.warning(
              "Could not cache '${queueItem.item.title}'; streaming it",
              e,
              stack,
            );
          }
        }

        return AudioSource.uri(source.uri, headers: headers, tag: queueItem);
      }
    } else {
      // We have to deserialise this because Dart is stupid and can't handle
      // sending classes through isolates.
      final downloadedTrackPath = queueItem.item.extras!["downloadedTrackPath"] as String;

      // Path verification and stuff is done in AudioServiceHelper, so this path
      // should be valid.
      final downloadUri = Uri.file(downloadedTrackPath);
      return AudioSource.uri(downloadUri, tag: queueItem);
    }
  }

  Future<PlayableSource> _resolveStream(MediaItem mediaItem) async {
    final item = jellyfin_models.BaseItemDto.fromJson(mediaItem.extras!["itemJson"] as Map<String, dynamic>);
    final backend = GetIt.instance<BackendRegistry>().backendFor(item);
    return backend.resolveStream(
      item,
      transcode: mediaItem.extras!["shouldTranscode"] as bool,
      playSessionId: mediaItem.extras!["playSessionId"] as String?,
    );
  }

  @override
  @Deprecated("Don't use this method, we're using methods based on FinampQueueItem")
  Future<void> addQueueItem(MediaItem mediaItem) async {}
  @override
  @Deprecated("Don't use this method, we're using methods based on FinampQueueItem")
  Future<void> addQueueItems(List<MediaItem> mediaItems) async {}
  @override
  @Deprecated("Don't use this method, we're using methods based on FinampQueueItem")
  Future<void> insertQueueItem(int index, MediaItem mediaItem) async {}
  @override
  @Deprecated("Don't use this method, we're using methods based on FinampQueueItem")
  Future<void> updateQueue(List<MediaItem> queue) async {}
  @override
  @Deprecated("Don't use this method, we're using methods based on FinampQueueItem")
  Future<void> updateMediaItem(MediaItem mediaItem) async {}
  @override
  @Deprecated(
    "Don't use this method, we're using methods based on FinampQueueItem. This implementation is just for best-effort platform compatibility.",
  )
  Future<void> removeQueueItem(MediaItem mediaItem) async {
    final index = queue.valueOrNull?.indexOf(mediaItem);
    if (index != null) {
      return removeFinampQueueItemAt(index);
    }
  }

  @override
  @Deprecated(
    "Don't use this method, we're using methods based on FinampQueueItem. This implementation is just for best-effort platform compatibility.",
  )
  Future<void> removeQueueItemAt(int index) async {
    return removeFinampQueueItemAt(index);
  }

  @override
  @Deprecated(
    "Don't use this method, we're using methods based on FinampQueueItem. This implementation is just for best-effort platform compatibility.",
  )
  Future<void> setRating(Rating rating, [Map<String, dynamic>? extras]) async {
    jellyfin_models.BaseItemDto? currentItem;

    if (mediaItem.valueOrNull?.extras?["itemJson"] != null) {
      currentItem = jellyfin_models.BaseItemDto.fromJson(
        mediaItem.valueOrNull?.extras!["itemJson"] as Map<String, dynamic>,
      );
    } else {
      return;
    }
    bool isFavorite = currentItem.userData?.isFavorite ?? false;
    switch (rating.getRatingStyle()) {
      case RatingStyle.heart:
        if (rating.hasHeart() && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (!rating.hasHeart() && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      case RatingStyle.thumbUpDown:
        if (rating.isThumbUp() && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (!rating.isThumbUp() && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      case RatingStyle.percentage:
        final percentage = rating.getPercentRating();
        if (percentage > 0.5 && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (percentage < 0.5 && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      case RatingStyle.range3stars:
        final stars = rating.getStarRating();
        if (stars >= 1.5 && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (stars <= 0.5 && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      case RatingStyle.range4stars:
        final stars = rating.getStarRating();
        if (stars >= 2.0 && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (stars <= 1.0 && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      case RatingStyle.range5stars:
        final stars = rating.getStarRating();
        if (stars >= 3 && !isFavorite) {
          // add favorite
          await toggleFavoriteStatusOfCurrentTrack();
        } else if (stars <= 2.0 && isFavorite) {
          // remove favorite
          await toggleFavoriteStatusOfCurrentTrack();
        }
        break;
      default:
      // do nothing
    }
  }

  @override
  @Deprecated("Don't use this method yet, it has no implementation")
  Future<void> setCaptioningEnabled(bool enabled) async {}
}

double? getGainForCurrentPlayback(MediaItem currentTrack, jellyfin_models.BaseItemDto? item) {
  final baseItem =
      item ?? jellyfin_models.BaseItemDto.fromJson(currentTrack.extras?["itemJson"] as Map<String, dynamic>);

  double? effectiveGainChange;
  final providerContainer = GetIt.instance<ProviderContainer>();
  providerContainer.read(
    currentTrackMetadataProvider,
  ); // forces it even in background https://github.com/rrousselGit/riverpod/issues/2671

  switch (FinampSettingsHelper.finampSettings.volumeNormalizationMode) {
    case VolumeNormalizationMode.hybrid
        when GetIt.instance<QueueService>().getQueue().isCurrentlyPlayingTracksFromSameAlbum():
    case VolumeNormalizationMode.albumBased:
      // final parentNormalizationGain = providerContainer.read(currentTrackMetadataProvider).valueOrNull?.parentNormalizationGain;
      // includeLyrics is always true - fetch the metadataRequest directly.
      // Requires that provided arguments are the only fields of request,
      // along with `includeLyrics` always being true in currentTrackMetadataProvider
      // Otherwise, use code commented above
      final parentNormalizationGain = providerContainer.read(metadataProvider(baseItem)).value?.parentNormalizationGain;

      effectiveGainChange =
          parentNormalizationGain ??
          (currentTrack.extras?["contextNormalizationGain"] as double?) ??
          baseItem.normalizationGain;
      break;
    case VolumeNormalizationMode.hybrid:
    case VolumeNormalizationMode.trackBased:
      effectiveGainChange = baseItem.normalizationGain;
      break;
    case VolumeNormalizationMode.albumOnly:
      // only ever use context normalization gain, don't normalize tracks out of special contexts
      effectiveGainChange = currentTrack.extras?["contextNormalizationGain"] as double?;
      break;
  }
  return effectiveGainChange;
}

AudioServiceRepeatMode _audioServiceRepeatMode(LoopMode loopMode) {
  switch (loopMode) {
    case LoopMode.off:
      return AudioServiceRepeatMode.none;
    case LoopMode.one:
      return AudioServiceRepeatMode.one;
    case LoopMode.all:
      return AudioServiceRepeatMode.all;
  }
}

/// A transition out of the track at [fromIndex]: planned once the track nears its end, then run.
class _Transition {
  _Transition({required this.fromIndex, required this.plan, required this.userSpeed, this.planning = false});

  final int fromIndex;

  /// Null when the tracks should just follow each other.
  TransitionPlan? plan;

  /// The playback speed the user chose, to come back to after a time-stretched mix.
  final double userSpeed;

  /// The audio of both tracks is being analysed to refine [plan].
  bool planning;

  /// The tail is being loaded, then is loaded and positioned.
  bool preparing = false;
  bool ready = false;
  bool running = false;
  bool cancelled = false;
}
