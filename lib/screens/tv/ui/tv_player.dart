import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/screens/desktop/desktop_ambient_background.dart';
import 'package:diapason/screens/lyrics_screen.dart';
import 'package:diapason/screens/tv/ui/tv_actions.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/services/current_album_image_provider.dart';
import 'package:diapason/services/favorite_provider.dart';
import 'package:diapason/services/media_state_stream.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/progress_state_stream.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:diapason/services/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

enum _Panel { none, lyrics, queue }

/// Now playing, full screen: the cover and the controls, with the lyrics or the queue beside them when asked for.
class TvPlayer extends StatefulWidget {
  const TvPlayer({super.key});

  @override
  State<TvPlayer> createState() => _TvPlayerState();
}

class _TvPlayerState extends State<TvPlayer> {
  _Panel _panel = _Panel.none;

  void _toggle(_Panel panel) => setState(() => _panel = _panel == panel ? _Panel.none : panel);

  @override
  Widget build(BuildContext context) {
    final queueService = GetIt.instance<QueueService>();
    return PlayerScreenTheme(
      child: TvScreen(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const _Backdrop(),
            StreamBuilder<FinampQueueInfo?>(
              stream: queueService.getQueueStream(),
              initialData: queueService.getQueue(),
              builder: (context, snapshot) {
                final queue = snapshot.data;
                if (queue?.saveState == SavedQueueState.failed) {
                  return TvMessage(context.l10n.queueRetryMessage, onRetry: queueService.retryQueueLoad);
                }
                if (queue == null || queue.currentTrack == null || queue.saveState == SavedQueueState.loading) {
                  return const TvLoading();
                }
                final panel = _panel;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: TvStyle.marginY),
                  child: Row(
                    children: [
                      Expanded(
                        child: _NowPlaying(queue: queue, panel: panel, onToggle: _toggle),
                      ),
                      if (panel != _Panel.none) ...[
                        const SizedBox(width: 28),
                        SizedBox(width: 400, child: panel == _Panel.lyrics ? const LyricsView() : _Queue(queue: queue)),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Backdrop extends ConsumerWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(currentAlbumImageProvider).image;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DesktopBlurredCover(
            image: image,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 900),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: 0.6)),
        ],
      ),
    );
  }
}

class _NowPlaying extends ConsumerWidget {
  const _NowPlaying({required this.queue, required this.panel, required this.onToggle});

  final FinampQueueInfo queue;
  final _Panel panel;
  final ValueChanged<_Panel> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = queue.currentTrack!;
    final track = current.baseItem;
    final compact = panel != _Panel.none;
    final audioHandler = GetIt.instance<MusicPlayerBackgroundTask>();
    final queueService = GetIt.instance<QueueService>();
    final favorite = ref.watch(isFavoriteProvider(track));

    final cover = AspectRatio(
      aspectRatio: 1,
      child: AlbumImage(imageListenable: currentAlbumImageProvider, borderRadius: BorderRadius.circular(14)),
    );

    final texts = Column(
      crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          current.item.title,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TvStyle.title.copyWith(fontSize: compact ? 20 : 30),
        ),
        const SizedBox(height: 4),
        Text(
          [current.item.artist, current.item.album].where((s) => s != null && s.isNotEmpty).join("  ·  "),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TvStyle.body.copyWith(color: TvStyle.textDim, fontSize: compact ? 13 : 16),
        ),
      ],
    );

    final transport = StreamBuilder<MediaState>(
      stream: mediaStateStream,
      initialData: MediaState(
        audioHandler.mediaItem.valueOrNull,
        audioHandler.playbackState.value,
        audioHandler.fadeState.value,
      ),
      builder: (context, snapshot) {
        final playing = snapshot.data!.playbackState.playing;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 14,
          children: [
            StreamBuilder<FinampPlaybackOrder>(
              stream: queueService.getPlaybackOrderStream(),
              builder: (context, order) => TvButton(
                icon: TablerIcons.arrows_shuffle,
                label: l10n.shuffleButtonLabel,
                iconOnly: true,
                selected: order.data == FinampPlaybackOrder.shuffled,
                onPressed: queueService.togglePlaybackOrder,
              ),
            ),
            TvButton(
              icon: TablerIcons.player_skip_back_filled,
              label: l10n.uiPrevious,
              iconOnly: true,
              size: 48,
              onPressed: () => unawaited(audioHandler.skipToPrevious()),
            ),
            TvButton(
              icon: playing ? TablerIcons.player_pause_filled : TablerIcons.player_play_filled,
              label: l10n.togglePlaybackButtonTooltip,
              iconOnly: true,
              autofocus: true,
              size: 60,
              onPressed: () => unawaited(audioHandler.togglePlayback()),
            ),
            TvButton(
              icon: TablerIcons.player_skip_forward_filled,
              label: l10n.uiNext,
              iconOnly: true,
              size: 48,
              onPressed: () => unawaited(audioHandler.skipToNext()),
            ),
            StreamBuilder<FinampLoopMode>(
              stream: queueService.getLoopModeStream(),
              builder: (context, mode) => TvButton(
                icon: mode.data == FinampLoopMode.one ? TablerIcons.repeat_once : TablerIcons.repeat,
                label: l10n.tvRepeat,
                iconOnly: true,
                selected: mode.data != null && mode.data != FinampLoopMode.none,
                onPressed: queueService.toggleLoopMode,
              ),
            ),
          ],
        );
      },
    );

    final extras = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 10,
      children: [
        TvButton(
          icon: favorite ? TablerIcons.heart_filled : TablerIcons.heart,
          label: l10n.favorite,
          iconOnly: true,
          selected: favorite,
          size: 36,
          onPressed: () => ref.read(isFavoriteProvider(track).notifier).toggleFavorite(),
        ),
        TvButton(
          icon: TablerIcons.microphone_2,
          label: l10n.lyricsScreenButtonTitle,
          iconOnly: compact,
          selected: panel == _Panel.lyrics,
          size: 36,
          onPressed: () => onToggle(_Panel.lyrics),
        ),
        TvButton(
          icon: TablerIcons.playlist,
          label: l10n.queue,
          iconOnly: compact,
          selected: panel == _Panel.queue,
          size: 36,
          onPressed: () => onToggle(_Panel.queue),
        ),
        TvButton(
          icon: TablerIcons.dots,
          label: l10n.menuButtonLabel,
          iconOnly: true,
          size: 36,
          onPressed: () => tvMenu(context, track),
        ),
      ],
    );

    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const _SeekBar(), const SizedBox(height: 10), transport, const SizedBox(height: 14), extras],
    );

    // One layout for both, so opening a panel leaves the focus on the button that opened it.
    return Flex(
      direction: compact ? Axis.vertical : Axis.horizontal,
      children: [
        Flexible(
          flex: compact ? 1 : 2,
          child: Center(child: cover),
        ),
        SizedBox(width: compact ? 0 : 36, height: compact ? 12 : 0),
        Flexible(
          flex: compact ? 0 : 3,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [texts, const SizedBox(height: 14), controls],
          ),
        ),
      ],
    );
  }
}

