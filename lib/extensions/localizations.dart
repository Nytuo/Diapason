import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';

extension LocalizationFromContext on BuildContext {
  /// The strings of the current language; outside a localized app (a bare widget in a test), the app's last ones.
  AppLocalizations get l10n => AppLocalizations.of(this) ?? GlobalSnackbar.requireL10n;
}
