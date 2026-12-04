import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/components/Buttons/simple_button.dart';
import 'package:diapason/components/LoginScreen/login_flow.dart';
import 'package:diapason/screens/language_selection_screen.dart';
import 'package:diapason/screens/logs_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:diapason/l10n/app_localizations.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, this.jellyfinOnly = false});

  static const routeName = "/login";

  final bool jellyfinOnly;

  @override
  Widget build(BuildContext context) {
    if (DeviceFormFactorDetector.current.isTv) return TvScreen(child: LoginFlow(jellyfinOnly: jellyfinOnly));
    return Theme(
      data: Theme.of(context).copyWith(
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(child: LoginFlow(jellyfinOnly: jellyfinOnly)),
        bottomNavigationBar: jellyfinOnly ? null : const _LoginAuxillaryOptions(),
      ),
    );
  }
}

class _LoginAuxillaryOptions extends StatelessWidget {
  const _LoginAuxillaryOptions();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(left: 20.0, right: 20.0, bottom: 12.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SimpleButton(
              text: AppLocalizations.of(context)!.viewLogs,
              icon: TablerIcons.file_text,
              onPressed: () => Navigator.of(context).pushNamed(LogsScreen.routeName),
            ),
            SimpleButton(
              text: AppLocalizations.of(context)!.changeLanguage,
              icon: TablerIcons.language,
              onPressed: () => Navigator.of(context).pushNamed(LanguageSelectionScreen.routeName),
            ),
          ],
        ),
      ),
    );
  }
}
