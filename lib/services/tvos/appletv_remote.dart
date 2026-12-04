import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_tvos/flutter_tvos.dart';

/// Turns swiping on the Siri Remote's touch surface into steps of the focus.
///
/// The engine's own way of doing this starts an auto-repeating arrow as soon as three touch samples in a row lean the
/// same way, however little the finger moved, so a resting or rolling thumb runs the focus across the screen. It also
/// reads a click made on the left or right half of the surface as an arrow rather than Select. Both are turned off
/// here, and one arrow is sent for each stretch of surface the finger actually travels.
class AppleTvRemote {
  AppleTvRemote({void Function(LogicalKeyboardKey key)? onArrow}) : _onArrow = onArrow ?? sendArrow;

  /// Travel before the first step, as a share of half the surface's width. A thumb settling or clicking stays under it.
  static const firstStep = 0.45;

  /// Travel for each further step of the same swipe.
  static const nextStep = 0.55;

  /// How much further a finger has to travel up or down than sideways for the same step: the surface is as wide as it
  /// is tall, but a thumb sweeps further along it vertically, and a page's rows are further apart than its items.
  static const verticalFactor = 1.4;

  /// Once a swipe has gone one way, how much further than a step it must go sideways to turn.
  static const turnFactor = 1.6;

  static const config = TvRemoteConfig(
    // More samples than any swipe has: the engine never makes arrows out of touches.
    continuousSwipeMoveThreshold: 1 << 30,
    // Further from the middle than the surface reaches: a click is always Select. The edges of the newer remote's ring
    // and the older remote's arrow buttons are reported as arrows of their own.
    dpadDeadZone: 2,
  );

  static void install() {
    final remote = AppleTvRemote();
    TvRemoteController.instance
      ..config = config
      ..addRawListener(remote.onTouch)
      ..init();
    // A swipe is not a key to the framework, so say up front that focus is what has to be shown.
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  }

  final void Function(LogicalKeyboardKey key) _onArrow;

  Offset? _anchor;
  Axis? _axis;
  bool _stepped = false;

  void onTouch(TvRemoteTouchEvent event) {
    switch (event.phase) {
      case TvRemoteTouchPhase.started:
        _anchor = Offset(event.x, event.y);
        _axis = null;
        _stepped = false;
      case TvRemoteTouchPhase.move:
        _move(Offset(event.x, event.y));
      // Pressing the surface in rolls the finger: nothing more comes of this touch.
      case TvRemoteTouchPhase.clickStart:
      case TvRemoteTouchPhase.clickEnd:
      case TvRemoteTouchPhase.ended:
      case TvRemoteTouchPhase.cancelled:
        _anchor = null;
      case TvRemoteTouchPhase.loc:
        break;
    }
  }

  void _move(Offset point) {
    final anchor = _anchor;
    if (anchor == null) return;
    final travel = Offset(point.dx - anchor.dx, (point.dy - anchor.dy) / verticalFactor);
    final step = _stepped ? nextStep : firstStep;
    var axis = travel.dx.abs() >= travel.dy.abs() ? Axis.horizontal : Axis.vertical;
    var along = axis == Axis.horizontal ? travel.dx : travel.dy;
    if (_axis != null && axis != _axis && along.abs() < step * turnFactor) {
      axis = _axis!;
      along = axis == Axis.horizontal ? travel.dx : travel.dy;
    }
    if (along.abs() < step) return;
    _anchor = point;
    _axis = axis;
    _stepped = true;
    _onArrow(switch (axis) {
      Axis.horizontal => along > 0 ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft,
      Axis.vertical => along > 0 ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp,
    });
  }

  /// Presses and lets go of [key] for whatever has the focus, which hears it as it would from the remote's ring.
  static void sendArrow(LogicalKeyboardKey key) {
    final physical = switch (key) {
      LogicalKeyboardKey.arrowLeft => PhysicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight => PhysicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp => PhysicalKeyboardKey.arrowUp,
      _ => PhysicalKeyboardKey.arrowDown,
    };
    final time = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    _dispatch(KeyDownEvent(physicalKey: physical, logicalKey: key, timeStamp: time));
    _dispatch(KeyUpEvent(physicalKey: physical, logicalKey: key, timeStamp: time));
  }

  static void _dispatch(KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return;
    for (final node in [focused, ...focused.ancestors]) {
      final result = node.onKeyEvent?.call(node, event);
      if (result != null && result != KeyEventResult.ignored) return;
    }
  }
}
