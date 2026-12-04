import 'dart:async';
import 'package:diapason/components/LoginScreen/login_source_type_page.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/services/web/web_server_preset.dart';
import 'package:diapason/components/SettingsScreen/logout_list_tile.dart';
import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/menus/quick_connect_authorization_menu.dart';
import 'package:diapason/menus/server_sharing_menu.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/login_screen.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

enum _JellyfinSourceAction { reconnect, shareServer, quickConnectAuthorization }

enum _TvAction { edit, toggle, remove, reconnect, shareServer, quickConnectAuthorization, logOut }

class SourcesSettingsScreen extends StatefulWidget {
  const SourcesSettingsScreen({super.key});

  static const routeName = "/settings/sources";

  @override
  State<SourcesSettingsScreen> createState() => _SourcesSettingsScreenState();
}

class _SourcesSettingsScreenState extends State<SourcesSettingsScreen> {
  MediaSourceService get _service => GetIt.instance<MediaSourceService>();

  List<MediaSourceConfig> _sources = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => setState(() => _sources = _service.sources);

  bool get _hasJellyfinSource => _sources.any((s) => s.kind == MediaSourceKind.jellyfin);

  Future<void> _add() async {
    final offeredKinds = [
      if (!_hasJellyfinSource) MediaSourceKind.jellyfin,
      MediaSourceKind.subsonic,
      MediaSourceKind.plex,
      MediaSourceKind.local,
      MediaSourceKind.mpd,
      MediaSourceKind.dlna,
    ].where((kind) => kind.isAvailableHere).toList();
    // A locked web deployment only ever talks to its preset server.
    final preset = WebServerPreset.current;
    if (preset != null && preset.locked) offeredKinds.retainWhere((kind) => kind == preset.kind);

    final kind = DeviceFormFactorDetector.current.isTv
        ? await Navigator.of(context).push<MediaSourceKind>(
            MaterialPageRoute(
              builder: (context) => TvScreen(
                child: LoginSourceTypePage(
                  kinds: offeredKinds,
                  onKindSelected: (kind) => Navigator.of(context).pop(kind),
                ),
              ),
            ),
          )
        : await showAdaptiveModalSheet<MediaSourceKind>(
            context: context,
            builder: (context) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Text(
                      AppLocalizations.of(context)!.sourcesAddASource,
                      style: TextStyle(fontSize: 18.0, fontWeight: FontWeight.w500),
                    ),
                  ),
                  for (final kind in offeredKinds)
                    ListTile(
                      leading: Icon(sourceKindPresentation(kind, context).icon),
                      title: Text(sourceKindPresentation(kind, context).label),
                      onTap: () => Navigator.of(context).pop(kind),
                    ),
                ],
              ),
            ),
          );
    if (kind == null || !mounted) return;

    if (kind == MediaSourceKind.jellyfin) {
      await DesktopRouter.pushPage<void>(context, (context) => const LoginScreen(jellyfinOnly: true));
      await _service.syncJellyfinSource();
      if (!mounted) return;
      _refresh();
      return;
    }

    await DesktopRouter.pushPage<void>(context, (context) => EditSourceScreen(kind: kind));
    _refresh();
  }

  Future<void> _edit(MediaSourceConfig source) async {
    if (source.kind == MediaSourceKind.jellyfin) {
      await _showJellyfinSourceActions(source);
      return;
    }
    await DesktopRouter.pushPage<void>(context, (context) => EditSourceScreen(kind: source.kind, existing: source));
    _refresh();
  }

  Future<void> _showJellyfinSourceActions(MediaSourceConfig source) async {
    final action = await showAdaptiveModalSheet<_JellyfinSourceAction>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(source.name, style: const TextStyle(fontSize: 18.0, fontWeight: FontWeight.w500)),
            ),
            ListTile(
              leading: const Icon(TablerIcons.refresh),
              title: Text(AppLocalizations.of(context)!.sourcesReconnect),
              subtitle: Text(AppLocalizations.of(context)!.sourcesReconnectSubtitle),
              onTap: () => Navigator.of(context).pop(_JellyfinSourceAction.reconnect),
            ),
            ListTile(
              leading: const Icon(TablerIcons.access_point),
              title: Text(AppLocalizations.of(context)!.serverSharingMenuButtonTitle),
              onTap: () => Navigator.of(context).pop(_JellyfinSourceAction.shareServer),
            ),
            ListTile(
              leading: const Icon(TablerIcons.lock_bolt),
              title: Text(AppLocalizations.of(context)!.quickConnectAuthorizationMenuButtonTitle),
              onTap: () => Navigator.of(context).pop(_JellyfinSourceAction.quickConnectAuthorization),
            ),
            const Divider(),
            const LogoutListTile(),
          ],
        ),
      ),
    );
    await _runJellyfinAction(action);
  }

  Future<void> _runJellyfinAction(_JellyfinSourceAction? action) async {
    if (!mounted) return;

    switch (action) {
      case _JellyfinSourceAction.reconnect:
        await Navigator.of(
          context,
        ).push<void>(MaterialPageRoute(builder: (context) => const LoginScreen(jellyfinOnly: true)));
        await _service.syncJellyfinSource();
        if (!mounted) return;
        _refresh();
      case _JellyfinSourceAction.shareServer:
        await showServerSharingPanel(context: context);
      case _JellyfinSourceAction.quickConnectAuthorization:
        await showQuickConnectAuthorizationMenu(context: context);
      case null:
    }
  }

  /// What can be done with an account, on the TV: one list rather than a switch and buttons beside it.
  Future<void> _tvActions(MediaSourceConfig source) async {
    final l10n = AppLocalizations.of(context)!;
    final jellyfin = source.kind == MediaSourceKind.jellyfin;
    final offline = FinampSettingsHelper.finampSettings.isOffline;
    final action = await showTvChoices<_TvAction>(
      context,
      title: source.name,
      choices: [
        if (jellyfin) ...[
          (icon: TablerIcons.refresh, label: l10n.sourcesReconnect, value: _TvAction.reconnect),
          (icon: TablerIcons.access_point, label: l10n.serverSharingMenuButtonTitle, value: _TvAction.shareServer),
          (
            icon: TablerIcons.lock_bolt,
            label: l10n.quickConnectAuthorizationMenuButtonTitle,
            value: _TvAction.quickConnectAuthorization,
          ),
        ] else
          (icon: TablerIcons.edit, label: l10n.tvEdit, value: _TvAction.edit),
        (
          icon: source.enabled ? TablerIcons.eye_off : TablerIcons.eye,
          label: source.enabled ? l10n.tvTurnOff : l10n.tvTurnOn,
          value: _TvAction.toggle,
        ),
        if (jellyfin && !offline) (icon: TablerIcons.logout, label: l10n.logOut, value: _TvAction.logOut),
        (icon: TablerIcons.trash, label: l10n.sourcesRemove, value: _TvAction.remove),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _TvAction.edit:
        await _edit(source);
      case _TvAction.toggle:
        await _setEnabled(source, !source.enabled);
      case _TvAction.remove:
        await _remove(source);
      case _TvAction.reconnect:
        await _runJellyfinAction(_JellyfinSourceAction.reconnect);
      case _TvAction.shareServer:
        await _runJellyfinAction(_JellyfinSourceAction.shareServer);
      case _TvAction.quickConnectAuthorization:
        await _runJellyfinAction(_JellyfinSourceAction.quickConnectAuthorization);
      case _TvAction.logOut:
        if (await showTvConfirm(context, title: l10n.areYouSure, confirm: l10n.logOut) && mounted) {
          await logOutAndRestart(context);
        }
    }
  }

  Widget _buildTv(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return TvScreen(
      child: TvFormPage(
        title: l10n.sourcesTitle,
        subtitle: _sources.isEmpty ? l10n.sourcesEmpty : null,
        children: [
          for (final (i, source) in _sources.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TvRow(
                autofocus: i == 0,
                icon: sourceKindPresentation(source.kind, context).icon,
                title: source.name,
                subtitle: [
                  if (!source.enabled) l10n.uiOff,
                  sourceKindPresentation(source.kind, context).label,
                  source.kind == MediaSourceKind.local ? source.localPath : source.baseUrl,
                ].where((s) => s.isNotEmpty).join(" · "),
                trailing: source.enabled ? TablerIcons.circle_check : TablerIcons.circle_off,
                onPressed: () => unawaited(_tvActions(source)),
              ),
            ),
          const SizedBox(height: 10),
          Center(
            child: TvButton(
              autofocus: _sources.isEmpty,
              icon: TablerIcons.plus,
              label: l10n.sourcesAddSource,
              onPressed: () => unawaited(_add()),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _remove(MediaSourceConfig source) async {
    if (DeviceFormFactorDetector.current.isTv) {
      final l10n = AppLocalizations.of(context)!;
      final confirmed = await showTvConfirm(
        context,
        title: l10n.sourcesRemoveTitle(source.name),
        message: l10n.sourcesRemoveBody,
        confirm: l10n.sourcesRemove,
      );
      if (!confirmed) return;
      await _service.removeSource(source.sourceId);
      _refresh();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.sourcesRemoveTitle(source.name)),
        content: Text(AppLocalizations.of(context)!.sourcesRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context)!.sourcesCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context)!.sourcesRemove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _service.removeSource(source.sourceId);
    _refresh();
  }

  Future<void> _setEnabled(MediaSourceConfig source, bool enabled) async {
    source.enabled = enabled;
    await _service.updateSource(source);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (DeviceFormFactorDetector.current.isTv) return _buildTv(context);
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.sourcesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(TablerIcons.plus),
        label: Text(AppLocalizations.of(context)!.sourcesAddSource),
      ),
      body: _sources.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: Text(AppLocalizations.of(context)!.sourcesEmpty, textAlign: TextAlign.center),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88.0),
              itemCount: _sources.length,
              itemBuilder: (context, index) {
                final source = _sources[index];
                final presentation = sourceKindPresentation(source.kind, context);
                final subtitle = source.kind == MediaSourceKind.local ? source.localPath : source.baseUrl;

                return ListTile(
                  leading: Icon(presentation.icon),
                  title: Text(source.name),
                  subtitle: Text(
                    subtitle.isEmpty ? presentation.label : "${presentation.label} · $subtitle",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _edit(source),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(value: source.enabled, onChanged: (value) => _setEnabled(source, value)),
                      IconButton(
                        icon: const Icon(TablerIcons.trash),
                        onPressed: () => _remove(source),
                        tooltip: AppLocalizations.of(context)!.sourcesRemove,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class EditSourceScreen extends StatelessWidget {
  const EditSourceScreen({super.key, required this.kind, this.existing});

  final MediaSourceKind kind;
  final MediaSourceConfig? existing;

  @override
  Widget build(BuildContext context) {
    final presentation = sourceKindPresentation(kind, context);
    final title = existing == null ? AppLocalizations.of(context)!.sourcesAddKind(presentation.label) : existing!.name;
    final form = SourceForm(
      kind: kind,
      existing: existing,
      saveLabel: existing == null
          ? AppLocalizations.of(context)!.sourcesAdd
          : AppLocalizations.of(context)!.sourcesSave,
      onSaved: (config) async {
        final service = GetIt.instance<MediaSourceService>();
        if (existing == null) {
          await service.addSource(config);
        } else {
          await service.updateSource(config);
        }
        if (context.mounted) Navigator.of(context).pop();
      },
    );
    if (DeviceFormFactorDetector.current.isTv) {
      return TvScreen(
        child: TvFormPage(title: title, children: [form]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(padding: const EdgeInsets.all(16.0), child: form),
    );
  }
}
