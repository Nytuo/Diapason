import 'package:diapason/screens/language_selection_screen.dart';
import 'package:diapason/screens/logs_screen.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/extensions/localizations.dart';
import 'dart:async';

import 'package:diapason/services/web/web_server_preset.dart';
import 'package:diapason/components/LoginScreen/login_server_selection_page.dart';
import 'package:diapason/components/LoginScreen/login_source_type_page.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/splash_screen.dart';
import 'package:diapason/screens/view_selector.dart';
import 'package:diapason/services/client_certificate_installer.dart';
import 'package:diapason/services/jellyfin_api_helper.dart';
import 'package:diapason/services/server_client_discovery_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart';
import 'package:logging/logging.dart';

import 'login_authentication_page.dart';
import 'login_splash_page.dart';
import 'login_user_selection_page.dart';

class LoginFlow extends StatefulWidget {
  const LoginFlow({super.key, this.jellyfinOnly = false});

  final bool jellyfinOnly;

  @override
  State<LoginFlow> createState() => _LoginFlowState();
}

final loginNavigatorKey = GlobalKey<NavigatorState>();

void popLoginStep(BuildContext context) {
  final nested = loginNavigatorKey.currentState;
  if (nested != null && nested.canPop()) {
    nested.pop();
  } else {
    Navigator.of(context, rootNavigator: true).pop();
  }
}

class _LoginFlowState extends State<LoginFlow> {
  ServerState serverState = ServerState(discoveredServers: {});

  MediaSourceKind? pendingSourceKind;
  ConnectionState connectionState = ConnectionState();

  @override
  void dispose() {
    serverState.clientDiscoveryHandler.dispose();
    serverState.connectionTestDebounceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // handle going back inside the nested Navigator while not on the first page
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        if (context.mounted) {
          if (!loginNavigatorKey.currentState!.canPop()) {
            Navigator.of(context).pop();
          } else {
            loginNavigatorKey.currentState!.pop();
          }
        }
      },
      child: Navigator(
        key: loginNavigatorKey,
        initialRoute: widget.jellyfinOnly
            ? LoginServerSelectionPage.routeName
            // The TV's own start screen has already said hello.
            : DeviceFormFactorDetector.current.isTv && WebServerPreset.current == null
            ? LoginSourceTypePage.routeName
            : LoginSplashPage.routeName,
        onGenerateRoute: (RouteSettings settings) {
          Route<dynamic> route;

          Route<dynamic> createRoute(Widget page) => PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) =>
                DeviceFormFactorDetector.current.isTv ? ColoredBox(color: TvStyle.background, child: page) : page,
            transitionsBuilder: (context, animation, secondaryAnimation, child) {
              if (MediaQuery.disableAnimationsOf(context)) {
                return child;
              }
              final pushingNext = secondaryAnimation.status == AnimationStatus.forward;
              final poppingNext = secondaryAnimation.status == AnimationStatus.reverse;
              final pushingOrPoppingNext = pushingNext || poppingNext;
              late final Tween<Offset> offsetTween = pushingOrPoppingNext
                  ? Tween<Offset>(begin: const Offset(0.0, 0.0), end: const Offset(-1.0, 0.0))
                  : Tween<Offset>(begin: const Offset(1.0, 0.0), end: const Offset(0.0, 0.0));

              final curveOffsetTween = offsetTween.chain(CurveTween(curve: Curves.ease));

              late final Animation<Offset> slidingAnimation = pushingOrPoppingNext
                  ? curveOffsetTween.animate(secondaryAnimation)
                  : curveOffsetTween.animate(animation);
              return SlideTransition(position: slidingAnimation, child: child);
            },
          );

