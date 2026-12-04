import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/services/censored_log.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

import 'services/environment_metadata.dart';
import 'services/finamp_logs_helper.dart';

Future<void> setupLogging() async {
  GetIt.instance.registerSingleton(FinampLogsHelper());
  final finampLogsHelper = GetIt.instance<FinampLogsHelper>();
  await finampLogsHelper.openLog();

  // Until the saved setting is read: everything in debug, only errors in release (applyConfiguredLogLevel adjusts it).
  Logger.root.level = kDebugMode ? Level.ALL : Level.SEVERE;
  Logger.root.onRecord.listen((event) {
    // We don't want to print log messages from the Flutter logger since Flutter prints logs by itself
    // The browser console is the only place a web build's logs can be read live.
    if ((kDebugMode || kIsWeb) && event.loggerName != "Flutter") {
      debugPrint("[${event.loggerName}/${event.level.name}] ${event.time}: ${event.message}");
    }
    if (kDebugMode && event.loggerName != "Flutter" && event.getStack != null) {
      debugPrintStack(stackTrace: event.getStack);
    }
    // Make sure asserts are extra visible when debugging
    // An assertion raised while showing that note must not ask for another one, forever.
    if (kDebugMode && event.object is AssertionError && !event.object.toString().contains("ScaffoldMessenger")) {
      GlobalSnackbar.message((_) => event.object.toString());
    }
    finampLogsHelper.addLog(event);
  });

  final startupLogger = Logger("Startup");

  // Create and store the Log instance for later use
  final metadata = await EnvironmentMetadata.create(
    fetchServerInfo:
        false, // we can't fetch server info yet, because the user helper isn't set up yet. it's also faster to skip this here
  );
  startupLogger.info("\n${metadata.pretty}");
}
