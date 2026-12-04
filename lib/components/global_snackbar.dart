import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:io';

import 'package:chopper/chopper.dart';
import 'package:diapason/components/desktop_toast.dart';
import 'package:diapason/components/themed_bottom_sheet.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/menus/components/menuEntries/dismiss_all_snackbars_menu_entry.dart';
import 'package:diapason/menus/components/menuEntries/menu_entry.dart';
import 'package:diapason/menus/components/menuEntries/view_logs_menu_entry.dart';
import 'package:diapason/menus/components/menu_item_info_header.dart';
import 'package:diapason/services/feedback_helper.dart';
import 'package:diapason/services/friendly_error.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_sticky_header/flutter_sticky_header.dart';
import 'package:http/http.dart' hide Response;
import 'package:logging/logging.dart';

import '../l10n/app_localizations_en.dart';

typedef _QueueFunction = void Function(BuildContext);

@Deprecated("Use GlobalSnackbar.error(dynamic error) instead")
void errorSnackbar(dynamic error, BuildContext context) => GlobalSnackbar.error(error);

final FocusNode tvSnackbarActionFocus = FocusNode(debugLabel: "TV snackbar details");

class GlobalSnackbar {
  /// Prefer using state and localization getters.  Avoid directly accessing context.
  @Deprecated("Prefer using state and localization getters.  Avoid directly accessing context.")
  static final GlobalKey<ScaffoldMessengerState> rawMaterialAppScaffoldKey = LabeledGlobalKey("MaterialApp Scaffold");

  /// Prefer using state and localization getters.  Avoid directly accessing context.
  @Deprecated("Prefer using state and localization getters.  Avoid directly accessing context.")
  static final GlobalKey<NavigatorState> rawMaterialAppNavigatorKey = LabeledGlobalKey("MaterialApp Navigator");

  static ScaffoldMessengerState? get scaffoldState => rawMaterialAppScaffoldKey.currentState;
  static NavigatorState? get navigatorState => rawMaterialAppNavigatorKey.currentState;
  static AppLocalizations? get _contextL10n {
    // No widgets binding (a background isolate, a plain unit test): fall back to the cache or English.
    BuildContext? context;
    try {
      context = rawMaterialAppNavigatorKey.currentContext;
    } catch (_) {
      return null;
    }
    if (context != null && context.mounted) {
      final localization = AppLocalizations.of(context);
      if (localization != null) {
        _localizationsCache = localization;
      }
      return localization;
    }
    return null;
  }

  static final englishL10n = AppLocalizationsEn();
  static AppLocalizations? _localizationsCache;

  static AppLocalizations get requireL10n => _contextL10n ?? _localizationsCache ?? englishL10n;

  static final _logger = Logger("GlobalSnackbar");

  static final List<_QueueFunction> _queue = [];

  static Timer? _timer;

  // Tracks currently displayed network error keys for dedup while any matching snackbar is visible.
  static final Set<String> _activeErrorKeys = <String>{};

