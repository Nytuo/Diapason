import 'package:audio_service/audio_service.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:get_it/get_it.dart';
import 'package:diapason/components/now_playing_bar.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

final FocusNode tvBarFocusNode = FocusNode(debugLabel: "TV now playing bar");

KeyEventResult tvBarKeyHandler(FocusNode node, KeyEvent event) {
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  final key = event.logicalKey;
  final barShown = tvBarFocusNode.context != null && tvBarFocusNode.context!.mounted;
  final snackbarShown = tvSnackbarActionFocus.context != null && tvSnackbarActionFocus.context!.mounted;
  if (!barShown && !snackbarShown) return KeyEventResult.ignored;

  if (tvSnackbarActionFocus.hasFocus) {
    if (key == LogicalKeyboardKey.arrowUp) {
      _returnToPage();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (barShown) tvBarFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  if (tvBarFocusNode.hasFocus) {
    if (key == LogicalKeyboardKey.arrowUp && snackbarShown) {
      tvSnackbarActionFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _returnToPage();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  final direction = switch (key) {
    LogicalKeyboardKey.arrowUp => TraversalDirection.up,
    LogicalKeyboardKey.arrowDown => TraversalDirection.down,
    _ => null,
  };
  if (direction == null) return KeyEventResult.ignored;
  final moved = FocusManager.instance.primaryFocus?.focusInDirection(direction) ?? false;
  if (!moved) {
    _lastPageFocus = FocusManager.instance.primaryFocus;
    (snackbarShown ? tvSnackbarActionFocus : tvBarFocusNode).requestFocus();
  }
  return KeyEventResult.handled;
}

FocusNode? _lastPageFocus;

void _returnToPage() {
  final last = _lastPageFocus;
  _lastPageFocus = null;
  if (last != null && last.context != null && last.context!.mounted && last.canRequestFocus) {
    last.requestFocus();
    return;
  }
  final navigatorContext = GlobalSnackbar.navigatorState?.context;
  if (navigatorContext == null) return;
  final scope = FocusScope.of(navigatorContext);
  final focused = scope.focusedChild;
  final target = focused != null && focused != tvSnackbarActionFocus
      ? focused
      : scope.traversalDescendants
            .where((n) => n.canRequestFocus && !n.skipTraversal && n != tvSnackbarActionFocus)
            .firstOrNull;
  target?.requestFocus();
}

/// How many player screens are open; the pill below hides itself while one is.
final ValueNotifier<int> tvPlayerScreensOpen = ValueNotifier(0);

/// How many TV-native screens (profile picker, setup) are showing. They draw their own focus and have no use for the
/// pill or the app-wide focus outline.
final ValueNotifier<int> tvOwnChromeScreens = ValueNotifier(0);

/// Put around the player screen so the TV's now-playing pill knows to step aside.
class TvPlayerPresence extends StatefulWidget {
  const TvPlayerPresence({super.key, required this.child, this.counter});

  final Widget child;

  /// Which counter to hold up while this is on screen; the player counter by default.
  final ValueNotifier<int>? counter;

  @override
  State<TvPlayerPresence> createState() => _TvPlayerPresenceState();
}

class _TvPlayerPresenceState extends State<TvPlayerPresence> {
  late final ValueNotifier<int> _counter = widget.counter ?? tvPlayerScreensOpen;
  Animation<double>? _covering;
  bool _counted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Once another page lies fully on top (Settings over a TV screen), this one no longer speaks for the display.
    final covering = ModalRoute.of(context)?.secondaryAnimation;
    if (covering != _covering) {
      _covering?.removeStatusListener(_statusChanged);
      _covering = covering?..addStatusListener(_statusChanged);
    }
    _update();
  }

  void _statusChanged(AnimationStatus _) => _update();

  void _update() => SchedulerBinding.instance.addPostFrameCallback((_) {
    final shown = mounted && _covering?.status != AnimationStatus.completed;
    if (shown == _counted) return;
    _counted = shown;
    _counter.value += shown ? 1 : -1;
  });

  @override
  void dispose() {
    _covering?.removeStatusListener(_statusChanged);
    if (_counted) {
      _counted = false;
      SchedulerBinding.instance.addPostFrameCallback((_) => _counter.value--);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const double _barHeight = 94.0;

const double _barTopMargin = 8.0;
const double _barBottomMargin = 28.0;

/// The bar's tooltips and menus need an Overlay, which a widget placed above the app's Navigator does not have, so it
/// gets one of its own.
class _OverlayHost extends StatefulWidget {
  const _OverlayHost({required this.child});

  final Widget child;

  @override
  State<_OverlayHost> createState() => _OverlayHostState();
}

class _OverlayHostState extends State<_OverlayHost> {
  late final OverlayEntry _entry = OverlayEntry(builder: (context) => widget.child);

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

class TvNowPlayingStrip extends StatelessWidget {
  const TvNowPlayingStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: tvOwnChromeScreens,
      builder: (context, own, _) => ValueListenableBuilder<int>(
        valueListenable: tvPlayerScreensOpen,
        builder: (context, open, _) {
          if (open > 0 || own > 0) return const SizedBox.shrink();
          return ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: StreamBuilder<MediaItem?>(
              stream: GetIt.instance<MusicPlayerBackgroundTask>().mediaItem,
              builder: (context, snapshot) => snapshot.data == null
                  ? const SizedBox.shrink()
                  : const Padding(
                      padding: EdgeInsets.only(top: _barTopMargin, bottom: _barBottomMargin),
                      child: SizedBox(
                        height: _barHeight,
                        child: _OverlayHost(child: NowPlayingBar(tvTop: true)),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}
