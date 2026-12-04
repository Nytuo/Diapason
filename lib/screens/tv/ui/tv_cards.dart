import 'package:diapason/models/finamp_models.dart';
import 'package:flutter/rendering.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

String tvSubtitle(BaseItemDto item) => switch (BaseItemDtoType.fromItem(item)) {
  BaseItemDtoType.artist || BaseItemDtoType.genre || BaseItemDtoType.playlist => "",
  BaseItemDtoType.track => item.artists?.join(", ") ?? item.albumArtist ?? "",
  _ => item.albumArtist ?? item.artists?.join(", ") ?? "",
};

String tvDuration(Duration? d) {
  if (d == null) return "";
  final seconds = (d.inSeconds % 60).toString().padLeft(2, "0");
  if (d.inHours == 0) return "${d.inMinutes}:$seconds";
  return "${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, "0")}:$seconds";
}

/// A cover with its name underneath; artists are round.
class TvItemCard extends StatelessWidget {
  const TvItemCard({
    super.key,
    required this.item,
    required this.onPressed,
    this.onLongPress,
    this.autofocus = false,
    this.width = 128,
    this.title,
  });

  /// The height a card of [width] takes, text and breathing room for the lift included.
  static double heightFor(double width) => width + 48;

  final BaseItemDto item;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final double width;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final round = BaseItemDtoType.fromItem(item) == BaseItemDtoType.artist;
    final radius = round ? width / 2 : TvStyle.radius;
    final subtitle = tvSubtitle(item);
    return SizedBox(
      width: width,
      child: TvPressable(
        autofocus: autofocus,
        onPressed: onPressed,
        onLongPress: onLongPress,
        builder: (context, focused) => Column(
          crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TvFocusFrame(
              focused: focused,
              radius: radius,
              child: SizedBox.square(
                dimension: width,
                child: ColoredBox(
                  color: Colors.transparent,
                  child: AlbumImage(item: item, borderRadius: BorderRadius.circular(radius)),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              title ?? item.name ?? "",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TvStyle.body.copyWith(fontSize: 13, color: focused ? TvStyle.text : TvStyle.textDim),
            ),
            if (subtitle.isNotEmpty)
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvStyle.caption),
          ],
        ),
      ),
    );
  }
}

/// A track as a full-width line, filled while focused.
class TvTrackRow extends StatelessWidget {
  const TvTrackRow({
    super.key,
    required this.track,
    required this.onPressed,
    this.onLongPress,
    this.number,
    this.autofocus = false,
    this.playing = false,
    this.focusNode,
  });

  static const height = 52.0;

  final BaseItemDto track;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;

  /// Shown in place of the artwork, as albums do.
  final int? number;
  final bool autofocus;
  final bool playing;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return TvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onLongPress,
      builder: (context, focused) {
        final color = focused ? TvStyle.onFocused : TvStyle.text;
        final dim = color.withValues(alpha: 0.65);
        return Container(
          height: height,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: focused ? TvStyle.surfaceFocused : Colors.transparent,
            borderRadius: BorderRadius.circular(TvStyle.radius),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: playing
                    ? Icon(TablerIcons.volume, size: 18, color: focused ? color : accent)
                    : number == null
                    ? AlbumImage(item: track, borderRadius: BorderRadius.circular(5))
                    : Text(
                        "$number",
                        textAlign: TextAlign.center,
                        style: TvStyle.body.copyWith(color: dim),
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name ?? "",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TvStyle.body.copyWith(color: playing && !focused ? accent : color),
                    ),
                    Text(
                      tvSubtitle(track),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TvStyle.caption.copyWith(color: dim),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(tvDuration(track.runTimeTicksDuration()), style: TvStyle.caption.copyWith(color: dim)),
            ],
          ),
        );
      },
    );
  }
}

/// A round-ended button: an icon, with a [label] beside it unless there is only room for the icon.
class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.iconOnly = false,
    this.autofocus = false,
    this.selected = false,
    this.size = 40,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool iconOnly;
  final bool autofocus;

  /// Switched on, such as shuffle or a chosen filter.
  final bool selected;
  final double size;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onPressed: onPressed,
      label: iconOnly ? label : null,
      builder: (context, focused) {
        final color = focused
            ? TvStyle.onFocused
            : selected
            ? scheme.onPrimaryContainer
            : TvStyle.text;
        return AnimatedScale(
          scale: focused ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            height: size,
            width: iconOnly ? size : null,
            padding: iconOnly ? null : const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: focused
                  ? TvStyle.surfaceFocused
                  : selected
                  ? scheme.primaryContainer
                  : TvStyle.surface,
              borderRadius: BorderRadius.circular(size / 2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: size * 0.45, color: color),
                if (!iconOnly) ...[const SizedBox(width: 8), Text(label, style: TvStyle.body.copyWith(color: color))],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A title above a strip of cards scrolling sideways.
class TvShelf extends StatelessWidget {
  const TvShelf({super.key, required this.title, required this.children, this.height, this.itemWidth = 128});

  final String title;
  final List<Widget> children;
  final double? height;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TvHeading(title),
        SizedBox(
          // Room for the card plus the list's own padding, which lets the focused one grow.
          height: height ?? TvItemCard.heightFor(itemWidth) + 10,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: 5),
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(width: 18),
            itemBuilder: (_, index) => Align(alignment: Alignment.topLeft, child: children[index]),
          ),
        ),
      ],
    );
  }
}

class TvHeading extends StatelessWidget {
  const TvHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 16, TvStyle.marginX, 6),
    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvStyle.heading),
  );
}

/// One of the parts of a page, named along its top.
class TvTab extends StatelessWidget {
  const TvTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.autofocus = false,
  });

  final bool autofocus;

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: TvPressable(
        autofocus: autofocus,
        onPressed: onPressed,
        centerOnFocus: false,
        builder: (context, focused) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: focused ? TvStyle.surfaceFocused : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TvStyle.title.copyWith(
                  fontSize: 22,
                  color: focused
                      ? TvStyle.onFocused
                      : selected
                      ? TvStyle.text
                      : TvStyle.textDim,
                ),
              ),
              const SizedBox(height: 3),
              Container(width: 24, height: 3, color: selected ? accent : Colors.transparent),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a page says when it has nothing to show, with a way to try again.
class TvMessage extends StatelessWidget {
  const TvMessage(this.text, {super.key, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TvStyle.body.copyWith(color: TvStyle.textDim),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            TvButton(icon: TablerIcons.refresh, label: context.l10n.retry, onPressed: onRetry!, autofocus: true),
          ],
        ],
      ),
    ),
  );
}

class TvLoading extends StatelessWidget {
  const TvLoading({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
  );
}
