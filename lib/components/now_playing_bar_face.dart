import 'package:flutter/material.dart';

/// The look of the phone's now playing bar, apart from what feeds it: the real bar fills it with the player, the setup
/// assistant's preview with its own music.
class NowPlayingBarFace extends StatelessWidget {
  const NowPlayingBarFace({
    super.key,
    required this.background,
    required this.textColor,
    required this.art,
    required this.playButton,
    required this.title,
    required this.artist,
    this.progress,
    this.showProgressBackdrop = false,
    this.time = const [],
    this.trailing = const [],
  });

  static const height = 70.0;

  final Color background;
  final Color textColor;
  final Widget art;

  /// Over the cover.
  final Widget playButton;

  /// The elapsed part of the bar, behind the text.
  final Widget? progress;
  final bool showProgressBackdrop;
  final Widget title;
  final String artist;

  /// After the artist: the times, or the live badge.
  final List<Widget> time;

  /// The buttons at the end.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: MediaQuery.widthOf(context),
      height: height,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: background,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
        ),
        child: Row(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                if (showProgressBackdrop) Positioned.fill(child: ColoredBox(color: background)),
                SizedBox.square(dimension: height, child: art),
                playButton,
              ],
            ),
            Expanded(
              child: Stack(
                children: [
                  if (progress != null) Positioned.fill(child: progress!),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Container(
                          height: height,
                          padding: const EdgeInsets.only(left: 12, right: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(height: 20, child: title),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      artist,
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w400,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  ...time,
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: trailing),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
