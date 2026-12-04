import 'dart:async';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/components/SourcesSettingsScreen/dlna_discovery_list.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:diapason/services/web/web_server_preset.dart';
import 'package:diapason/utils/tv_focus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

({IconData icon, String label, String hint}) sourceKindPresentation(MediaSourceKind kind, [BuildContext? context]) =>
    switch (kind) {
      MediaSourceKind.jellyfin => (icon: TablerIcons.server, label: "Jellyfin", hint: "https://jellyfin.example.com"),
      MediaSourceKind.subsonic => (
        icon: TablerIcons.broadcast,
        label: "Subsonic / Navidrome",
        hint: "https://navidrome.example.com",
      ),
      MediaSourceKind.plex => (icon: TablerIcons.player_play, label: "Plex", hint: "http://192.168.1.10:32400"),
      MediaSourceKind.local => (
        icon: TablerIcons.folder,
        label: context == null ? "Local files" : AppLocalizations.of(context)!.sourceKindLocalFiles,
        hint: context == null ? "Choose a music folder" : AppLocalizations.of(context)!.sourceKindLocalHint,
      ),
      MediaSourceKind.mpd => (icon: TablerIcons.server_2, label: "MPD", hint: "localhost:6600"),
      MediaSourceKind.youtube => (icon: TablerIcons.brand_youtube, label: "YouTube", hint: ""),
      MediaSourceKind.dlna => (icon: TablerIcons.devices_pc, label: "DLNA / UPnP", hint: "192.168.1.10:8200"),
      MediaSourceKind.radio => (icon: TablerIcons.radio, label: "Radio", hint: ""),
    };

/// What the form needs from the app: an id for a new source and a way to try a connection.
class SourceProbe {
  const SourceProbe({required this.newId, required this.test});

  final String Function(MediaSourceKind kind) newId;
  final Future<bool> Function(MediaSourceConfig config) test;
}

class SourceForm extends StatefulWidget {
  const SourceForm({super.key, required this.kind, required this.onSaved, this.existing, this.saveLabel, this.probe});

  /// Stands in for the app's sources when the form must not touch them (the setup assistant's test mode).
  final SourceProbe? probe;

  final MediaSourceKind kind;

  final MediaSourceConfig? existing;

  final void Function(MediaSourceConfig config) onSaved;
  final String? saveLabel;

  @override
  State<SourceForm> createState() => _SourceFormState();
}

class _SourceFormState extends State<SourceForm> {
  final _formKey = GlobalKey<FormState>();

  /// A new source of the kind this web deployment is preset for starts from the preset's name and address.
  late final WebServerPreset? _preset = widget.existing == null && WebServerPreset.current?.kind == widget.kind
      ? WebServerPreset.current
      : null;

  late final _name = TextEditingController(text: widget.existing?.name ?? _preset?.name ?? "");
  late final _address = TextEditingController(text: widget.existing?.publicAddress ?? _preset?.url ?? "");
  late final _username = TextEditingController(text: widget.existing?.username ?? "");
  late final _password = TextEditingController(text: widget.existing?.password ?? "");
  late final _token = TextEditingController(text: widget.existing?.accessToken ?? "");
  late final _localNetworkAddress = TextEditingController(text: widget.existing?.localAddress ?? "");
  late bool _preferLocalNetwork = widget.existing?.preferLocalNetwork ?? false;
  late String _localPath = widget.existing?.localPath ?? "";

  late final _nameFocus = tvNavFocusNode(controller: _name);
  late final _addressFocus = tvNavFocusNode(controller: _address);
  late final _usernameFocus = tvNavFocusNode(controller: _username);
  late final _passwordFocus = tvNavFocusNode(controller: _password);
  late final _tokenFocus = tvNavFocusNode(controller: _token);
  late final _localNetworkAddressFocus = tvNavFocusNode(controller: _localNetworkAddress);

  bool _testing = false;

  bool? _reachable;

  /// On the TV the local network address stays folded away until asked for.
  late bool _showLocalAddress = widget.existing?.localAddress.isNotEmpty ?? false;

  bool get _isLocal => widget.kind == MediaSourceKind.local;
  bool get _isMpd => widget.kind == MediaSourceKind.mpd;
  bool get _isDlna => widget.kind == MediaSourceKind.dlna;