          switch (settings.name) {
            case LoginSplashPage.routeName:
              route = createRoute(
                LoginSplashPage(
                  onGetStartedPressed: () {
                    // A preset web deployment goes straight to its server's form.
                    final preset = WebServerPreset.current;
                    if (preset == null) {
                      loginNavigatorKey.currentState!.pushNamed(LoginSourceTypePage.routeName);
                    } else if (preset.kind == MediaSourceKind.jellyfin) {
                      loginNavigatorKey.currentState!.pushNamed(LoginServerSelectionPage.routeName);
                    } else {
                      pendingSourceKind = preset.kind;
                      loginNavigatorKey.currentState!.pushNamed(LoginSourceFormPage.routeName);
                    }
                  },
                ),
              );
              break;
            case LoginSourceTypePage.routeName:
              route = createRoute(
                LoginSourceTypePage(
                  footer: DeviceFormFactorDetector.current.isTv ? const _TvLoginExtras() : null,
                  onKindSelected: (kind) {
                    if (kind == MediaSourceKind.jellyfin) {
                      loginNavigatorKey.currentState!.pushNamed(LoginServerSelectionPage.routeName);
                    } else {
                      pendingSourceKind = kind;
                      loginNavigatorKey.currentState!.pushNamed(LoginSourceFormPage.routeName);
                    }
                  },
                ),
              );
              break;
            case LoginSourceFormPage.routeName:
              route = createRoute(
                LoginSourceFormPage(
                  kind: pendingSourceKind!,
                  onSaved: (config) async {
                    await GetIt.instance<MediaSourceService>().addSource(config);
                    if (!context.mounted) return;

                    Navigator.of(context, rootNavigator: true).pushReplacementNamed(SplashScreen.routeName);
                  },
                ),
              );
              break;
            case LoginServerSelectionPage.routeName:
              route = createRoute(
                LoginServerSelectionPage(
                  serverState: serverState,
                  onServerSelected: (PublicSystemInfoResult server, String baseUrl) {
                    serverState.selectedServer = server;
                    serverState.baseUrl = baseUrl;
                    serverState.clientDiscoveryHandler.stopDiscovery();
                    loginNavigatorKey.currentState!.pushNamed(LoginUserSelectionPage.routeName);
                  },
                ),
              );
              break;
            case LoginUserSelectionPage.routeName:
              route = createRoute(
                LoginUserSelectionPage(
                  serverState: serverState,
                  connectionState: connectionState,
                  onUserSelected: (UserDto? user) {
                    connectionState.selectedUser = user;
                    loginNavigatorKey.currentState!.pushNamed(LoginAuthenticationPage.routeName);
                  },
                  onAuthenticated: () async {
                    // ViewSelector reads the registry, so the source has to exist
                    // before we navigate to it.
                    await GetIt.instance<MediaSourceService>().syncJellyfinSource();
                    if (!context.mounted) return;
                    Navigator.of(context, rootNavigator: true).pushReplacementNamed(ViewSelector.routeName);
                  },
                ),
              );
              break;
            case LoginAuthenticationPage.routeName:
              route = createRoute(
                LoginAuthenticationPage(
                  connectionState: connectionState,
                  onAuthenticated: () async {
                    await GetIt.instance<MediaSourceService>().syncJellyfinSource();
                    if (!context.mounted) return;
                    Navigator.of(context).popAndPushNamed(ViewSelector.routeName);
                    final jellyfinApiHelper = GetIt.instance<JellyfinApiHelper>();
                    jellyfinApiHelper.updateCapabilities(
                      ClientCapabilities(
                        supportsMediaControl: true,
                        supportsPersistentIdentifier: true,
                        playableMediaTypes: ["Audio"],
                        supportedCommands: [
                          "MoveUp",
                          "MoveDown",
                          "MoveLeft",
                          "MoveRight",
                          "PageUp",
                          "PageDown",
                          "PreviousLetter",
                          "NextLetter",
                          "ToggleOsd",
                          "ToggleContextMenu",
                          context.l10n.uiSelect2,
                          context.l10n.uiBack,
                          "TakeScreenshot",
                          "SendKey",
                          "SendString",
                          "GoHome",
                          "GoToSettings",
                          "VolumeUp",
                          "VolumeDown",
                          context.l10n.uiMute,
                          context.l10n.uiUnmute,
                          "ToggleMute",
                          "SetVolume",
                          "SetAudioStreamIndex",
                          "SetSubtitleStreamIndex",
                          "ToggleFullscreen",
                          "DisplayContent",
                          "GoToSearch",
                          "DisplayMessage",
                          "SetRepeatMode",
                          "ChannelUp",
                          "ChannelDown",
                          context.l10n.uiGuide,
                          "ToggleStats",
                          "PlayMediaSource",
                          "PlayTrailers",
                          "SetShuffleQueue",
                          "PlayState",
                          "PlayNext",
                          "ToggleOsdMenu",
                          context.l10n.uiPlay,
                          "SetMaxStreamingBitrate",
                          "SetPlaybackOrder",
                        ],
                      ),
                    );
                  },
                ),
              );
              break;
            default:
              throw Exception('Invalid route: ${settings.name}');
          }
          // return MaterialPageRoute<void>(builder: builder, settings: settings);
          return route;
        },
      ),
    );
  }
}

/// Logs and language, within reach before there is any account.
class _TvLoginExtras extends StatelessWidget {
  const _TvLoginExtras();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TvButton(
          icon: TablerIcons.file_text,
          label: context.l10n.viewLogs,
          size: 36,
          onPressed: () => Navigator.of(context, rootNavigator: true).pushNamed(LogsScreen.routeName),
        ),
        const SizedBox(width: 12),
        TvButton(
          icon: TablerIcons.language,
          label: context.l10n.changeLanguage,
          size: 36,
          onPressed: () => Navigator.of(context, rootNavigator: true).pushNamed(LanguageSelectionScreen.routeName),
        ),
      ],
    ),
  );
}

