import 'dart:async';

import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Something the remote lands on. A press of the select button fires [onPressed]; holding it (or the menu button of a
/// game pad) fires [onLongPress]. Whatever takes the focus is scrolled towards the middle of the screen, so there is
/// always something visible beyond it to move on to.
class TvPressable extends StatefulWidget {
  const TvPressable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.onLongPress,
    this.autofocus = false,
    this.focusNode,
    this.label,
    this.centerOnFocus = true,
    this.onFocused,
  });

  static const longPressAfter = Duration(milliseconds: 600);

  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Read out by screen readers when the widget draws no text of its own.
  final String? label;
  final bool centerOnFocus;
  final VoidCallback? onFocused;
  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<TvPressable> createState() => _TvPressableState();
}

class _TvPressableState extends State<TvPressable> {
  bool _focused = false;
  bool _held = false;
  Timer? _hold;

  static final _selectKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };

  static final _menuKeys = {LogicalKeyboardKey.contextMenu, LogicalKeyboardKey.gameButtonY};

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // A text field inside keeps its own keys.
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_menuKeys.contains(event.logicalKey) && widget.onLongPress != null) {
      if (event is KeyDownEvent) widget.onLongPress!();
      return KeyEventResult.handled;
    }
    if (!_selectKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _held = true;
      _hold?.cancel();
      if (widget.onLongPress != null) {
        _hold = Timer(TvPressable.longPressAfter, () {
          if (!mounted || !_held) return;
          _held = false;
          widget.onLongPress!();
        });
      }
    } else if (event is KeyUpEvent) {
      // Only a press that started here: the release of the press that opened this screen is not one.
      final pressed = _held;
      _release();
      if (pressed) widget.onPressed();
    }
    return KeyEventResult.handled;
  }

  void _release() {
    _held = false;
    _hold?.cancel();
  }

  void _onFocusChange(bool focused) {
    if (!focused) _release();
    setState(() => _focused = focused);
    if (!focused) return;
    widget.onFocused?.call();
    if (!widget.centerOnFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focused) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: 0.5,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: _onFocusChange,
      onKeyEvent: _onKey,
      child: Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onPressed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onLongPress: widget.onLongPress,
          child: widget.builder(context, _focused),
        ),
      ),
    );
  }
}

/// Makes Left and Right stay in their row. Flutter would otherwise jump to some other row when a shelf runs out; here
/// running out on the left calls [onLeftEdge] and running out on the right does nothing.
class TvRows extends StatelessWidget {
  const TvRows({super.key, required this.child, this.onLeftEdge, this.focusNode});

  final Widget child;
  final VoidCallback? onLeftEdge;
  final FocusScopeNode? focusNode;

  KeyEventResult _onKey(FocusNode scope, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final left = event.logicalKey == LogicalKeyboardKey.arrowLeft;
    if (!left && event.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.ignored;
    if (focused == scope) {
      // Still loading: there is nothing to move between, but the way out stays open.
      if (!left || onLeftEdge == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) onLeftEdge!();
      return KeyEventResult.handled;
    }
    // A text field moves its own cursor; the app-wide handler hands the focus on at either end.
    if (focused.context?.findAncestorStateOfType<EditableTextState>() != null) return KeyEventResult.ignored;

    final from = focused.rect;
    FocusNode? next;
    for (final node in scope.traversalDescendants) {
      if (node == focused || !node.canRequestFocus || node.skipTraversal) continue;
      final rect = node.rect;
      if (rect.top >= from.bottom - 1 || rect.bottom <= from.top + 1) continue;
      if (left ? rect.center.dx >= from.left : rect.center.dx <= from.right) continue;
      if (next == null || (rect.center.dx - from.center.dx).abs() < (next.rect.center.dx - from.center.dx).abs()) {
        next = node;
      }
    }
    if (next != null) {
      next.requestFocus();
    } else if (left) {
      // Held down, the key stops at the start of the row; a new press leaves it.
      if (event is KeyDownEvent) onLeftEdge?.call();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => FocusScope(node: focusNode, onKeyEvent: _onKey, child: child);
}

/// The white outline and lift of whatever has the focus.
class TvFocusFrame extends StatelessWidget {
  const TvFocusFrame({
    super.key,
    required this.focused,
    required this.child,
    this.radius = TvStyle.radius,
    this.scale = 1.07,
  });

  final bool focused;
  final Widget child;
  final double radius;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 140);
    return AnimatedScale(
      scale: focused ? scale : 1.0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: duration,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: focused ? TvStyle.surfaceFocused : Colors.transparent, width: 2.5),
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: focused ? 0.55 : 0.0),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}
