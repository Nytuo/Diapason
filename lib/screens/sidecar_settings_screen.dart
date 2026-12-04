import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/utils/platform.dart';

import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/sidecar/local_file_upload.dart';
import 'package:diapason/services/sidecar/sidecar_client.dart';
import 'package:diapason/services/youtube/youtube_availability.dart';
import 'package:diapason/services/sidecar/sidecar_discovery_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

class SidecarSettingsScreen extends ConsumerStatefulWidget {
  const SidecarSettingsScreen({super.key});

  static const routeName = "/settings/sidecar";

  @override
  ConsumerState<SidecarSettingsScreen> createState() => _SidecarSettingsScreenState();
}

class _SidecarSettingsScreenState extends ConsumerState<SidecarSettingsScreen> {
  late final _url = TextEditingController(text: FinampSettingsHelper.finampSettings.sidecarUrl);
  late final _localUrl = TextEditingController(text: FinampSettingsHelper.finampSettings.sidecarLocalUrl);
  late final _token = TextEditingController(text: FinampSettingsHelper.finampSettings.sidecarToken);
  final _discovery = SidecarDiscoveryService();

  SidecarClient get _client => GetIt.instance<SidecarClient>();

  bool _showToken = false;
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;
  SidecarCapabilities? _caps;
  String? _uploadStatus;

  @override
  void initState() {
    super.initState();
    _discovery.devices.addListener(_onDevicesChanged);
    _discovery.start();
    _refreshCapabilities();
  }

  Future<void> _refreshCapabilities() async {
    final caps = await _client.capabilities();
    // The server can say how to reach it from outside the home network; take it if none was set.
    final publicUrl = caps.publicUrl;
    if (mounted && publicUrl != null && _url.text.trim().isEmpty) {
      _url.text = publicUrl;
      FinampSetters.setSidecarUrl(publicUrl);
    }
    if (mounted) setState(() => _caps = caps);
    // The YouTube tab appears or disappears with what the sidecar can do.
    await GetIt.instance<YouTubeAvailability>().refresh();
  }