class ServerState {
  final jellyfinApiHelper = GetIt.instance<JellyfinApiHelper>();
  static final serverStateLogger = Logger("LoginServerState");

  PublicSystemInfoResult? manualServer;
  Map<Uri, PublicSystemInfoResult> discoveredServers;
  PublicSystemInfoResult? selectedServer;
  String? baseUrl;
  Timer? connectionTestDebounceTimer;
  String? baseUrlToTest;
  JellyfinServerClientDiscovery clientDiscoveryHandler;
  bool clientCertificateRequired = false;
  VoidCallback? updateCallback;

  ServerState({
    required this.discoveredServers,
    this.updateCallback,
    this.manualServer,
    this.selectedServer,
    this.baseUrl,
  }) : clientDiscoveryHandler = JellyfinServerClientDiscovery();

  void onBaseUrlChanged(String baseUrl) {
    if (connectionTestDebounceTimer?.isActive ?? false) {
      connectionTestDebounceTimer?.cancel();
    }
    connectionTestDebounceTimer = Timer(const Duration(milliseconds: 500), () async {
      updateCallback?.call();
      try {
        baseUrlToTest = baseUrl;
        updateCallback?.call();
        await testServerConnection(baseUrl);
        baseUrlToTest = null;
        updateCallback?.call();
      } catch (err) {
        // nop, make sure *not* to reset the baseUrlToTest
      }
    });
  }

  Future<void> testServerConnection(String baseUrl) async {
    if (baseUrl.isNotEmpty) {
      bool unspecifiedProtocol = false;
      bool unspecifiedPort = false;

      String baseUrlToTest = baseUrl;

      // We trim the base url in case the user accidentally added some trailing whitespace
      baseUrlToTest = baseUrlToTest.trim();

      if (!(baseUrlToTest.startsWith("http://") || baseUrlToTest.startsWith("https://"))) {
        // use https by default
        baseUrlToTest = "https://$baseUrlToTest";
        unspecifiedProtocol = true;
      }

      // use regex to check if a port is specified
      final portRegex = RegExp(r"[^\/]:\d+");
      if (!portRegex.hasMatch(baseUrlToTest)) {
        unspecifiedPort = true;
      }

      if (baseUrlToTest.endsWith("/")) {
        baseUrlToTest = baseUrlToTest.substring(0, baseUrlToTest.length - 1);
      }

      jellyfinApiHelper.baseUrlTemp = Uri.parse(baseUrlToTest);

      PublicSystemInfoResult? publicServerInfo;
      try {
        publicServerInfo = await jellyfinApiHelper.loadServerPublicInfo();
      } catch (error) {
        if (ClientCertificateInstaller.isSupported &&
            error is ClientException &&
            error.message.contains("TLSV1_ALERT_CERTIFICATE_REQUIRED")) {
          clientCertificateRequired = true;
          // Found server requiring mTLS certificate, no need to try other protocols/ports.
          return;
        } else {
          serverStateLogger.severe("Error loading server info: $error");
        }
      }
      if (this.baseUrlToTest != baseUrl) {
        throw Exception("Server URL changed while testing");
      }

      if (publicServerInfo == null && unspecifiedProtocol) {
        // try http
        Uri url = Uri.parse(baseUrlToTest).replace(scheme: "http");
        baseUrlToTest = url.toString(); // update the local url
        jellyfinApiHelper.baseUrlTemp = url;
        try {
          publicServerInfo = await jellyfinApiHelper.loadServerPublicInfo();
        } catch (error) {
          serverStateLogger.severe("Error loading server info: $error");
        }
      }
      if (this.baseUrlToTest != baseUrl) {
        throw Exception("Server URL changed while testing");
      }

      if (publicServerInfo == null && unspecifiedPort) {
        // try default port 8096
        Uri url = Uri.parse(baseUrlToTest).replace(port: 8096);
        baseUrlToTest = url.toString(); // update the local url
        jellyfinApiHelper.baseUrlTemp = url;
        try {
          publicServerInfo = await jellyfinApiHelper.loadServerPublicInfo();
        } catch (error) {
          serverStateLogger.severe("Error loading server info: $error");
        }
      }
      if (this.baseUrlToTest != baseUrl) {
        throw Exception("Server URL changed while testing");
      }

      if (publicServerInfo != null) {
        manualServer = publicServerInfo;
        this.baseUrl = baseUrlToTest;
      }
    }
  }
}

class ConnectionState {
  bool isConnected;
  bool isAuthenticating;
  QuickConnectState? quickConnectState;
  UserDto? selectedUser;

  ConnectionState({this.isConnected = false, this.isAuthenticating = false, this.quickConnectState, this.selectedUser});
}