  /// It is possible for some GlobalSnackbar methods to be called before app
  /// startup completes.  If this happens, we delay executing the function
  /// until the MaterialApp has been set up.
  static void _enqueue(_QueueFunction func) {
    // We want to specifically use the navigator context here because it is the innermost object of the MaterialApp and
    // has all global context present.  The scaffold context is missing most global state.
    final enqueueContext = rawMaterialAppNavigatorKey.currentContext;
    if (scaffoldState != null && (enqueueContext?.mounted ?? false)) {
      // Schedule snackbar creation for as soon as possible outside of build()
      SchedulerBinding.instance.scheduleTask(() {
        if (scaffoldState == null || !(enqueueContext?.mounted ?? false)) {
          _logger.warning("Global Snackbar context unmounted during async gap.");
          _enqueue(func);
        } else {
          func(enqueueContext!);
        }
      }, Priority.touch);
    } else {
      _queue.add(func);
      _timer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
        final timerContext = rawMaterialAppNavigatorKey.currentContext;
        if (scaffoldState != null && (timerContext?.mounted ?? false)) {
          timer.cancel();
          _timer = null;
          for (var queuedFunc in _queue) {
            queuedFunc(timerContext!);
          }
          _queue.clear();
        }
      });
    }
  }

  static void dismissAllSnackbars() {
    FeedbackHelper.feedback(FeedbackType.selection);
    if (scaffoldState != null) {
      scaffoldState!.clearSnackBars();
    }
    DesktopToast.dismissAll();
    _activeErrorKeys.clear();
    _queue.clear();
    _timer?.cancel();
    _timer = null;
  }

  /// Show a snackbar to the user using the local context
  static void showPrebuilt(SnackBar snackbar) => _enqueue((_) => _showPrebuilt(snackbar));
  static void _showPrebuilt(SnackBar snackbar) {
    unawaited(_present(snackbar));
  }

  /// Puts [snackbar] on screen (a bottom snackbar, or a top toast on desktop) and completes once it is gone.
  static Future<Object?> _present(SnackBar snackbar) {
    final overlay = DesktopToast.applies ? navigatorState?.overlay : null;
    if (overlay != null) return DesktopToast.show(overlay, snackbar).then((_) => null);
    return scaffoldState!.showSnackBar(snackbar).closed;
  }

  /// Show a snackbar to the user using the global context
  static void show(SnackBar Function(BuildContext scaffold) snackbar) =>
      _enqueue((context) => _show(context, snackbar));
  static void _show(BuildContext context, SnackBar Function(BuildContext scaffold) snackbar) {
    unawaited(_present(snackbar(context)));
  }

  /// Show a localized message to the user using the global context
  static void message(
    String Function(BuildContext scaffold) message, {
    bool isConfirmation = false,
    SnackBarAction Function(BuildContext scaffold)? action,
  }) => _enqueue((context) => _message(context, message, isConfirmation, action));
  static void _message(
    BuildContext context,
    String Function(BuildContext scaffold) message,
    bool isConfirmation,
    SnackBarAction Function(BuildContext scaffold)? action,
  ) {
    var text = message(context);
    _logger.info("Displaying message: $text");
    unawaited(
      _present(
        SnackBar(
          content: GestureDetector(
            onLongPress: () {
              if (context.mounted) {
                showSnackbarOptionsMenu(context);
              }
            },
            onSecondaryTap: () {
              if (context.mounted) {
                showSnackbarOptionsMenu(context);
              }
            },
            child: Text(text),
          ),
          actionOverflowThreshold: 0.5,
          duration: (isConfirmation && action == null)
              ? const Duration(milliseconds: 1500)
              : const Duration(seconds: 4),
          action: action?.call(context),
          persist: false,
        ),
      ),
    );
  }

  /// Show an unlocalized error message to the user
  static void error(dynamic event) => _enqueue((context) => _error(context, event));
  static void _error(BuildContext context, dynamic event) {
    // Suppress common transient network error "Failed host lookup"
    bool suppressError = false;
    if (event is SocketException || event is ClientException) {
      suppressError =
          event.toString().contains("Failed host lookup") || event.toString().contains("HTTP connection timed out");
    } else if (event is TimeoutException) {
      suppressError = true;
    } else if (event is Response && event.error is SocketException) {
      suppressError = event.error.toString().contains("Failed host lookup");
    } else {
      suppressError =
          event.toString().contains("Failed host lookup") ||
          event.toString().contains("Could not fetch the response for GET");
    }

    if (suppressError) {
      _logger.fine("Suppressed transient network error: $event", event);
      return;
    }

    final friendly = FriendlyError.describe(event);
    _logger.severe(
      "Error shown to user [${friendly.source.name}]: ${friendly.technical}",
      event is Error ? event : null,
      event is Error ? event.stackTrace : null,
    );
    String errorText;
    if (event is Response) {
      if (event.statusCode == 401) {
        errorText = AppLocalizations.of(context)!.responseError401(event.error.toString(), event.statusCode);
      } else {
        errorText = AppLocalizations.of(context)!.responseError(event.error.toString(), event.statusCode);
      }
    } else {
      errorText = event.toString();
    }
    // Only dedup NETWORK errors. Dedup is based on error "type", not URL/content.
    bool isNetworkError =
        event is SocketException ||
        event is ClientException ||
        (event is Response && (event.error is SocketException || event.error is ClientException));

    String? dedupKey;
    if (isNetworkError) {
      if (event is Response) {
        // Use status code + underlying error type (avoid including URL or body)
        final underlying = event.error;
        dedupKey = "network:${event.statusCode}:${underlying.runtimeType}";
      } else {
        dedupKey = "network:${event.runtimeType}";
      }

      if (_activeErrorKeys.contains(dedupKey)) {
        _logger.fine("Duplicate network error suppressed: $dedupKey");
        return;
      }
      _activeErrorKeys.add(dedupKey); // add to active keys
    }

    final tv = DeviceFormFactorDetector.current.isTv;
    void showDetails() => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.error),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(friendly.message),
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context)!.errorWhereItWentWrong(friendly.source.label),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Text(AppLocalizations.of(context)!.errorTechnicalDetails, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              SelectableText(
                errorText == event.toString() ? friendly.technical : "$errorText\n${friendly.technical}",
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            autofocus: tv,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );

    // give immediate feedback that something went wrong
    FeedbackHelper.feedback(FeedbackType.warning);
    final closed = _present(
      SnackBar(
        content: GestureDetector(
          onLongPress: () {
            if (context.mounted) {
              showSnackbarOptionsMenu(context);
            }
          },
          onSecondaryTap: () {
            if (context.mounted) {
              showSnackbarOptionsMenu(context);
            }
          },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  friendly.source == ErrorSource.unknown
                      ? AppLocalizations.of(context)!.anErrorHasOccured
                      : friendly.message,
                ),
              ),
              if (tv)
                TextButton(
                  focusNode: tvSnackbarActionFocus,
                  onPressed: showDetails,
                  child: Text(MaterialLocalizations.of(context).moreButtonTooltip),
                ),
            ],
          ),
        ),
        action: tv
            ? null
            : SnackBarAction(label: MaterialLocalizations.of(context).moreButtonTooltip, onPressed: showDetails),
        duration: Duration(seconds: tv ? 10 : 4),
        persist: false,
      ),
    );

    // When this snackbar fully closes (timeout or swipe), clear the key if it matches, allowing future identical errors.
    if (dedupKey != null) {
      closed.then((reason) {
        if (_activeErrorKeys.remove(dedupKey)) {
          _logger.fine("Removed active error key after dismissal: $dedupKey (reason: $reason)");
        }
      });
    }
  }

  /// Show a localized message to the user using the global context
  static void popup(
    (String, String) Function(BuildContext scaffold) message, {
    bool isConfirmation = false,
    SnackBarAction Function(BuildContext scaffold)? action,
  }) => _enqueue((context) => _popup(context, message, isConfirmation, action));
  static void _popup(
    BuildContext context,
    (String, String) Function(BuildContext scaffold) message,
    bool isConfirmation,
    SnackBarAction Function(BuildContext scaffold)? action,
  ) {
    var text = message(context);
    _logger.info("Displaying message: $text");
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(text.$1),
        content: Text(text.$2),
        actions: [
          TextButton(
            autofocus: DeviceFormFactorDetector.current.isTv,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  static const snackbarOptionsRoute = "/snackbar-options";
  static Future<void> showSnackbarOptionsMenu(BuildContext context) async {
    FeedbackHelper.feedback(FeedbackType.selection);

    // Normal menu entries, excluding headers
    List<HideableMenuEntry> getMenuEntries(BuildContext context) {
      return [DismissAllSnackbarsMenuEntry(), ViewLogsMenuEntry()];
    }

    (double, List<Widget>) getMenuProperties(BuildContext context) {
      final menuEntries = getMenuEntries(context);
      final stackHeight = ThemedBottomSheet.calculateStackHeight(
        context: context,
        menuEntries: menuEntries,
        extraHeight: -infoHeaderFullExtent,
      );

      List<Widget> menu = [
        SliverStickyHeader(
          header: SnackbarOptionsMenuHeader(),
          sliver: MenuMask(
            height: SnackbarOptionsMenuHeader.defaultHeight,
            child: SliverPadding(
              padding: const EdgeInsets.only(left: 8.0),
              sliver: SliverList(delegate: SliverChildListDelegate(menuEntries)),
            ),
          ),
        ),
      ];

      return (stackHeight, menu);
    }

    await showThemedBottomSheet<void>(
      context: context,
      routeName: snackbarOptionsRoute,
      minDraggableHeight: 0.15,
      buildSlivers: getMenuProperties,
    );
  }
}

class SnackbarOptionsMenuHeader extends StatelessWidget {
  const SnackbarOptionsMenuHeader({super.key});

  static const defaultHeight = MenuMaskHeight(36.0);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6.0, bottom: 16.0),
      child: Center(
        child: Text(
          AppLocalizations.of(context)!.snackbarOptionsMenuTitle,
          style: TextStyle(
            color: Theme.of(context).textTheme.bodyLarge!.color!,
            fontSize: 18,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// On a TV, lets up and down reach a snackbar's action once the page has nowhere further to go, and come back.
KeyEventResult tvSnackbarKeyHandler(FocusNode node, KeyEvent event) {
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  if (tvSnackbarActionFocus.context?.mounted != true) return KeyEventResult.ignored;
  final key = event.logicalKey;

  if (tvSnackbarActionFocus.hasFocus) {
    if (key == LogicalKeyboardKey.arrowUp) {
      _returnToPage();
      return KeyEventResult.handled;
    }
    return key == LogicalKeyboardKey.arrowDown ? KeyEventResult.handled : KeyEventResult.ignored;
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
    tvSnackbarActionFocus.requestFocus();
  }
  return KeyEventResult.handled;
}

FocusNode? _lastPageFocus;

void _returnToPage() {
  final last = _lastPageFocus;
  _lastPageFocus = null;
  if (last != null && last.context?.mounted == true && last.canRequestFocus) {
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
