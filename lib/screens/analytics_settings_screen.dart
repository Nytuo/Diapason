import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/components/finamp_app_bar_back_button.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String get _usageTitle => GlobalSnackbar.requireL10n.uiShareAnonymousUsageCounts;
String get _usageSubtitle => GlobalSnackbar.requireL10n.uiLetsTheDeveloperSeeHowMany;
String get _bugTitle => GlobalSnackbar.requireL10n.uiSendAnonymousBugReports;
String get _bugSubtitle => GlobalSnackbar.requireL10n.uiWhenTheAppHitsAnUnexpected;

class AnalyticsSettingsScreen extends ConsumerWidget {
  const AnalyticsSettingsScreen({super.key});
  static const routeName = "/settings/analytics";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.uiAnalyticsBugReports), leading: FinampAppBarBackButton()),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 200.0),
        children: [
          Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(context.l10n.uiBothOptionsAreOffByDefault)),
          SwitchListTile.adaptive(
            title: Text(_usageTitle),
            subtitle: Text(_usageSubtitle),
            value: ref.watch(finampSettingsProvider.analyticsEnabled),
            onChanged: FinampSetters.setAnalyticsEnabled,
          ),
          SwitchListTile.adaptive(
            title: Text(_bugTitle),
            subtitle: Text(_bugSubtitle),
            value: ref.watch(finampSettingsProvider.bugReportsEnabled),
            onChanged: FinampSetters.setBugReportsEnabled,
          ),
        ],
      ),
    );
  }
}

/// One-time dialog asking for the two opt-ins. Dismissing it keeps both off.
class AnalyticsConsentDialog extends StatefulWidget {
  const AnalyticsConsentDialog({super.key});

  static bool _showing = false;

  static Future<void> showIfNeeded(BuildContext context) async {
    if (_showing || FinampSettingsHelper.finampSettings.analyticsPromptShown) return;
    _showing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AnalyticsConsentDialog(),
      );
    } finally {
      _showing = false;
    }
  }

  @override
  State<AnalyticsConsentDialog> createState() => _AnalyticsConsentDialogState();
}

class _AnalyticsConsentDialogState extends State<AnalyticsConsentDialog> {
  bool _usage = false;
  bool _bugs = false;

  void _finish() {
    FinampSetters.setAnalyticsEnabled(_usage);
    FinampSetters.setBugReportsEnabled(_bugs);
    FinampSetters.setAnalyticsPromptShown(true);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.uiHelpImproveDiapason),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.uiBothAreOptionalAnonymousAndOff),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(_usageTitle),
              subtitle: Text(_usageSubtitle),
              value: _usage,
              onChanged: (v) => setState(() => _usage = v),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(_bugTitle),
              subtitle: Text(_bugSubtitle),
              value: _bugs,
              onChanged: (v) => setState(() => _bugs = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _finish, child: Text(_usage || _bugs ? context.l10n.uiSave : context.l10n.uiNoThanks)),
      ],
    );
  }
}
