import 'package:diapason/components/tv_now_playing_pill.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:flutter/material.dart';

/// A TV is read from the sofa and driven with a remote. The TV has screens of its own (see `screens/tv`); the pages
/// without a TV version (settings and the like) are laid out as if the screen were [layoutWidth] wide and scaled to
/// fit, so every text, icon and target grows with it. Apple TV reports 1920 points across and Android TV usually 960,
/// so the factor follows the screen.
class TvZoom {
  static const layoutWidth = 1200.0;

  /// 1 everywhere except on a TV.
  static double get current => DeviceFormFactorDetector.current.isTv ? screenWidth / layoutWidth : 1.0;

  /// The television's width in logical pixels.
  static double get screenWidth {
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    final width = view == null ? 0.0 : view.physicalSize.width / view.devicePixelRatio;
    return width > 0 ? width : 1920.0;
  }
}

/// Lays [child] out in a box [zoom] times smaller than the space it gets and scales it up to fill that space.
class ZoomBox extends StatelessWidget {
  const ZoomBox({super.key, required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (zoom == 1.0) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / zoom;
        final height = constraints.maxHeight / zoom;
        final media = MediaQuery.of(context);
        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: ClipRect(
            child: Transform.scale(
              scale: zoom,
              alignment: Alignment.topLeft,
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: width,
                maxWidth: width,
                minHeight: height,
                maxHeight: height,
                child: MediaQuery(
                  data: media.copyWith(
                    size: Size(width, height),
                    padding: media.padding / zoom,
                    viewPadding: media.viewPadding / zoom,
                    viewInsets: media.viewInsets / zoom,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// For the screens built for the TV from the start: it cancels the app-wide zoom and lays [child] out on a canvas
/// [referenceWidth] units wide, scaled to the television.
class TvNative extends StatelessWidget {
  const TvNative({super.key, required this.child, this.referenceWidth = 1920.0});

  final Widget child;
  final double referenceWidth;

  @override
  Widget build(BuildContext context) => TvPlayerPresence(
    counter: tvOwnChromeScreens,
    child: TvScope(
      child: ZoomBox(
        zoom: 1 / TvZoom.current,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Off a TV (tests, previews) the screens keep their natural size.
            final scale = DeviceFormFactorDetector.current.isTv ? constraints.maxWidth / referenceWidth : 1.0;
            final media = MediaQuery.of(context);
            return ZoomBox(
              zoom: scale,
              // Artwork is requested for the pixels it really covers once scaled.
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(devicePixelRatio: media.devicePixelRatio * scale),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Marks what is inside a TV screen, which highlights its own focus: the app-wide outline stays away.
class TvScope extends InheritedWidget {
  const TvScope({super.key, required super.child});

  @override
  bool updateShouldNotify(TvScope oldWidget) => false;
}
