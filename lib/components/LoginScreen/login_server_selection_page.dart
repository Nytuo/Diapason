import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/components/Buttons/cta_medium.dart';
import 'package:diapason/components/Buttons/simple_button.dart';
import 'package:diapason/components/finamp_icon.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/menus/client_certificate_authentication_menu.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/client_certificate_installer.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/jellyfin_api_helper.dart';
import 'package:diapason/services/server_client_discovery_service.dart';
import 'package:diapason/services/web/web_server_preset.dart';
import 'package:diapason/models/media_source.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' show ClientException;
import 'package:logging/logging.dart';

import 'login_flow.dart';

class LoginServerSelectionPage extends ConsumerStatefulWidget {
  static const routeName = "login/server-selection";

  final ServerState serverState;
  final void Function(PublicSystemInfoResult server, String baseUrl)? onServerSelected;

  const LoginServerSelectionPage({super.key, required this.serverState, this.onServerSelected});

  @override
  ConsumerState<LoginServerSelectionPage> createState() => _LoginServerSelectionPageState();
}

class _LoginServerSelectionPageState extends ConsumerState<LoginServerSelectionPage> {
  static final _loginServerSelectionPageLogger = Logger("LoginServerSelectionPage");

  final jellyfinApiHelper = GetIt.instance<JellyfinApiHelper>();
  final formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();

    widget.serverState.updateCallback = () {
      if (mounted) {
        setState(() {});
      }
    };

    final preset = WebServerPreset.current;
    if (preset != null && preset.kind == MediaSourceKind.jellyfin && widget.serverState.baseUrl == null) {
      widget.serverState.baseUrl = preset.url;
      widget.serverState.onBaseUrlChanged(preset.url);
    }

