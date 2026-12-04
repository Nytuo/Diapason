import 'package:diapason/screens/radio_screen.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/utils/platform.dart';
import 'dart:math';

import 'package:diapason/components/HomeScreen/finamp_music_screen_header.dart';
import 'package:diapason/components/MusicScreen/offline_mode_status_label.dart';
import 'package:diapason/components/MusicScreen/offline_mode_switch_list_tile.dart';
import 'package:diapason/components/MusicScreen/view_list_tile.dart';
import 'package:diapason/components/finamp_icon.dart';
import 'package:diapason/components/themed_bottom_sheet.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/screens/downloads_screen.dart';
import 'package:diapason/screens/logs_screen.dart';
import 'package:diapason/screens/playback_history_screen.dart';
import 'package:diapason/screens/queue_restore_screen.dart';
import 'package:diapason/screens/smart_playlists_screen.dart';
import 'package:diapason/screens/settings_screen.dart';
import 'package:diapason/screens/tv/tv_profile_picker_screen.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/services/downloads_service.dart';
import 'package:diapason/services/feedback_helper.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/server_info_provider.dart';
import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../extensions/localizations.dart';

const finampMainMenuRouteName = "/main-menu";

Future<void> showFinampMainMenu({required BuildContext context}) async {
  FeedbackHelper.feedback(FeedbackType.selection);

  final finampUserHelper = GetIt.instance<FinampUserHelper>();

  await showThemedBottomSheet<void>(
    context: context,
    routeName: finampMainMenuRouteName,
    minDraggableHeight: 0.8,
    buildSlivers: (context) {
      var menu = [
        Consumer(
          builder: (context, ref, child) {
            return SliverList(
              delegate: SliverChildListDelegate.fixed([
                Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    FinampIcon(
                      56,
                      56,
                      overrideColor: ref.watch(finampSettingsProvider.isOffline)
                          ? TextTheme.of(context).bodyMedium?.color?.withValues(alpha: 0.6)
                          : null,
                    ),
                    SizedBox(height: 8),
                    Text(
                      ref.watch(packageNameProvider).value ?? AppLocalizations.of(context)!.finamp,
                      style: const TextStyle(fontSize: 20),
                    ),
                    if (ref.watch(finampSettingsProvider.isOffline))
                      Text.rich(
                        TextSpan(
                          text: AppLocalizations.of(context)!.offlineMode,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text.rich(
                        TextSpan(
                          text: context.l10n.connectedTo,
                          children: [
                            TextSpan(
                              text: " ${_connectedSourceNames(ref, context)}",
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
                SizedBox(height: 8.0),
                const OfflineModeSwitchListTile(),
                const OfflineModeStatusLabel(),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.file_download)),
                    title: Text(AppLocalizations.of(context)!.downloads),
                    onTap: () => Navigator.of(context).pushNamed(DownloadsScreen.routeName),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.clock)),
                    title: Text(AppLocalizations.of(context)!.playbackHistory),
                    onTap: () => Navigator.of(context).pushNamed(PlaybackHistoryScreen.routeName),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.auto_delete)),
                    title: Text(AppLocalizations.of(context)!.queuesScreen),
                    onTap: () => Navigator.of(context).pushNamed(QueueRestoreScreen.routeName),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.bolt)),
                    title: Text(context.l10n.uiSmartPlaylists2),
                    onTap: () => Navigator.of(context).pushNamed(SmartPlaylistsScreen.routeName),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.radio)),
                    title: Text(AppLocalizations.of(context)!.radioStationsTitle),
                    onTap: () => Navigator.of(context).pushNamed(RadioScreen.routeName),
                  ),
                ),
                const Divider(),
              ]),
            );
          },
        ),
        // This causes an error when logging out if we show this widget
        if (finampUserHelper.currentUser != null)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              return ViewListTile(view: finampUserHelper.currentUser!.views.values.elementAt(index));
            }, childCount: finampUserHelper.currentUser!.views.length),
          ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: SafeArea(
            bottom: true,
            top: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Divider(),
                  if (DeviceFormFactorDetector.current.isTv)
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.users)),
                        title: Text(context.l10n.uiSwitchProfile),
                        onTap: () => Navigator.of(
                          context,
                        ).pushNamedAndRemoveUntil(TvProfilePickerScreen.routeName, (_) => false),
                      ),
                    ),
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.warning)),
                      title: Text(AppLocalizations.of(context)!.logs),
                      onTap: () => Navigator.of(context).pushNamed(LogsScreen.routeName),
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.settings)),
                      title: Text(AppLocalizations.of(context)!.settings),
                      onTap: () => Navigator.of(context).pushNamed(SettingsScreen.routeName),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
      var stackHeight = 0.0;
      return (stackHeight, menu);
    },
  );
}

