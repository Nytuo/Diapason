import 'package:diapason/extensions/localizations.dart';
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/components/PlayerScreen/progress_slider.dart';
import 'package:diapason/components/PlayerScreen/spectrum_visualizer.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/screens/desktop/desktop_item_menu.dart';
import 'package:diapason/screens/desktop/desktop_player_bar_view.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/desktop/desktop_track_info.dart';
import 'package:diapason/screens/desktop/desktop_transport_controls.dart';
import 'package:diapason/components/connect_devices.dart';
import 'package:diapason/services/connect/remote_playback.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/current_album_image_provider.dart';
import 'package:diapason/services/media_state_stream.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

class DesktopPlayerBar extends ConsumerStatefulWidget {
  const DesktopPlayerBar({
    super.key,
    required this.queueOpen,
    required this.onToggleQueue,
    required this.lyricsOpen,
    required this.onToggleLyrics,
    required this.onMiniPlayer,
    required this.onFullscreen,
    required this.onOpenLibraryItem,
    this.onOpenVisualizer,
  });

  final bool queueOpen;
  final VoidCallback onToggleQueue;

  final bool lyricsOpen;
  final VoidCallback onToggleLyrics;
  final VoidCallback onMiniPlayer;
  final VoidCallback onFullscreen;

  /// Opens the animated visual page; null hides the button.
  final VoidCallback? onOpenVisualizer;

  /// Opens an already-resolved album or artist as a detail page in the main
  /// content area.
  final void Function(BaseItemDto item, {required bool isArtist}) onOpenLibraryItem;

  @override
  ConsumerState<DesktopPlayerBar> createState() => _DesktopPlayerBarState();
}

class _DesktopPlayerBarState extends ConsumerState<DesktopPlayerBar> {
  final _audioHandler = GetIt.instance<MusicPlayerBackgroundTask>();
  double _volume = FinampSettingsHelper.finampSettings.currentVolume.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    // Right-click anywhere on the bar (art, title, empty space) opens the playing track's menu.
    return GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTap: _openTrackMenu, child: _panel(p));
  }

  void _openTrackMenu() {
    final track = _baseItemOf(_audioHandler.mediaItem.valueOrNull);
    if (track != null) unawaited(showDesktopNowPlayingMenu(context, track));
  }

  Widget _panel(DesktopPalette p) {
    return DesktopPlayerBarFrame.panel(
      p,
      spectrum: const SpectrumVisualizer(placement: SpectrumPlacement.strip),
      // While Diapason Connect plays on another device, this same bar shows that device: the queue and
      // player state mirror it and every control is sent there (see RemotePlayback).
      content: _content(p),
    );
  }

  Widget _content(DesktopPalette p) {
    return StreamBuilder<MediaState>(
      stream: mediaStateStream,
      initialData: MediaState(
        _audioHandler.mediaItem.valueOrNull,
        _audioHandler.playbackState.value,
        _audioHandler.fadeState.value,
      ),
      builder: (context, snapshot) {
        final state = snapshot.data!;
        final item = state.mediaItem;
        return DesktopPlayerBarFrame.row(
          trackInfo: _trackInfo(context, p, item),
          transport: DesktopTransportControls(playing: state.playbackState.playing, playSize: 32, iconSize: 26),
          seek: DesktopSeekBar(duration: item?.duration ?? Duration.zero, chapters: chaptersFromMediaItem(item)),
          buttons: _rightControls(context, p),
        );
      },
    );
  }

  Widget _trackInfo(BuildContext context, DesktopPalette p, MediaItem? item) {
    final base = _baseItemOf(item);
    final artistId = _firstArtistId(base);
    final albumId = base?.albumId;
    // The big cover in the sidebar already shows the art.
    final bigCover = ref.watch(finampSettingsProvider.desktopBigCoverArt) && item != null;
    return DesktopTrackInfoLayout(
      showArt: !bigCover,
      art: item == null
          ? Container(
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(6)),
              child: Icon(TablerIcons.disc, color: p.textTertiary),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(DesktopMetrics.radiusArtSmall),
              child: AlbumImage(imageListenable: currentAlbumImageProvider),
            ),
      // Fullscreen has its own button; tapping the art toggles the big sidebar cover.
      onArtTap: item == null
          ? null
          : () => FinampSetters.setDesktopBigCoverArt(!ref.read(finampSettingsProvider.desktopBigCoverArt)),
      title: item?.title ?? context.l10n.uiNoTrackPlaying,
      artist: item?.artist ?? "—",
      onTitleTap: albumId == null ? null : () => _openResolved(albumId, isArtist: false),
      onArtistTap: artistId == null ? null : () => _openResolved(artistId, isArtist: true),
      extra: ConnectTargetBuilder(
        builder: (context, device) => device == null
            ? const DesktopTrackInfoLine()
            : const ConnectPlayingOnBanner(padding: EdgeInsets.only(top: 2)),
      ),
    );
  }

  BaseItemDto? _baseItemOf(MediaItem? item) {
    final json = item?.extras?["itemJson"];
    if (json is! Map) return null;
    try {
      return BaseItemDto.fromJson(json.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  BaseItemId? _firstArtistId(BaseItemDto? base) {
    if (base == null) return null;
    if (base.artistItems?.isNotEmpty ?? false) return base.artistItems!.first.id;
    if (base.albumArtists?.isNotEmpty ?? false) return base.albumArtists!.first.id;
    return null;
  }

  Future<void> _openResolved(BaseItemId id, {required bool isArtist}) async {
    try {
      final resolved = await GetIt.instance<AggregateBackend>().getItemById(id);
      if (resolved != null && mounted) {
        widget.onOpenLibraryItem(resolved, isArtist: isArtist);
      }
    } catch (e) {
      GlobalSnackbar.error(e);
    }
  }

  Widget _queueButton() {
    final queueService = GetIt.instance<QueueService>();
    return StreamBuilder(
      stream: queueService.getQueueStream(),
      builder: (context, _) {
        final queue = queueService.getQueue();
        return DesktopQueueButton(
          upcoming: queue.nextUp.length + queue.queue.length,
          open: widget.queueOpen,
          onPressed: widget.onToggleQueue,
        );
      },
    );
  }

  Widget _rightControls(BuildContext context, DesktopPalette p) {
    return DesktopBarButtons(
      queue: _queueButton(),
      lyricsOpen: widget.lyricsOpen,
      onToggleLyrics: widget.onToggleLyrics,
      onMiniPlayer: widget.onMiniPlayer,
      onOpenVisualizer: widget.onOpenVisualizer,
      onFullscreen: widget.onFullscreen,
      connect: ConnectDeviceButton(size: 18, color: p.textSecondary, activeColor: p.accent),
      // The controlled device's volume while playing on another device.
      volume: (RemotePlayback.current?.active ?? false) ? RemotePlayback.current!.volume.clamp(0.0, 1.0) : _volume,
      onVolume: (v) {
        setState(() => _volume = v);
        _audioHandler.setVolume(v);
      },
    );
  }
}
