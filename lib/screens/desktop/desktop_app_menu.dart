import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/screens/connect_screen.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/screens/downloads_screen.dart';
import 'package:diapason/screens/import_screen.dart';
import 'package:diapason/screens/logs_screen.dart';
import 'package:diapason/screens/playback_history_screen.dart';
import 'package:diapason/screens/sidecar_settings_screen.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

class DesktopAppMenu extends ConsumerWidget {
  const DesktopAppMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = DesktopThemeScope.of(context);
    final rpcEnabled = ref.watch(finampSettingsProvider.rpcEnabled);

    void push(String route) => DesktopRouter.pushNamed(context, route);

    return PopupMenuButton<VoidCallback>(
      tooltip: context.l10n.uiMenu,
      iconSize: 18,
      // An opaque, themed background: the translucent surface colour let the page show through the menu.
      color: p.bgSecondary,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.panelBorder),
      ),
      icon: Icon(TablerIcons.dots, color: p.textTertiary),
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        _item(p, TablerIcons.download, context.l10n.uiDownloads, () => push(DownloadsScreen.routeName)),
        _item(p, TablerIcons.wifi, "Diapason Connect", () => push(ConnectScreen.routeName)),
        _item(p, TablerIcons.device_mobile, context.l10n.uiSendToImportFromMobile, () => push(ImportScreen.routeName)),
        _item(p, TablerIcons.upload, context.l10n.uiSidecar, () => push(SidecarSettingsScreen.routeName)),
        const PopupMenuDivider(),
        _item(p, TablerIcons.history, context.l10n.uiPlaybackHistory, () => push(PlaybackHistoryScreen.routeName)),
        _item(p, TablerIcons.file_text, context.l10n.uiLogs, () => push(LogsScreen.routeName)),
        CheckedPopupMenuItem<VoidCallback>(
          checked: rpcEnabled,
          value: () => FinampSetters.setRpcEnabled(!rpcEnabled),
          child: Text("Discord Rich Presence", style: TextStyle(color: p.textPrimary)),
        ),
      ],
    );
  }

  PopupMenuItem<VoidCallback> _item(DesktopPalette p, IconData icon, String label, VoidCallback onTap) {
    return PopupMenuItem<VoidCallback>(
      value: onTap,
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.textSecondary),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(color: p.textPrimary)),
        ],
      ),
    );
  }
}