    _startDiscovery();
  }

  void _startDiscovery() {
    widget.serverState.clientDiscoveryHandler.discoverServers((ClientDiscoveryResponse response) async {
      _loginServerSelectionPageLogger.fine("Found server '${response.name}' at ${response.address}");

      final serverUrl = Uri.parse(response.address!);
      final PublicSystemInfoResult? serverInfo;
      try {
        serverInfo = await jellyfinApiHelper.loadCustomServerPublicInfo(serverUrl);
      } catch (error) {
        if (ClientCertificateInstaller.isSupported &&
            error is ClientException &&
            error.message.contains("TLSV1_ALERT_CERTIFICATE_REQUIRED")) {
          _loginServerSelectionPageLogger.info(
            "Discovered server '${response.name}' at ${response.address} requires an mTLS client certificate",
          );
          if (mounted && !widget.serverState.clientCertificateRequired) {
            setState(() {
              widget.serverState.clientCertificateRequired = true;
            });
          }
        } else {
          _loginServerSelectionPageLogger.severe(
            "Failed to load public server info for discovered server '${response.name}' at ${response.address}: $error",
          );
        }
        return;
      }
      _loginServerSelectionPageLogger.fine("Server info from ${response.address}: ${serverInfo?.toJson()}");
      if (serverInfo != null && mounted) {
        if (serverInfo.serverName == null) {
          serverInfo.serverName = response.name;
        } else if (serverInfo.serverName != response.name) {
          serverInfo.serverName = "${serverInfo.serverName} (${response.name})";
          serverInfo.localAddress = response.address ?? response.endpointAddress ?? serverInfo.localAddress;
        }
        // no need to filter duplicates, we're using a map
        setState(() {
          widget.serverState.discoveredServers[serverUrl] = serverInfo!;
        });
      }
    });
  }

  /// Discards the current discovery handler and starts over with a fresh socket.
  /// The old socket can end up in a broken state after the app was backgrounded, e.g. while picking a certificate file,
  /// and servers that responded before a certificate was installed need to be probed again either way.
  void _restartDiscovery() {
    widget.serverState.clientDiscoveryHandler.dispose();
    widget.serverState.clientDiscoveryHandler = JellyfinServerClientDiscovery();
    _startDiscovery();
  }

  @override
  void deactivate() {
    widget.serverState.clientDiscoveryHandler.dispose();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final clientCertificate = ref.watch(finampSettingsProvider.clientCertificate);
    final isClientCertificateInstalled = clientCertificate != null;
    if (DeviceFormFactorDetector.current.isTv) return _buildTv(context, isClientCertificateInstalled);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32.0),
      child: Center(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 32.0, bottom: 20.0),
              child: Hero(tag: "finamp_logo", child: FinampIcon(75, 75)),
            ),
            Text(
              AppLocalizations.of(context)!.loginFlowServerSelectionHeading,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 20.0, bottom: 12.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SimpleButton(
                  icon: TablerIcons.chevron_left,
                  text: AppLocalizations.of(context)!.back,
                  onPressed: () {
                    widget.serverState.manualServer = null;
                    popLoginStep(context);
                  },
                ),
              ),
            ),
            _buildServerUrlInput(context),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 95.0),
              child: Column(
                children: [
                  if (widget.serverState.manualServer != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12.0),
                      child: JellyfinServerSelectionWidget(
                        baseUrl: widget.serverState.baseUrl,
                        serverInfo: widget.serverState.manualServer,
                        onPressed: () {
                          widget.onServerSelected?.call(widget.serverState.manualServer!, widget.serverState.baseUrl!);
                        },
                      ),
                    ),
                  if (isClientCertificateInstalled)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12.0),
                      child: CTAMedium(
                        text: AppLocalizations.of(context)!.clientCertificateInstalled,
                        icon: TablerIcons.certificate,
                        onPressed: () => showClientCertificateMenu(context: context),
                        minWidth: 0,
                      ),
                    )
                  else if (widget.serverState.clientCertificateRequired)
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                          child: Text(
                            AppLocalizations.of(context)!.clientCertificateRequired,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CTAMedium(
                              text: AppLocalizations.of(context)!.importClientCertificate,
                              icon: TablerIcons.certificate,
                              onPressed: () => showClientCertificateMenu(
                                context: context,
                                onImported: () {
                                  _restartDiscovery();
                                  final baseUrl = widget.serverState.baseUrl;
                                  if (baseUrl != null) {
                                    widget.serverState.onBaseUrlChanged(baseUrl);
                                  }
                                },
                              ),
                              minWidth: 0,
                            ),
                          ],
                        ),
                      ],
                    ),
                  if (widget.serverState.baseUrlToTest != null && widget.serverState.manualServer == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Padding(padding: EdgeInsets.all(4.0), child: CircularProgressIndicator()),
                          const SizedBox(width: 8.0),
                          Text(
                            AppLocalizations.of(context)!.connectingToServer,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            // Browsers can't broadcast on the local network, so there's nothing to scan for on the web.
            if (!kIsWeb) ...[
              Padding(
                padding: const EdgeInsets.only(top: 20.0, bottom: 16.0),
                child: Text(
                  AppLocalizations.of(context)!.loginFlowLocalNetworkServers,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              SizedBox(
                height: 180,
                child: ListView.builder(
                  shrinkWrap: true,
                  clipBehavior: Clip.antiAlias,
                  itemCount: widget.serverState.discoveredServers.length + 1,
                  itemBuilder: (context, index) {
                    if (index < widget.serverState.discoveredServers.length) {
                      // get key and value
                      final entry = widget.serverState.discoveredServers.entries.elementAt(index);
                      final serverUrl = entry.key;
                      final serverInfo = entry.value;
                      return Padding(
                        key: ValueKey(serverUrl),
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: JellyfinServerSelectionWidget(
                          baseUrl: null,
                          serverInfo: serverInfo,
                          onPressed: () {
                            widget.onServerSelected?.call(serverInfo, serverUrl.toString());
                          },
                        ),
                      );
                    } else {
                      // show loading indicator below list of discovered servers
                      return Padding(
                        padding: const EdgeInsets.only(top: 12.0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(4.0),
                              child: SizedBox(
                                height: 20.0,
                                width: 20.0,
                                child: CircularProgressIndicator(strokeWidth: 2.0),
                              ),
                            ),
                            const SizedBox(width: 8.0),
                            Text(
                              AppLocalizations.of(context)!.loginFlowLocalNetworkServersScanningForServers,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _onUrlChanged(String value) {
    widget.serverState.manualServer = null;
    widget.serverState.baseUrl = value;
    if (formKey.currentState?.validate() ?? false) {
      widget.serverState.onBaseUrlChanged(value);
    }
  }

  void _importCertificate() => showClientCertificateMenu(
    context: context,
    onImported: () {
      _restartDiscovery();
      final baseUrl = widget.serverState.baseUrl;
      if (baseUrl != null) {
        widget.serverState.onBaseUrlChanged(baseUrl);
      }
    },
  );

  Widget _buildTv(BuildContext context, bool certificateInstalled) {
    final l10n = AppLocalizations.of(context)!;
    final state = widget.serverState;
    final manual = state.manualServer;
    Widget server(PublicSystemInfoResult info, String url, {Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.only(top: 8),
      child: TvRow(
        leading: Image.asset('images/jellyfin-icon-transparent.png', width: 28, height: 28),
        title: info.serverName ?? url,
        subtitle: "v${info.version} · $url",
        trailing: TablerIcons.chevron_right,
        onPressed: () => widget.onServerSelected?.call(info, url),
      ),
    );

    return TvFormPage(
      title: l10n.loginFlowServerSelectionHeading,
      children: [
        Form(
          key: formKey,
          child: TvField(
            autofocus: true,
            label: l10n.serverUrl,
            hint: l10n.serverUrlHint,
            initialValue: state.baseUrl,
            readOnly: WebServerPreset.current?.locked ?? false,
            keyboardType: TextInputType.url,
            onChanged: _onUrlChanged,
            validator: (value) => (value?.isEmpty ?? false) ? l10n.emptyServerUrl : null,
            onSaved: (value) => state.baseUrl = value,
          ),
        ),
        if (manual != null) server(manual, state.baseUrl!),
        if (state.baseUrlToTest != null && manual == null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(l10n.connectingToServer, textAlign: TextAlign.center, style: TvStyle.caption),
          ),
        if (certificateInstalled || state.clientCertificateRequired)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TvRow(
              icon: TablerIcons.certificate,
              title: certificateInstalled ? l10n.clientCertificateInstalled : l10n.importClientCertificate,
              subtitle: certificateInstalled ? null : l10n.clientCertificateRequired,
              onPressed: certificateInstalled ? () => showClientCertificateMenu(context: context) : _importCertificate,
            ),
          ),
        if (!kIsWeb) ...[
          const SizedBox(height: 22),
          Text(l10n.loginFlowLocalNetworkServers, style: TvStyle.heading),
          for (final entry in state.discoveredServers.entries)
            server(entry.value, entry.key.toString(), key: ValueKey(entry.key)),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(l10n.loginFlowLocalNetworkServersScanningForServers, style: TvStyle.caption),
          ),
        ],
        const SizedBox(height: 18),
        Center(
          child: TvButton(
            icon: TablerIcons.chevron_left,
            label: l10n.back,
            size: 36,
            onPressed: () {
              state.manualServer = null;
              popLoginStep(context);
            },
          ),
        ),
      ],
    );
  }

  Form _buildServerUrlInput(BuildContext context) {
    // This variable is for handling shifting focus when the user presses submit.
    // https://stackoverflow.com/questions/52150677/how-to-shift-focus-to-next-textfield-in-flutter
    final node = FocusScope.of(context);

    InputDecoration inputFieldDecoration(String placeholder) {
      return InputDecoration(
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
        label: Text(placeholder),
        floatingLabelBehavior: FloatingLabelBehavior.never,
        border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(16)),
        suffixIcon: IconButton(
          color: Theme.of(context).iconTheme.color,
          icon: const Icon(Icons.info),
          tooltip: AppLocalizations.of(context)!.serverUrlInfoButtonTooltip,
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              content: Text(AppLocalizations.of(context)!.internalExternalIpExplanation),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(MaterialLocalizations.of(context).okButtonLabel),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Form(
      key: formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
              child: Text(AppLocalizations.of(context)!.serverUrl, textAlign: TextAlign.start),
            ),
            TextFormField(
              autocorrect: false,
              keyboardType: TextInputType.url,
              autofillHints: const [AutofillHints.url],
              initialValue: widget.serverState.baseUrl,
              readOnly: WebServerPreset.current?.locked ?? false,
              decoration: inputFieldDecoration(AppLocalizations.of(context)!.serverUrlHint),
              textInputAction: TextInputAction.next,
              onEditingComplete: () => node.nextFocus(),
              onChanged: (value) async {
                widget.serverState.manualServer = null;
                widget.serverState.baseUrl = value;
                if (formKey.currentState?.validate() ?? false) {
                  widget.serverState.onBaseUrlChanged(value);
                }
              },
              validator: (value) {
                if (value?.isEmpty ?? false) {
                  return AppLocalizations.of(context)!.emptyServerUrl;
                }
                return null;
              },
              onSaved: (newValue) => widget.serverState.baseUrl = newValue,
            ),
          ],
        ),
      ),
    );
  }
}

class JellyfinServerSelectionWidget extends StatelessWidget {
  final String? baseUrl;
  final PublicSystemInfoResult? serverInfo;
  final void Function()? onPressed;
  final bool? connected;

  const JellyfinServerSelectionWidget({
    super.key,
    required this.baseUrl,
    required this.serverInfo,
    this.onPressed,
    this.connected,
  });

  @override
  Widget build(BuildContext context) {
    Row buildContent() {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset('images/jellyfin-icon-transparent.png', width: 36, height: 36),
          const SizedBox(width: 12.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  serverInfo?.serverName ?? "",
                  style: Theme.of(context).textTheme.titleMedium,
                  softWrap: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text("v${serverInfo?.version}", style: Theme.of(context).textTheme.bodySmall),
                if (baseUrl != null) Text(baseUrl ?? "", style: Theme.of(context).textTheme.bodySmall),
                if (serverInfo?.localAddress != baseUrl)
                  Text(serverInfo?.localAddress ?? "", style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      );
    }

    return onPressed != null
        ? ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
            ),
            onPressed: onPressed,
            child: buildContent(),
          )
        : Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
            child: buildContent(),
          );
  }
}