  Future<void> _testConnection() async {
    _save(quiet: true);
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final caps = await _client.capabilities();
    final problem = caps.problem;
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = problem == null;
      _caps = caps;
      _testResult =
          problem ??
          (caps.ytdlp
              ? AppLocalizations.of(
                      context,
                    )!.sidecarConnectedYtdlp(caps.ytdlpVersion ?? AppLocalizations.of(context)!.sidecarUnknownVersion) +
                    (caps.jsRuntime == null ? AppLocalizations.of(context)!.sidecarNoJsRuntime : "")
              : AppLocalizations.of(context)!.sidecarConnectedYtdlpOff);
    });
    await GetIt.instance<YouTubeAvailability>().refresh();
  }

  Future<void> _pickAndUpload() async {
    _save(quiet: true);
    if (!_client.isConfigured) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sidecarSetAddress)));
      return;
    }
    final summary = await LocalFileUpload.pickAndUpload(
      onProgress: (done, total, name) {
        if (!mounted) return;
        setState(
          () => _uploadStatus = done >= total
              ? null
              : AppLocalizations.of(context)!.sidecarUploadingProgress(done + 1, total, name),
        );
      },
    );
    if (!mounted) return;
    setState(() => _uploadStatus = null);
    if (summary == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(summary.failures.isEmpty ? summary.message : "${summary.message}\n${summary.failures.first}"),
      ),
    );
  }

  void _onDevicesChanged() => setState(() {});

  @override
  void dispose() {
    _discovery.devices.removeListener(_onDevicesChanged);
    _discovery.stop();
    _url.dispose();
    _localUrl.dispose();
    _token.dispose();
    super.dispose();
  }

  static String _trimSlash(String value) {
    var url = value.trim();
    while (url.endsWith("/")) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  void _save({bool quiet = false}) {
    _url.text = _trimSlash(_url.text);
    _localUrl.text = _trimSlash(_localUrl.text);
    FinampSetters.setSidecarUrl(_url.text);
    FinampSetters.setSidecarLocalUrl(_localUrl.text);
    FinampSetters.setSidecarToken(_token.text.trim());
    if (!quiet) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sidecarSaved)));
      _refreshCapabilities();
    }
    setState(() {});
  }

  Future<void> _useDiscovered(DiscoveredSidecar device) async {
    final messenger = ScaffoldMessenger.of(context);
    // What was found over mDNS is the home-network address. An older setup stored it as the only address; it is
    // the local one now, and the remote one is left for the server to offer (or the user to type).
    _localUrl.text = device.baseUrl;
    if (_url.text.trim() == device.baseUrl) _url.text = "";
    FinampSetters.setSidecarEnabled(true);

    if (!device.canPair) {
      _save();
      messenger.showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sidecarUsing(device.name))));
      return;
    }

    try {
      final paired = await _client.pair(device.baseUrl, "Diapason on ${_deviceName()}");
      _token.text = paired.token;
      final publicUrl = paired.publicUrl;
      if (publicUrl != null && _url.text.trim().isEmpty) _url.text = publicUrl;
      if (!mounted) return;
      _save(quiet: true);
      _refreshCapabilities();
      messenger.showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sidecarPaired(device.name))));
    } on SidecarException catch (e) {
      if (!mounted) return;
      _save(quiet: true);
      messenger.showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.sidecarPasteTokenInstead(e.message))),
      );
    }
  }

  static String _deviceName() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return Platform.operatingSystem;
    }
  }

  Future<void> _allowAnotherDevice() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    try {
      await _client.openPairing();
      messenger.showSnackBar(SnackBar(content: Text(l10n.sidecarPairingOpen)));
    } on SidecarException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = SidecarNetworkPolicy.fromName(ref.watch(finampSettingsProvider.sidecarNetworkPolicy));

    final proxy = ref.watch(finampSettingsProvider.sidecarYtProxy);

    final url = _url.text.trim();
    final localUrl = _localUrl.text.trim();
    final hasAddress = url.isNotEmpty || localUrl.isNotEmpty;
    final allowInsecure = ref.watch(finampSettingsProvider.sidecarAllowInsecure);
    // With both addresses set, one that the policy blocks only costs the fallback, not the whole feature.
    final reasons = [
      if (url.isNotEmpty) SidecarClient.blockReason(url, policy, allowInsecure: allowInsecure),
      if (localUrl.isNotEmpty) SidecarClient.blockReason(localUrl, policy, allowInsecure: allowInsecure),
    ];
    final blockReason = reasons.isNotEmpty && reasons.every((r) => r != null) ? reasons.first : null;
    final partialBlock = blockReason == null ? reasons.nonNulls.firstOrNull : null;
    final cleartext = url.startsWith("http://") && blockReason == null;
    final host = Uri.tryParse(url)?.host ?? "";
    // Plain HTTP to a name that doesn't look private: offer the "already secure" escape hatch.
    final offerInsecure = url.startsWith("http://") && host.isNotEmpty && !SidecarClient.isPrivateHost(host);

    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.sidecarTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Text(AppLocalizations.of(context)!.sidecarIntro),
          const SizedBox(height: 16.0),

          if (_discovery.devices.value.isNotEmpty) ...[
            Text(AppLocalizations.of(context)!.sidecarFoundOnNetwork, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4.0),
            for (final device in _discovery.devices.value)
              Card(
                margin: const EdgeInsets.only(bottom: 8.0),
                child: ListTile(
                  leading: Icon(device.canPair ? TablerIcons.link : TablerIcons.server),
                  title: Text(device.name),
                  subtitle: Text(
                    device.canPair ? AppLocalizations.of(context)!.sidecarOneTapPair(device.baseUrl) : device.baseUrl,
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => _useDiscovered(device),
                    child: Text(
                      device.canPair
                          ? AppLocalizations.of(context)!.sidecarPair
                          : AppLocalizations.of(context)!.sidecarUse,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8.0),
          ] else if (_discovery.isDiscovering)
            Padding(
              padding: const EdgeInsets.only(bottom: 16.0),
              child: Row(
                children: [
                  const SizedBox(width: 16.0, height: 16.0, child: CircularProgressIndicator(strokeWidth: 2.0)),
                  const SizedBox(width: 12.0),
                  Text(AppLocalizations.of(context)!.sidecarLooking, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),

          TextField(
            controller: _url,
            autocorrect: false,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.sidecarRemoteAddress,
              hintText: "https://music.example.com",
              helperText: AppLocalizations.of(context)!.sidecarRemoteHelper,
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 16.0),
          TextField(
            controller: _localUrl,
            autocorrect: false,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.sidecarLocalAddress,
              hintText: "http://music.local:8688",
              helperText: AppLocalizations.of(context)!.sidecarLocalHelper,
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 16.0),
          TextField(
            controller: _token,
            obscureText: !_showToken,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.sidecarToken,
              suffixIcon: IconButton(
                icon: Icon(_showToken ? TablerIcons.eye_off : TablerIcons.eye),
                onPressed: () => setState(() => _showToken = !_showToken),
              ),
            ),
          ),
          const SizedBox(height: 24.0),

          Text(AppLocalizations.of(context)!.sidecarWhereMayUpload, style: Theme.of(context).textTheme.titleSmall),
          RadioListTile<SidecarNetworkPolicy>(
            contentPadding: EdgeInsets.zero,
            value: SidecarNetworkPolicy.local,
            groupValue: policy,
            title: Text(AppLocalizations.of(context)!.sidecarLocalOnly),
            subtitle: Text(AppLocalizations.of(context)!.sidecarLocalOnlySubtitle),
            onChanged: (value) => FinampSetters.setSidecarNetworkPolicy(value!.name),
          ),
          RadioListTile<SidecarNetworkPolicy>(
            contentPadding: EdgeInsets.zero,
            value: SidecarNetworkPolicy.internet,
            groupValue: policy,
            title: Text(AppLocalizations.of(context)!.sidecarAnywhere),
            subtitle: Text(AppLocalizations.of(context)!.sidecarAnywhereSubtitle),
            onChanged: (value) => FinampSetters.setSidecarNetworkPolicy(value!.name),
          ),

          if (blockReason != null)
            _notice(TablerIcons.alert_triangle, blockReason, Theme.of(context).colorScheme.error)
          else if (partialBlock != null)
            _notice(
              TablerIcons.alert_triangle,
              AppLocalizations.of(context)!.sidecarPartialBlock(partialBlock),
              Theme.of(context).colorScheme.tertiary,
            )
          else if (cleartext)
            _notice(
              TablerIcons.lock_open,
              AppLocalizations.of(context)!.sidecarCleartext,
              Theme.of(context).colorScheme.tertiary,
            ),
          if (offerInsecure)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(AppLocalizations.of(context)!.sidecarAlreadySecure),
              subtitle: Text(AppLocalizations.of(context)!.sidecarAlreadySecureSubtitle),
              value: allowInsecure,
              onChanged: (value) => FinampSetters.setSidecarAllowInsecure(value),
            ),

          const SizedBox(height: 24.0),
          Row(
            children: [
              Expanded(
                child: FilledButton(onPressed: _save, child: Text(AppLocalizations.of(context)!.sidecarSave)),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: OutlinedButton(
                  onPressed: _testing ? null : _testConnection,
                  child: _testing
                      ? const SizedBox(width: 16.0, height: 16.0, child: CircularProgressIndicator(strokeWidth: 2.0))
                      : Text(AppLocalizations.of(context)!.sidecarTestConnection),
                ),
              ),
            ],
          ),
          if (_testResult != null)
            _notice(
              _testOk ? TablerIcons.circle_check : TablerIcons.circle_x,
              _testResult!,
              _testOk ? Colors.green : Theme.of(context).colorScheme.error,
            ),

          if (_client.isConfigured && (_caps?.pairing ?? false)) ...[
            const SizedBox(height: 8.0),
            TextButton.icon(
              onPressed: _allowAnotherDevice,
              icon: const Icon(TablerIcons.device_mobile_plus),
              label: Text(AppLocalizations.of(context)!.sidecarAllowPairing),
            ),
          ],

          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(AppLocalizations.of(context)!.sidecarWifiOnly),
            subtitle: Text(AppLocalizations.of(context)!.sidecarWifiOnlySubtitle),
            value: ref.watch(finampSettingsProvider.sidecarWifiOnly),
            onChanged: (value) => FinampSetters.setSidecarWifiOnly(value),
          ),

          const SizedBox(height: 32.0),
          Text(AppLocalizations.of(context)!.sidecarFromDevice, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4.0),
          Text(AppLocalizations.of(context)!.sidecarFromDeviceBody),
          const SizedBox(height: 8.0),
          OutlinedButton.icon(
            onPressed: _uploadStatus != null || blockReason != null || !hasAddress ? null : _pickAndUpload,
            icon: const Icon(TablerIcons.upload),
            label: Text(AppLocalizations.of(context)!.sidecarChooseFiles),
          ),
          if (_uploadStatus != null) ...[
            const SizedBox(height: 8.0),
            const LinearProgressIndicator(),
            const SizedBox(height: 4.0),
            Text(
              _uploadStatus!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],

          const SizedBox(height: 32.0),
          Text(AppLocalizations.of(context)!.sidecarYoutubeSection, style: Theme.of(context).textTheme.titleSmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(AppLocalizations.of(context)!.sidecarYoutubeSwitch),
            subtitle: Text(
              _caps == null || (_caps!.reachable && _caps!.ytdlp)
                  ? AppLocalizations.of(context)!.sidecarYoutubeOk
                  : !_caps!.reachable
                  ? AppLocalizations.of(
                      context,
                    )!.sidecarYoutubeUnavailable(_caps!.problem ?? AppLocalizations.of(context)!.sidecarUnreachable)
                  : AppLocalizations.of(context)!.sidecarYoutubeOff,
            ),
            value: proxy,
            onChanged: blockReason == null && hasAddress
                ? (value) async {
                    FinampSetters.setSidecarYtProxy(value);
                    await GetIt.instance<YouTubeAvailability>().refresh();
                  }
                : null,
          ),
          const SizedBox(height: 16.0),
        ],
      ),
    );
  }

  Widget _notice(IconData icon, String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 12.0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 8.0),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