/// Where the track has got to. With the focus on it, Left and Right skip back and forth.
class _SeekBar extends StatelessWidget {
  const _SeekBar();

  static const step = Duration(seconds: 10);

  @override
  Widget build(BuildContext context) {
    final audioHandler = GetIt.instance<MusicPlayerBackgroundTask>();
    final accent = Theme.of(context).colorScheme.primary;
    return StreamBuilder<ProgressState>(
      stream: progressStateStream,
      initialData: progressState,
      builder: (context, snapshot) {
        final MediaItem? item = snapshot.data?.mediaItem;
        final length = item?.duration ?? Duration.zero;
        // A live stream has no length and nothing to seek through.
        if (length <= Duration.zero) return const SizedBox(height: 34);
        final position = snapshot.data!.position;
        final done = (position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);

        void seekBy(Duration by) {
          final target = position + by;
          unawaited(
            audioHandler.seek(
              target < Duration.zero
                  ? Duration.zero
                  : target > length
                  ? length
                  : target,
            ),
          );
        }

        return Focus(
          onKeyEvent: (node, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              seekBy(-step);
            } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              seekBy(step);
            } else {
              return KeyEventResult.ignored;
            }
            return KeyEventResult.handled;
          },
          child: Builder(
            builder: (context) {
              final focused = Focus.of(context).hasPrimaryFocus;
              final thickness = focused ? 8.0 : 4.0;
              return SizedBox(
                height: 34,
                child: Row(
                  children: [
                    Text(tvDuration(position), style: TvStyle.caption),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final x = constraints.maxWidth * done;
                          return SizedBox(
                            height: 18,
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.centerLeft,
                              children: [
                                Container(
                                  height: thickness,
                                  decoration: BoxDecoration(
                                    color: Colors.white24,
                                    borderRadius: BorderRadius.circular(thickness),
                                  ),
                                ),
                                Container(
                                  width: x,
                                  height: thickness,
                                  decoration: BoxDecoration(
                                    color: focused ? TvStyle.surfaceFocused : accent,
                                    borderRadius: BorderRadius.circular(thickness),
                                  ),
                                ),
                                if (focused)
                                  Positioned(
                                    left: x - 9,
                                    child: const CircleAvatar(radius: 9, backgroundColor: TvStyle.surfaceFocused),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(tvDuration(length), style: TvStyle.caption),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// What played, what is playing and what comes next; a press jumps there.
class _Queue extends StatelessWidget {
  const _Queue({required this.queue});

  final FinampQueueInfo queue;

  static const _history = 3;

  @override
  Widget build(BuildContext context) {
    final queueService = GetIt.instance<QueueService>();
    final previous = queue.previousTracks.length > _history
        ? queue.previousTracks.sublist(queue.previousTracks.length - _history)
        : queue.previousTracks;
    final entries = [...previous, queue.currentTrack!, ...queue.nextUp, ...queue.queue];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 10, bottom: 8),
          child: Text(context.l10n.queue, style: TvStyle.heading),
        ),
        Expanded(
          child: ListView.builder(
            scrollCacheExtent: const ScrollCacheExtent.pixels(300),
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final entry = entries[i];
              final offset = i - previous.length;
              final track = entry.baseItem;
              return TvTrackRow(
                key: ValueKey(entry.id),
                track: track,
                playing: offset == 0,
                onPressed: () => unawaited(queueService.skipByOffset(offset)),
                onLongPress: () => tvMenu(context, track),
              );
            },
          ),
        ),
      ],
    );
  }
}
