import 'package:diapason/components/launch_animation.dart';
import 'package:diapason/screens/tv/tv_landing.dart';
import 'package:diapason/screens/tv/tv_setup_screen.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:diapason/screens/watch/watch_screen.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/screens/ipod/ipod_controller.dart';
import 'package:diapason/screens/ipod/ipod_shell.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/screens/login_screen.dart';
import 'package:diapason/screens/onboarding/onboarding_prefs.dart';
import 'package:diapason/screens/onboarding/onboarding_screen.dart';
import 'package:diapason/screens/music_screen.dart';
import 'package:diapason/screens/desktop/desktop_shell.dart';
import 'package:diapason/utils/platform_helper.dart';
import 'package:diapason/screens/view_selector.dart';

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  static const routeName = "/";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formFactor = DeviceFormFactorDetector.current;
    final animate =
        !formFactor.isTv &&
        !formFactor.isWatch &&
        !isDesktop &&
        InterfaceMode.fromName(ref.watch(finampSettingsProvider.interfaceMode)) != InterfaceMode.ipod;
    // Always wrapped (even when disabled) so the tree shape stays constant and the app below keeps its state.
    return LaunchAnimationOverlay(enabled: animate, child: _content(context, ref));
  }

  Widget _content(BuildContext context, WidgetRef ref) {
    final finampUserHelper = GetIt.instance<FinampUserHelper>();
    final user = finampUserHelper.currentUser;

    if (InterfaceMode.fromName(ref.watch(finampSettingsProvider.interfaceMode)) == InterfaceMode.ipod) {
      return const IpodShell();
    }

    if (DeviceFormFactorDetector.current.isWatch) return const WatchScreen();

    // A TV with profiles always starts at its landing screen, even before anyone has added an account.
    if (DeviceFormFactorDetector.current.isTv && GetIt.instance<TvProfileService>().profiles.isNotEmpty) {
      return const TvLanding();
    }

    Widget home() => isDesktop ? const DesktopShell() : const MusicScreen();

    // A fresh install is walked through the setup; a Jellyfin account still lacking a library choice comes first.
    if (!DeviceFormFactorDetector.current.isTv &&
        (user == null || user.currentView != null) &&
        OnboardingPrefs.shouldShow(
          hasUser: user != null,
          hasSources: GetIt.instance<BackendRegistry>().configured.isNotEmpty,
        )) {
      return const OnboardingScreen.firstRun();
    }

    if (user == null) {
      final hasOtherSources = GetIt.instance<BackendRegistry>().configured.isNotEmpty;
      if (!hasOtherSources) return DeviceFormFactorDetector.current.isTv ? const TvSetupScreen() : const LoginScreen();
      return DeviceFormFactorDetector.current.isTv ? const TvLanding() : home();
    } else if (user.currentView == null) {
      return const ViewSelector();
    } else if (DeviceFormFactorDetector.current.isTv) {
      return const TvLanding();
    } else {
      return home();
    }
  }
}