class MusicScreenDrawer extends ConsumerWidget {
  const MusicScreenDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finampUserHelper = GetIt.instance<FinampUserHelper>();
    final downloadsService = GetIt.instance<DownloadsService>();
    final colorScheme = ColorScheme.of(context);
    final FinampSettings? settings = ref.watch(finampSettingsProvider).value;
    // Smart playlists and radio sit with their group on the music screen; the menu only offers them when it can't.
    bool shown(ContentType tab) =>
        ref.watch(finampSettingsProvider.showTabs(tab)) ?? DefaultSettings.showTabs[tab] ?? false;
    final tv = DeviceFormFactorDetector.current.isTv;
    final listSmart = tv || !shown(ContentType.playlists);
    final listRadio = tv || !(shown(ContentType.discover) || shown(ContentType.youtube));

    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = min(304.0, constraints.maxWidth * .80);
        final excessWidth = constraints.maxWidth - minWidth;
        final expandedWidth = minWidth + excessWidth * 0.5;
        final targetWidth = min(expandedWidth, 500.0);
        return Drawer(
          surfaceTintColor: colorScheme.surfaceTint,
          backgroundColor: colorScheme.surface,
          width: targetWidth,
          child: SafeArea(
            bottom: false,
            child: ListTileTheme(
              // Shrink trailing padding from 24 to 8
              contentPadding: const EdgeInsetsDirectional.only(start: 16.0, end: 8.0),
              // Manually handle padding in leading/trailing icons
              horizontalTitleGap: 0,
              child: CustomScrollView(
                slivers: [
                  SliverList(
                    delegate: SliverChildListDelegate.fixed([
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                        child: Row(
                          children: [
                            FinampIcon(
                              36,
                              36,
                              overrideColor: ref.watch(finampSettingsProvider.isOffline)
                                  ? TextTheme.of(context).bodyMedium?.color?.withValues(alpha: 0.6)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ref.watch(packageNameProvider).value ?? AppLocalizations.of(context)!.finamp,
                                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    (settings?.isOffline ?? false)
                                        ? AppLocalizations.of(context)!.offlineMode
                                        : "${context.l10n.connectedTo} ${_connectedSourceNames(ref, context)}",
                                    style: Theme.of(context).textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (ref.watch(isDownloadingOrSyncingPollingProvider)) ...[
                                    SizedBox(height: 8),
                                    Text(
                                      context.l10n.connectionStateInfoString(
                                        ((ref.watch(FinampUserHelper.finampCurrentUserProvider)?.isLocal ?? false)
                                                ? switch (true) {
                                                    _ when downloadsService.syncBuffer.isRunning =>
                                                      ConnectionStateInfo.syncingLocal,
                                                    _ when downloadsService.downloadTaskQueue.isRunning =>
                                                      ConnectionStateInfo.downloadingLocal,
                                                    _ when downloadsService.deleteBuffer.isRunning =>
                                                      ConnectionStateInfo.deleting,
                                                    _ => ConnectionStateInfo.connectedLocal,
                                                  }
                                                : switch (true) {
                                                    _ when downloadsService.syncBuffer.isRunning =>
                                                      ConnectionStateInfo.syncing,
                                                    _ when downloadsService.downloadTaskQueue.isRunning =>
                                                      ConnectionStateInfo.downloading,
                                                    _ when downloadsService.deleteBuffer.isRunning =>
                                                      ConnectionStateInfo.deleting,
                                                    _ => ConnectionStateInfo.other,
                                                  })
                                            .name,
                                      ),
                                      style: TextStyle(fontStyle: FontStyle.italic),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const OfflineModeSwitchListTile(),
                      const OfflineModeStatusLabel(),
                      ListTile(
                        leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.file_download)),
                        title: Text(AppLocalizations.of(context)!.downloads),
                        onTap: () => Navigator.of(context).pushNamed(DownloadsScreen.routeName),
                      ),
                      ListTile(
                        leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.clock)),
                        title: Text(AppLocalizations.of(context)!.playbackHistory),
                        onTap: () => Navigator.of(context).pushNamed(PlaybackHistoryScreen.routeName),
                      ),
                      ListTile(
                        leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.auto_delete)),
                        title: Text(AppLocalizations.of(context)!.queuesScreen),
                        onTap: () => Navigator.of(context).pushNamed(QueueRestoreScreen.routeName),
                      ),
                      if (listSmart)
                        ListTile(
                          leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.bolt)),
                          title: Text(context.l10n.uiSmartPlaylists2),
                          onTap: () => Navigator.of(context).pushNamed(SmartPlaylistsScreen.routeName),
                        ),
                      if (listRadio)
                        ListTile(
                          leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(TablerIcons.radio)),
                          title: Text(AppLocalizations.of(context)!.radioStationsTitle),
                          onTap: () => Navigator.of(context).pushNamed(RadioScreen.routeName),
                        ),
                      const Divider(),
                    ]),
                  ),
                  // This causes an error when logging out if we show this widget
                  if (finampUserHelper.currentUser != null)
                    SliverList(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        return ViewListTile(view: finampUserHelper.currentUser!.views.values.elementAt(index));
                      }, childCount: finampUserHelper.currentUser!.views.length),
                    ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: SafeArea(
                      bottom: true,
                      top: false,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Divider(),
                            ListTile(
                              leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.warning)),
                              title: Text(AppLocalizations.of(context)!.logs),
                              onTap: () => Navigator.of(context).pushNamed(LogsScreen.routeName),
                            ),
                            ListTile(
                              leading: const Padding(padding: EdgeInsets.only(right: 16), child: Icon(Icons.settings)),
                              title: Text(AppLocalizations.of(context)!.settings),
                              onTap: () => Navigator.of(context).pushNamed(SettingsScreen.routeName),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

final packageNameProvider = FutureProvider((Ref ref) async {
  final info = await PackageInfo.fromPlatform();
  if (Platform.isLinux) {
    return info.appName.capitalize;
  }
  return info.appName;
});

enum ConnectionStateInfo { syncing, downloading, deleting, connectedLocal, syncingLocal, downloadingLocal, other }

String _connectedSourceNames(WidgetRef ref, BuildContext context) {
  final jellyfinName = ref.watch(currentServerInfoProvider).value?.publicServerInfo.serverName;
  if (jellyfinName != null) return jellyfinName;

  final sources = GetIt.instance<BackendRegistry>().configured.map((b) => b.config.name).toList();
  if (sources.isEmpty) return context.l10n.unknown;
  return sources.join(", ");
}
