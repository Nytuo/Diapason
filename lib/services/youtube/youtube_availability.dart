import 'dart:async';

import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/sidecar/sidecar_client.dart';
import 'package:diapason/services/youtube/local_ytdlp_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

enum YouTubeSource { none, local, sidecar }

class YouTubeStatus {
  const YouTubeStatus({
    this.source = YouTubeSource.none,
    this.localReady = false,
    this.sidecar = SidecarCapabilities.none,
    this.sidecarWanted = false,
  });

  final YouTubeSource source;
  final bool localReady;
  final SidecarCapabilities sidecar;

  final bool sidecarWanted;

  bool get available => source != YouTubeSource.none;

  List<String> get problems {
    if (available) return const [];
    final out = <String>[];
    if (LocalYtDlpService.supported) {
      out.add("yt-dlp isn't set up on this computer.");
    }
    if (sidecarWanted) {
      if (!sidecar.reachable) {
        out.add(sidecar.problem ?? "The sidecar can't be reached.");
      } else if (!sidecar.ytdlp) {
        out.add("Your sidecar is connected, but its YouTube feature is off (DIAPASON_YTDLP_ENABLED=true).");
      }
    } else if (!LocalYtDlpService.supported) {
      out.add("Connect a diapason-sidecar with YouTube support in Settings → Sidecar.");
    }
    return out;
  }
}

class YouTubeAvailability with WidgetsBindingObserver {
  static final _log = Logger("YouTubeAvailability");

  final ValueNotifier<YouTubeStatus> status = ValueNotifier(const YouTubeStatus());
  Timer? _timer;
  bool _started = false;

  SidecarClient get _sidecar => GetIt.instance<SidecarClient>();
  LocalYtDlpService get _local => GetIt.instance<LocalYtDlpService>();

  YouTubeSource get source => status.value.source;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _local.status.addListener(refresh);
    _local.config.addListener(refresh);
    // Skip the poll while the app is in the background; resuming already triggers a refresh.
    _timer = Timer.periodic(const Duration(minutes: 2), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) refresh();
    });
    await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  bool _refreshing = false;
  bool _again = false;

  Future<void> refresh() async {
    if (_refreshing) {
      _again = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _again = false;
        await _probe();
      } while (_again);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _probe() async {
    final settings = FinampSettingsHelper.finampSettings;
    final localReady = LocalYtDlpService.supported && _local.status.value.isReady;
    final wantSidecar = settings.sidecarYtProxy && _sidecar.isConfigured;

    var caps = SidecarCapabilities.none;
    if (wantSidecar) {
      caps = await _sidecar.capabilities();
    }
    final sidecarOk = wantSidecar && caps.reachable && caps.ytdlp;

    final preferSidecar = _local.config.value.preferSidecar;
    final source = switch ((localReady, sidecarOk)) {
      (true, true) => preferSidecar ? YouTubeSource.sidecar : YouTubeSource.local,
      (true, false) => YouTubeSource.local,
      (false, true) => YouTubeSource.sidecar,
      _ => YouTubeSource.none,
    };

    final next = YouTubeStatus(source: source, localReady: localReady, sidecar: caps, sidecarWanted: wantSidecar);
    final previous = status.value;
    if (previous.source != next.source || previous.sidecar.state != next.sidecar.state) {
      _log.info(
        "YouTube source: ${previous.source.name} -> ${next.source.name} "
        "(local=${next.localReady}, sidecar=${caps.state.name}, sidecarYtdlp=${caps.ytdlp})",
      );
    }
    // A fresh instance always notifies listeners (and rebuilds every watching provider), so only publish real changes.
    if (previous.source != next.source ||
        previous.localReady != next.localReady ||
        previous.sidecarWanted != next.sidecarWanted ||
        previous.sidecar.state != next.sidecar.state ||
        previous.sidecar.problem != next.sidecar.problem ||
        previous.sidecar.ytdlp != next.sidecar.ytdlp ||
        previous.sidecar.ytdlpVersion != next.sidecar.ytdlpVersion ||
        previous.sidecar.jsRuntime != next.sidecar.jsRuntime ||
        previous.sidecar.tagging != next.sidecar.tagging ||
        previous.sidecar.pairing != next.sidecar.pairing ||
        previous.sidecar.publicUrl != next.sidecar.publicUrl) {
      status.value = next;
    }
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}

class YouTubeStatusNotifier extends Notifier<YouTubeStatus> {
  @override
  YouTubeStatus build() {
    final availability = GetIt.instance<YouTubeAvailability>();
    void sync() => state = availability.status.value;
    availability.status.addListener(sync);
    ref.onDispose(() => availability.status.removeListener(sync));
    return availability.status.value;
  }
}

final youTubeStatusProvider = NotifierProvider<YouTubeStatusNotifier, YouTubeStatus>(YouTubeStatusNotifier.new);

final youTubeAvailableProvider = Provider<bool>((ref) => ref.watch(youTubeStatusProvider).available);

bool get isYouTubeAvailable => GetIt.instance<YouTubeAvailability>().status.value.available;
