/// The look of the desktop player bar, apart from what feeds it: the real bar fills these with the player, the setup
/// assistant's preview with its own music.
library;

import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/desktop/desktop_kit.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// The panel: a spectrum behind, then the track, the transport over the seek bar, and the buttons.
class DesktopPlayerBarFrame extends StatelessWidget {
  const DesktopPlayerBarFrame({
    super.key,
    required this.trackInfo,
    required this.transport,
    required this.seek,
    required this.buttons,
    this.spectrum,
  });

  final Widget? spectrum;
  final Widget trackInfo;
  final Widget transport;
  final Widget seek;
  final Widget buttons;

  /// The spectrum and the content; either side may be driven on its own.
  static Widget panel(DesktopPalette p, {Widget? spectrum, required Widget content}) {
    return DesktopPanel(
      chrome: true,
      radius: DesktopMetrics.radiusPlayer,
      height: DesktopMetrics.playerBarHeight,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (!p.reduceEffects && spectrum != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 260,
              child: IgnorePointer(
                child: Opacity(opacity: 0.6, child: RepaintBoundary(child: spectrum)),
              ),
            ),
          content,
        ],
      ),
    );
  }

  static Widget row({
    required Widget trackInfo,
    required Widget transport,
    required Widget seek,
    required Widget buttons,
  }) {
    return Row(
      children: [
        Expanded(child: trackInfo),
        Expanded(
          flex: 2,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [transport, const SizedBox(height: 4), seek],
          ),
        ),
        Expanded(
          // Scales down on narrow windows rather than overflowing.
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: buttons),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => panel(
    DesktopThemeScope.of(context),
    spectrum: spectrum,
    content: row(trackInfo: trackInfo, transport: transport, seek: seek, buttons: buttons),
  );
}

/// Cover, title, artist and one more line.
class DesktopTrackInfoLayout extends StatelessWidget {
  const DesktopTrackInfoLayout({
    super.key,
    required this.art,
    required this.title,
    required this.artist,
    required this.extra,
    this.showArt = true,
    this.onArtTap,
    this.onTitleTap,
    this.onArtistTap,
  });

  final bool showArt;
  final Widget art;
  final VoidCallback? onArtTap;
  final String title;
  final String artist;
  final Widget extra;
  final VoidCallback? onTitleTap;
  final VoidCallback? onArtistTap;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    Widget line(String text, TextStyle style, VoidCallback? onTap) {
      final label = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
      if (onTap == null) return label;
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: label),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 16),
      child: Row(
        children: [
          AnimatedSize(
            duration: p.motion(const Duration(milliseconds: 220)),
            curve: Curves.easeOutCubic,
            child: showArt
                ? Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: MouseRegion(
                      cursor: onArtTap == null ? MouseCursor.defer : SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: onArtTap,
                        child: SizedBox(width: 68, height: 68, child: art),
                      ),
                    ),
                  )
                : const SizedBox(height: 68),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(title, p.body.copyWith(fontSize: 14, fontWeight: FontWeight.w700), onTitleTap),
                const SizedBox(height: 2),
                line(artist, p.caption.copyWith(fontSize: 12.5), onArtistTap),
                const SizedBox(height: 2),
                extra,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Previous, play or pause, next, with room for the shuffle and repeat buttons around them.
class DesktopTransportRow extends StatelessWidget {
  const DesktopTransportRow({
    super.key,
    required this.playing,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    this.playSize = 26,
    this.iconSize = 22,
    this.shuffle,
    this.repeat,
  });

  final bool playing;
  final VoidCallback onToggle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final double playSize;
  final double iconSize;
  final Widget? shuffle;
  final Widget? repeat;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ?shuffle,
        IconButton(
          iconSize: iconSize,
          color: p.textPrimary,
          tooltip: context.l10n.uiPrevious,
          icon: const Icon(TablerIcons.player_skip_back),
          onPressed: onPrevious,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Tooltip(
            message: "Play/Pause",
            child: SizedBox(
              width: playSize + 20,
              height: playSize + 20,
              child: Material(
                borderRadius: BorderRadius.circular(14),
                color: p.accent.withValues(alpha: 0.15),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onToggle,
                  child: Icon(
                    playing ? TablerIcons.player_pause : TablerIcons.player_play,
                    size: playSize,
                    color: p.accent,
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          iconSize: iconSize,
          color: p.textPrimary,
          tooltip: context.l10n.uiNext,
          icon: const Icon(TablerIcons.player_skip_forward),
          onPressed: onNext,
        ),
        ?repeat,
      ],
    );
  }
}

/// The plain seek slider's look.
SliderThemeData desktopSeekSliderTheme(DesktopPalette p, {SliderTrackShape? trackShape}) => SliderThemeData(
  trackHeight: 4,
  trackShape: trackShape,
  activeTrackColor: p.accent,
  inactiveTrackColor: p.surface,
  secondaryActiveTrackColor: p.accent.withValues(alpha: 0.28),
  thumbColor: p.accent,
  overlayShape: SliderComponentShape.noOverlay,
  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
);

/// Elapsed time, the track, total time.
class DesktopSeekRow extends StatelessWidget {
  const DesktopSeekRow({
    super.key,
    required this.elapsed,
    required this.total,
    required this.track,
    this.hours = false,
  });

  final String elapsed;
  final String total;
  final Widget track;

  /// Gives the times the room a track of an hour or more needs.
  final bool hours;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    // Fixed-width, tabular-figure time labels so a digit changing width in a proportional font (e.g. "1" vs "8")
    // doesn't nudge the whole bar every second.
    final width = hours ? 60.0 : 34.0;
    final style = TextStyle(color: p.textTertiary, fontSize: 11, fontFeatures: const [FontFeature.tabularFigures()]);
    return Row(
      children: [
        const SizedBox(width: 8),
        SizedBox(
          width: width,
          child: Text(elapsed, style: style),
        ),
        Expanded(child: track),
        SizedBox(
          width: width,
          child: Text(total, textAlign: TextAlign.right, style: style),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

/// The queue button, badged with what is coming up.
class DesktopQueueButton extends StatelessWidget {
  const DesktopQueueButton({super.key, required this.upcoming, required this.open, required this.onPressed});

  final int upcoming;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return IconButton(
      iconSize: 18,
      tooltip: context.l10n.uiQueue,
      color: open ? p.accent : p.textSecondary,
      icon: Badge.count(
        count: upcoming,
        isLabelVisible: upcoming > 0,
        backgroundColor: p.surfaceHover,
        textColor: p.textSecondary,
        offset: const Offset(10, -8),
        child: const Icon(TablerIcons.list_numbers),
      ),
      onPressed: onPressed,
    );
  }
}

/// The right end of the bar: the panels and views, then the volume.
class DesktopBarButtons extends StatelessWidget {
  const DesktopBarButtons({
    super.key,
    required this.queue,
    required this.lyricsOpen,
    required this.onToggleLyrics,
    required this.onMiniPlayer,
    required this.onFullscreen,
    required this.connect,
    required this.volume,
    required this.onVolume,
    this.onOpenVisualizer,
  });

  final Widget queue;
  final bool lyricsOpen;
  final VoidCallback onToggleLyrics;
  final VoidCallback onMiniPlayer;
  final VoidCallback onFullscreen;
  final VoidCallback? onOpenVisualizer;
  final Widget connect;
  final double volume;
  final ValueChanged<double> onVolume;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    Widget button(IconData icon, String tooltip, VoidCallback onPressed, [Color? color]) => IconButton(
      iconSize: 18,
      tooltip: tooltip,
      color: color ?? p.textSecondary,
      icon: Icon(icon),
      onPressed: onPressed,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          queue,
          button(TablerIcons.microphone_2, context.l10n.uiLyrics, onToggleLyrics, lyricsOpen ? p.accent : null),
          button(TablerIcons.picture_in_picture, context.l10n.uiMiniPlayer, onMiniPlayer),
          if (onOpenVisualizer != null)
            button(TablerIcons.sparkles, context.l10n.visualAnimatedOpen, onOpenVisualizer!),
          button(TablerIcons.arrows_maximize, context.l10n.uiFullscreenPlayer, onFullscreen),
          connect,
          const SizedBox(width: 4),
          Icon(TablerIcons.volume, size: 18, color: p.textSecondary),
          SizedBox(
            width: 100,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 4,
                activeTrackColor: p.accent,
                inactiveTrackColor: p.surface,
                thumbColor: p.accent,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(value: volume, onChanged: onVolume),
            ),
          ),
        ],
      ),
    );
  }
}