  /// The UDN of the server picked from discovery, kept in [MediaSourceConfig.userId].
  late String _dlnaUdn = widget.existing?.userId ?? "";

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _username.dispose();
    _password.dispose();
    _token.dispose();
    _localNetworkAddress.dispose();
    _nameFocus.dispose();
    _addressFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _tokenFocus.dispose();
    _localNetworkAddressFocus.dispose();
    super.dispose();
  }

  SourceProbe get _probe {
    final given = widget.probe;
    if (given != null) return given;
    final service = GetIt.instance<MediaSourceService>();
    return SourceProbe(newId: service.newSourceId, test: service.testConnection);
  }

  MediaSourceConfig _buildConfig() {
    final fallbackName = _isLocal
        ? (_localPath.split(RegExp(r"[/\\]")).lastWhere((s) => s.isNotEmpty, orElse: () => "Local"))
        : _isMpd
        ? "MPD (${_address.text.trim()})"
        : _isDlna
        ? "DLNA (${Uri.tryParse(_dlnaAddress(_address.text))?.host ?? _address.text.trim()})"
        : () {
            // Read the host once the scheme is there: "music.example" alone parses as a path.
            final host = Uri.tryParse(_normalizeUrl(_address.text))?.host ?? "";
            return host.isEmpty ? sourceKindPresentation(widget.kind).label : host;
          }();

    return MediaSourceConfig(
      sourceId: widget.existing?.sourceId ?? _probe.newId(widget.kind),
      kind: widget.kind,
      name: _name.text.trim().isEmpty ? fallbackName : _name.text.trim(),
      publicAddress: _isLocal
          ? ""
          : _isMpd
          ? _address.text.trim()
          : _isDlna
          ? _dlnaAddress(_address.text)
          : _normalizeUrl(_address.text),
      localAddress: _isLocal || _isDlna ? "" : _normalizeUrl(_localNetworkAddress.text),
      preferLocalNetwork: !_isLocal && !_isDlna && _preferLocalNetwork,
      isLocal: widget.existing?.isLocal ?? false,
      userId: _isDlna ? _dlnaUdn : (widget.existing?.userId ?? ""),
      username: _username.text.trim(),
      password: _password.text,
      accessToken: _token.text.trim(),
      localPath: _localPath,
      enabled: widget.existing?.enabled ?? true,
    );
  }

  /// DLNA servers live on the LAN and speak plain HTTP.
  static String _dlnaAddress(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.contains("://")) return text;
    return "http://$text";
  }

  static String _normalizeUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return url;
    if (!url.startsWith("http://") && !url.startsWith("https://")) url = "https://$url";
    while (url.endsWith("/")) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Future<void> _pickFolder() async {
    final path = await FilePicker.getDirectoryPath();
    if (path != null) setState(() => _localPath = path);
  }

  Future<void> _test() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _testing = true;
      _reachable = null;
    });
    final ok = await _probe.test(_buildConfig());
    if (!mounted) return;
    setState(() {
      _testing = false;
      _reachable = ok;
    });
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSaved(_buildConfig());
  }

  Widget _buildTv(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final presentation = sourceKindPresentation(widget.kind, context);
    final locked = _preset?.locked ?? false;
    final blocked = _isLocal && _localPath.isEmpty;
    const gap = SizedBox(height: 10);
    String? required(String? v, String message) => (v == null || v.trim().isEmpty) ? message : null;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isDlna) ...[
            DlnaDiscoveryList(
              selectedLocation: _address.text.trim(),
              onSelected: (device) => setState(() {
                _address.text = device.location.toString();
                if (_name.text.trim().isEmpty) _name.text = device.friendlyName;
                _dlnaUdn = device.udn;
                _reachable = null;
              }),
            ),
            gap,
          ],
          if (!_isLocal) ...[
            TvField(
              autofocus: true,
              label: _isDlna ? l10n.dlnaAddressLabel : l10n.sourceFormServerAddress,
              controller: _address,
              hint: presentation.hint,
              helper: _isDlna
                  ? l10n.dlnaAddressHelper
                  : locked
                  ? l10n.webServerLockedHelper
                  : null,
              readOnly: locked,
              keyboardType: TextInputType.url,
              validator: (v) => required(v, l10n.sourceFormServerAddressRequired),
            ),
            gap,
          ],
          if (widget.kind == MediaSourceKind.subsonic) ...[
            TvField(
              label: l10n.sourceFormUsername,
              controller: _username,
              validator: (v) => required(v, l10n.sourceFormUsernameRequired),
            ),
            gap,
            TvField(
              label: l10n.sourceFormPassword,
              controller: _password,
              obscure: true,
              helper: l10n.sourceFormPasswordHelper,
              validator: (v) => (v == null || v.isEmpty) ? l10n.sourceFormPasswordRequired : null,
            ),
            gap,
          ],
          if (widget.kind == MediaSourceKind.plex) ...[
            TvField(
              label: l10n.sourceFormPlexToken,
              controller: _token,
              helper: "X-Plex-Token",
              validator: (v) => required(v, l10n.sourceFormPlexTokenRequired),
            ),
            gap,
          ],
          if (_isMpd) ...[TvField(label: l10n.sourceFormPasswordOptional, controller: _password, obscure: true), gap],
          if (_isLocal || _isMpd) ...[
            TvRow(
              autofocus: _isLocal,
              icon: TablerIcons.folder,
              title: _localPath.isNotEmpty
                  ? _localPath
                  : _isMpd
                  ? l10n.sourceFormMusicDirectory
                  : presentation.hint,
              subtitle: _isMpd
                  ? l10n.sourceFormMusicDirectoryHelper
                  : blocked
                  ? l10n.sourceFormChooseFolder
                  : null,
              onPressed: () => unawaited(_pickFolder()),
            ),
            gap,
          ],
          TvField(label: l10n.sourceFormName, controller: _name, helper: l10n.sourceFormNameHelper),
          gap,
          if (!_isLocal && !_isMpd && !_isDlna) ...[
            TvRow(
              icon: TablerIcons.home,
              title: l10n.sourceFormLocalAddressOptional,
              subtitle: l10n.sourceFormLocalAddressSubtitle,
              trailing: _showLocalAddress ? TablerIcons.chevron_up : TablerIcons.chevron_down,
              onPressed: () => setState(() => _showLocalAddress = !_showLocalAddress),
            ),
            gap,
            if (_showLocalAddress) ...[
              TvField(
                label: l10n.sourceFormLocalAddress,
                controller: _localNetworkAddress,
                hint: "http://192.168.1.10:4533",
                keyboardType: TextInputType.url,
              ),
              gap,
              TvRow(
                icon: _preferLocalNetwork ? TablerIcons.square_check : TablerIcons.square,
                title: l10n.sourceFormPreferLocal,
                onPressed: () => setState(() => _preferLocalNetwork = !_preferLocalNetwork),
              ),
              gap,
            ],
          ],
          if (_testing || _reachable != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _testing
                  ? const TvLoading()
                  : Text(
                      _reachable! ? l10n.sourceFormConnected : l10n.sourceFormUnreachable,
                      textAlign: TextAlign.center,
                      style: TvStyle.body.copyWith(
                        color: _reachable!
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TvButton(
                icon: TablerIcons.plug_connected,
                label: l10n.sourceFormTest,
                onPressed: () {
                  if (!_testing && !blocked) unawaited(_test());
                },
              ),
              const SizedBox(width: 12),
              TvButton(
                icon: TablerIcons.check,
                label: widget.saveLabel ?? l10n.sourceFormSave,
                selected: !blocked,
                onPressed: () {
                  if (!blocked) _save();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (DeviceFormFactorDetector.current.isTv) return _buildTv(context);
    final presentation = sourceKindPresentation(widget.kind, context);

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            focusNode: _nameFocus,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.sourceFormName,
              helperText: AppLocalizations.of(context)!.sourceFormNameHelper,
            ),
          ),
          const SizedBox(height: 16.0),

          if (_isLocal) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(TablerIcons.folder),
              title: Text(_localPath.isEmpty ? presentation.hint : _localPath),
              trailing: const Icon(TablerIcons.dots),
              onTap: _pickFolder,
            ),
            if (_localPath.isEmpty)
              Text(
                AppLocalizations.of(context)!.sourceFormChooseFolder,
                style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12.0),
              ),
          ] else ...[
            if (_isDlna) ...[
              DlnaDiscoveryList(
                selectedLocation: _address.text.trim(),
                onSelected: (device) => setState(() {
                  _address.text = device.location.toString();
                  if (_name.text.trim().isEmpty) _name.text = device.friendlyName;
                  _dlnaUdn = device.udn;
                  _reachable = null;
                }),
              ),
              const SizedBox(height: 16.0),
            ],
            TextFormField(
              controller: _address,
              focusNode: _addressFocus,
              autocorrect: false,
              keyboardType: TextInputType.url,
              readOnly: _preset?.locked ?? false,
              decoration: InputDecoration(
                labelText: _isDlna
                    ? AppLocalizations.of(context)!.dlnaAddressLabel
                    : AppLocalizations.of(context)!.sourceFormServerAddress,
                hintText: presentation.hint,
                helperText: _isDlna
                    ? AppLocalizations.of(context)!.dlnaAddressHelper
                    : (_preset?.locked ?? false)
                    ? AppLocalizations.of(context)!.webServerLockedHelper
                    : null,
                helperMaxLines: 3,
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? AppLocalizations.of(context)!.sourceFormServerAddressRequired
                  : null,
            ),
            const SizedBox(height: 16.0),

            if (_isMpd) ...[
              TextFormField(
                controller: _password,
                focusNode: _passwordFocus,
                obscureText: true,
                decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sourceFormPasswordOptional),
              ),
              const SizedBox(height: 16.0),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(TablerIcons.folder),
                title: Text(_localPath.isEmpty ? AppLocalizations.of(context)!.sourceFormMusicDirectory : _localPath),
                subtitle: Text(AppLocalizations.of(context)!.sourceFormMusicDirectoryHelper),
                trailing: const Icon(TablerIcons.dots),
                onTap: _pickFolder,
              ),
            ],

            if (!_isMpd && !_isDlna)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(AppLocalizations.of(context)!.sourceFormLocalAddressOptional),
                subtitle: Text(AppLocalizations.of(context)!.sourceFormLocalAddressSubtitle),
                childrenPadding: const EdgeInsets.only(bottom: 8.0),
                children: [
                  TextFormField(
                    controller: _localNetworkAddress,
                    focusNode: _localNetworkAddressFocus,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)!.sourceFormLocalAddress,
                      hintText: "http://192.168.1.10:4533",
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _preferLocalNetwork,
                    title: Text(AppLocalizations.of(context)!.sourceFormPreferLocal),
                    onChanged: (value) => setState(() => _preferLocalNetwork = value ?? false),
                  ),
                ],
              ),
            const SizedBox(height: 8.0),

            if (widget.kind == MediaSourceKind.subsonic) ...[
              TextFormField(
                controller: _username,
                focusNode: _usernameFocus,
                autocorrect: false,
                decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sourceFormUsername),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? AppLocalizations.of(context)!.sourceFormUsernameRequired : null,
              ),
              const SizedBox(height: 16.0),
              TextFormField(
                controller: _password,
                focusNode: _passwordFocus,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)!.sourceFormPassword,
                  helperText: AppLocalizations.of(context)!.sourceFormPasswordHelper,
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? AppLocalizations.of(context)!.sourceFormPasswordRequired : null,
              ),
            ],

            if (widget.kind == MediaSourceKind.plex)
              TextFormField(
                controller: _token,
                focusNode: _tokenFocus,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)!.sourceFormPlexToken,
                  helperText: "X-Plex-Token",
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? AppLocalizations.of(context)!.sourceFormPlexTokenRequired : null,
              ),
          ],

          const SizedBox(height: 24.0),

          if (_reachable != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: Row(
                children: [
                  Icon(
                    _reachable! ? TablerIcons.circle_check : TablerIcons.alert_circle,
                    color: _reachable! ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8.0),
                  Expanded(
                    child: Text(
                      _reachable!
                          ? AppLocalizations.of(context)!.sourceFormConnected
                          : AppLocalizations.of(context)!.sourceFormUnreachable,
                    ),
                  ),
                ],
              ),
            ),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testing || (_isLocal && _localPath.isEmpty) ? null : _test,
                  icon: _testing
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(TablerIcons.plug_connected),
                  label: Text(AppLocalizations.of(context)!.sourceFormTest),
                ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: FilledButton(
                  onPressed: (_isLocal && _localPath.isEmpty) ? null : _save,
                  child: Text(widget.saveLabel ?? AppLocalizations.of(context)!.sourceFormSave),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
