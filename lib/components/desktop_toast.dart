import 'dart:async';

import 'package:diapason/utils/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Desktop replacement for the bottom snackbar: a toast at the top centre of the window, where it never covers the
/// player bar and its controls. Takes the same [SnackBar] the rest of the app builds and shows its content and action.
abstract final class DesktopToast {
  static const _maxVisible = 3;

  /// Desktop OS, and not a widget test posing as a phone.
  static bool get applies {
    if (!(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };
  }

  static final _toasts = ValueNotifier<List<_Toast>>(const []);
  static OverlayEntry? _entry;
  static OverlayState? _overlay;

  /// Shows [snackBar] and completes once its toast is gone.
  static Future<void> show(OverlayState overlay, SnackBar snackBar) {
    if (_overlay != overlay || !(_entry?.mounted ?? false)) {
      _entry = OverlayEntry(builder: (_) => const _ToastHost());
      _overlay = overlay;
      overlay.insert(_entry!);
    }
    final toast = _Toast(snackBar);
    final next = [..._toasts.value, toast];
    while (next.length > _maxVisible) {
      next.removeAt(0).done();
    }
    _toasts.value = next;
    return toast.closed.future;
  }

  static void dismiss(Object toast) {
    if (toast is! _Toast) return;
    toast.done();
    _toasts.value = [
      for (final t in _toasts.value)
        if (t != toast) t,
    ];
  }

  static void dismissAll() {
    for (final toast in _toasts.value) {
      toast.done();
    }
    _toasts.value = const [];
  }
}

class _Toast {
  _Toast(this.snackBar);

  final SnackBar snackBar;
  final closed = Completer<void>();

  void done() {
    if (!closed.isCompleted) closed.complete();
  }
}

class _ToastHost extends StatelessWidget {
  const _ToastHost();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 10,
      left: 0,
      right: 0,
      child: ValueListenableBuilder(
        valueListenable: DesktopToast._toasts,
        builder: (context, toasts, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final toast in toasts)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ToastCard(key: ObjectKey(toast), toast: toast),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({super.key, required this.toast});

  final _Toast toast;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  /// The pointer resting on a toast holds it open.
  void _arm() {
    _timer?.cancel();
    if (widget.toast.snackBar.persist) return;
    _timer = Timer(widget.toast.snackBar.duration, () => DesktopToast.dismiss(widget.toast));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final action = widget.toast.snackBar.action;
    return Center(
      child: MouseRegion(
        onEnter: (_) => _timer?.cancel(),
        onExit: (_) => _arm(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Material(
            color: widget.toast.snackBar.backgroundColor ?? scheme.inverseSurface,
            elevation: 8,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: scheme.onInverseSurface, fontSize: 13.5),
                      child: widget.toast.snackBar.content,
                    ),
                  ),
                  if (action != null)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: scheme.inversePrimary),
                      onPressed: () {
                        DesktopToast.dismiss(widget.toast);
                        action.onPressed();
                      },
                      child: Text(action.label),
                    ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    iconSize: 16,
                    color: scheme.onInverseSurface,
                    icon: const Icon(Icons.close),
                    onPressed: () => DesktopToast.dismiss(widget.toast),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
