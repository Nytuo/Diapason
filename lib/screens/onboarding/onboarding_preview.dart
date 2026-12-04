import 'package:diapason/components/PlayerScreen/spectrum_visualizer.dart';
import 'package:diapason/components/PlayerScreen/waveform_seek_bar.dart';
import 'package:diapason/components/now_playing_bar_face.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/screens/desktop/desktop_player_bar_view.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/desktop/desktop_transport_controls.dart' show formatDuration;
import 'package:diapason/screens/onboarding/onboarding_music.dart';
import 'package:diapason/screens/onboarding/onboarding_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

const _logo = "assets/icon/icon_combined.png";

/// The real player bar of this device, playing the assistant's song and following the choices as they are made.
class ControlBarPreview extends StatelessWidget {
  const ControlBarPreview({super.key, required this.store, required this.music, required this.desktop});

  final OnboardingStore store;
  final OnboardingMusic music;
  final bool desktop;

  /// The width the desktop bar is laid out at, then scaled down into the assistant's column.
  static const _desktopWidth = 1180.0;

  @override
  Widget build(BuildContext context) {
    final spectrum = store.read(Prefs.spectrum);
    final style = store.read(Prefs.spectrumStyle);
    final bigCover = desktop && store.read(Prefs.bigCover);
    // The radial spectrum rings the cover on the player screen, so show a cover for it.
    final radial = spectrum && style == VisualizerStyle.radial;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          child: bigCover || radial
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Align(
                    alignment: bigCover ? Alignment.centerLeft : Alignment.center,
                    child: SizedBox.square(dimension: 150, child: _cover(radial)),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (desktop)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: _desktopWidth,
              child: _desktopBar(context, showArt: !bigCover),
            ),
          )
        else
          _phoneBar(context),
      ],
    );
  }

  Widget _cover(bool radial) {
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(_logo, fit: BoxFit.cover),
    );
    if (!radial) return image;
    return Stack(
      fit: StackFit.expand,
      children: [
        OnboardingSpectrum(
          music: music,
          style: VisualizerStyle.radial,
          placement: SpectrumPlacement.aroundCover,
          radialInner: 0.66,
        ),
        FractionallySizedBox(widthFactor: 0.64, heightFactor: 0.64, child: image),
      ],
    );
  }

  Widget _desktopBar(BuildContext context, {required bool showArt}) {
    final p = DesktopThemeScope.of(context);
    final l10n = context.l10n;
    return DesktopPlayerBarFrame(
      spectrum: store.read(Prefs.spectrum)
          ? OnboardingSpectrum(music: music, style: store.read(Prefs.spectrumStyle))
          : null,
      trackInfo: DesktopTrackInfoLayout(
        showArt: showArt,
        art: ClipRRect(
          borderRadius: BorderRadius.circular(DesktopMetrics.radiusArtSmall),
          child: Image.asset(_logo, fit: BoxFit.cover),
        ),
        title: OnboardingMusic.title,
        artist: OnboardingMusic.artist,
        extra: Text(
          OnboardingMusic.format,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: p.textTertiary, fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.5),
        ),
      ),
      transport: ListenableBuilder(
        listenable: music,
        builder: (context, _) => DesktopTransportRow(
          playing: music.playing,
          playSize: 32,
          iconSize: 26,
          onToggle: music.togglePlay,
          onPrevious: music.restart,
          onNext: music.restart,
          shuffle: IconButton(
            iconSize: 18,
            color: p.textSecondary,
            icon: const Icon(TablerIcons.arrows_shuffle),
            onPressed: () {},
          ),
          repeat: IconButton(iconSize: 18, color: p.accent, icon: const Icon(TablerIcons.repeat), onPressed: () {}),
        ),
      ),
      seek: OnboardingPosition(
        music: music,
        builder: (context, position) {
          final value = (position.inMilliseconds / music.duration.inMilliseconds).clamp(0.0, 1.0);
          final shape = music.shape;
          return DesktopSeekRow(
            elapsed: formatDuration(position),
            total: formatDuration(music.duration),
            track: store.read(Prefs.waveform) && shape != null
                ? WaveformSeekBar(
                    peaks: shape.peaks,
                    height: 28,
                    value: value,
                    activeColor: p.accent,
                    inactiveColor: p.textTertiary.withValues(alpha: 0.45),
                    onChangeEnd: music.seek,
                  )
                : SliderTheme(
                    data: desktopSeekSliderTheme(p),
                    child: Slider(value: value, onChanged: music.seek),
                  ),
          );
        },
      ),
      buttons: ListenableBuilder(
        listenable: music,
        builder: (context, _) => DesktopBarButtons(
          queue: DesktopQueueButton(upcoming: 12, open: false, onPressed: () {}),
          lyricsOpen: false,
          onToggleLyrics: () {},
          onMiniPlayer: () {},
          onOpenVisualizer: () {},
          onFullscreen: () {},
          connect: IconButton(
            iconSize: 18,
            tooltip: l10n.onbBarPreviewConnect,
            color: p.textSecondary,
            icon: const Icon(TablerIcons.devices),
            onPressed: () {},
          ),
          volume: music.muted ? 0 : music.volume,
          onVolume: music.setVolume,
        ),
      ),
    );
  }

  Widget _phoneBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = store.read(Prefs.barProgress);
    final background = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.75),
      Theme.brightnessOf(context) == Brightness.dark ? Colors.black : Colors.white,
    );
    final text = ThemeData.estimateBrightnessForColor(background) == Brightness.dark ? Colors.white : Colors.black;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (store.read(Prefs.spectrum))
          SizedBox(
            height: 70,
            child: OnboardingSpectrum(music: music, style: store.read(Prefs.spectrumStyle), heightFactor: 1),
          ),
        Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: ListenableBuilder(
            listenable: music,
            builder: (context, _) => OnboardingPosition(
              music: music,
              builder: (context, position) => NowPlayingBarFace(
                background: background,
                textColor: text,
                showProgressBackdrop: progress,
                art: Image.asset(_logo, fit: BoxFit.cover),
                playButton: IconButton(
                  tooltip: context.l10n.togglePlaybackButtonTooltip,
                  // Dimmed behind, to stand out on any cover.
                  style: IconButton.styleFrom(backgroundColor: Colors.black45, fixedSize: const Size.square(52)),
                  color: Colors.white,
                  icon: Icon(music.playing ? TablerIcons.player_pause : TablerIcons.player_play, size: 32),
                  onPressed: music.togglePlay,
                ),
                progress: !progress
                    ? null
                    : FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: (position.inMilliseconds / music.duration.inMilliseconds).clamp(0.0, 1.0),
                        child: ColoredBox(color: scheme.primary),
                      ),
                title: Text(
                  OnboardingMusic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: text, fontSize: 16, height: 1.2, fontWeight: FontWeight.w600),
                ),
                artist: OnboardingMusic.artist,
                time: [
                  Text(
                    "${formatDuration(position)} / ${formatDuration(music.duration)}",
                    style: TextStyle(color: text.withValues(alpha: 0.8), fontSize: 14),
                  ),
                ],
                trailing: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(TablerIcons.devices, color: text, size: 24),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Icon(TablerIcons.circle_plus, color: text, size: 28),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (store.read(Prefs.featureChips))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              OnboardingMusic.format,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
      ],
    );
  }
}
