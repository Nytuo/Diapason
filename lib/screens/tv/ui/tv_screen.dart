import 'package:diapason/utils/tv_zoom.dart';
import 'package:flutter/material.dart';

/// The colours and measures of the TV screens, which are all drawn on a [TvScreen.width] wide canvas.
class TvStyle {
  static const background = Color(0xFF0B0C10);
  static const surface = Color(0x14FFFFFF);
  static const surfaceFocused = Color(0xFFF2F2F5);
  static const onFocused = Color(0xFF111216);
  static const text = Color(0xFFF2F2F5);
  static const textDim = Color(0xA6F2F2F5);

  /// Kept clear at the edges, where some televisions cut the picture off.
  static const marginX = 40.0;
  static const marginY = 28.0;

  static const radius = 10.0;

  static const title = TextStyle(color: text, fontSize: 28, fontWeight: FontWeight.w700, height: 1.15);
  static const heading = TextStyle(color: text, fontSize: 17, fontWeight: FontWeight.w700);
  static const body = TextStyle(color: text, fontSize: 14, fontWeight: FontWeight.w500);
  static const caption = TextStyle(color: textDim, fontSize: 12);

  static ThemeData theme(ThemeData app) {
    final scheme = ColorScheme.fromSeed(seedColor: app.colorScheme.primary, brightness: Brightness.dark);
    return ThemeData(
      brightness: Brightness.dark,
      colorScheme: scheme.copyWith(surface: background),
      scaffoldBackgroundColor: background,
    );
  }
}

/// The frame of every screen made for the TV. It is laid out on a canvas [width] units wide whatever the television
/// reports (Apple TV says 1920 points, Android TV usually 960), always dark, with its own focus highlights.
class TvScreen extends StatelessWidget {
  const TvScreen({super.key, required this.child});

  static const width = 960.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TvNative(
      referenceWidth: width,
      child: Theme(
        data: TvStyle.theme(Theme.of(context)),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: DefaultTextStyle.merge(style: TvStyle.body, child: child),
        ),
      ),
    );
  }
}
