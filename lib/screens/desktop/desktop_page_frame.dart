import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:flutter/material.dart';

/// Frames a screen written for mobile (a `Scaffold` with an `AppBar`) so it
/// sits inside the desktop shell's content area: the app bar becomes a flat
/// page header in the desktop palette, the page background is the shell's,
/// and window insets are dropped (the shell already handles them).
class DesktopPageFrame extends StatelessWidget {
  const DesktopPageFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    final base = Theme.of(context);
    // The page's app bar stands in for the shell's header, so it is drawn like it.
    final titleStyle = p.title;
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: p.bg,
        appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: p.bg,
          surfaceTintColor: Colors.transparent,
          foregroundColor: p.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          toolbarHeight: DesktopMetrics.headerHeight,
          titleTextStyle: titleStyle,
          iconTheme: IconThemeData(color: p.textSecondary, size: 20),
          actionsIconTheme: IconThemeData(color: p.textSecondary, size: 20),
          shape: Border(bottom: BorderSide(color: p.borderSubtle)),
        ),
      ),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        removeLeft: true,
        removeRight: true,
        child: child,
      ),
    );
  }
}
