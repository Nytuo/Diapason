import 'package:diapason/components/PlaybackReportingSettingsScreen/discord_rpc_icon_selector.dart';
import 'package:diapason/components/PlaybackReportingSettingsScreen/enabled_discord_rpc.dart';
import 'package:diapason/components/finamp_app_bar_back_button.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';

/// Discord Rich Presence (desktop only).
class DiscordSettingsScreen extends StatelessWidget {
  const DiscordSettingsScreen({super.key});

  static const routeName = "/settings/discord";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.settingsDiscordRpc),
        leading: FinampAppBarBackButton(),
        actions: [
          FinampSettingsHelper.makeSettingsResetButtonWithDialog(context, FinampSettingsHelper.resetDiscordSettings),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 200.0),
        children: const [EnabledDiscordRpc(), DiscordRpcIconSelector()],
      ),
    );
  }
}
