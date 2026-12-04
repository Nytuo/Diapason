import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The two separate home pages there once were; only read to carry the choice over into the [HomeLayout].
enum HomeStyle { smart, custom }

/// How far radios and suggestions stray from what the listener already knows.
enum DiscoveryLevel {
  familiar(0.15),
  balanced(0.5),
  explore(0.85);

  const DiscoveryLevel(this.value);

  final double value;
}

/// Kept in shared_preferences, outside the Hive-backed [FinampSettings].
abstract final class RecommendationPrefs {
  static const _homeStyleKey = "home_style";
  static const _discoveryKey = "radio_discovery";
  static const _layoutKey = "home_layout";

  static SharedPreferences? _prefs;

  static Future<void> load() async => _prefs = await SharedPreferences.getInstance();

  static HomeStyle? get storedHomeStyle {
    final name = _prefs?.getString(_homeStyleKey);
    return HomeStyle.values.where((s) => s.name == name).firstOrNull;
  }

  static bool get loaded => _prefs != null;

  /// The home page's modules: what was arranged, or what suits what the listener had before.
  static HomeLayout layoutFor(FinampHomeScreenConfiguration configuration) {
    final tokens = _prefs?.getStringList(_layoutKey);
    if (tokens != null) return HomeLayout.fromTokens(tokens);
    final sections = configuration.sections.length;
    return (storedHomeStyle ?? defaultStyleFor(configuration)) == HomeStyle.custom
        ? HomeLayout.sectionsFirst(sections)
        : HomeLayout.suggestions(sections);
  }

  static Future<void> setLayout(HomeLayout layout) async {
    await (_prefs ??= await SharedPreferences.getInstance()).setStringList(_layoutKey, layout.tokens);
  }

  static DiscoveryLevel get discovery {
    final name = _prefs?.getString(_discoveryKey);
    return DiscoveryLevel.values.where((l) => l.name == name).firstOrNull ?? DiscoveryLevel.balanced;
  }

  static Future<void> _set(String key, String value) async {
    await (_prefs ??= await SharedPreferences.getInstance()).setString(key, value);
  }

  /// Someone who arranged their own sections before there was a smart home keeps seeing them.
  static HomeStyle defaultStyleFor(FinampHomeScreenConfiguration configuration) =>
      configuration.toString() == DefaultSettings.homeScreenConfiguration.toString()
      ? HomeStyle.smart
      : HomeStyle.custom;
}

class HomeLayoutNotifier extends Notifier<HomeLayout> {
  @override
  HomeLayout build() {
    if (!RecommendationPrefs.loaded) {
      RecommendationPrefs.load().then((_) => ref.invalidateSelf());
    }
    // Read, not watched: what is arranged stays put as sections come and go.
    return RecommendationPrefs.layoutFor(ref.read(finampSettingsProvider.homeScreenConfiguration));
  }

  Future<void> set(HomeLayout layout) async {
    state = layout;
    await RecommendationPrefs.setLayout(layout);
  }
}

final homeLayoutProvider = NotifierProvider<HomeLayoutNotifier, HomeLayout>(HomeLayoutNotifier.new);

class DiscoveryLevelNotifier extends Notifier<DiscoveryLevel> {
  @override
  DiscoveryLevel build() {
    if (RecommendationPrefs._prefs == null) {
      RecommendationPrefs.load().then((_) => ref.invalidateSelf());
    }
    return RecommendationPrefs.discovery;
  }

  Future<void> set(DiscoveryLevel level) async {
    state = level;
    await RecommendationPrefs._set(RecommendationPrefs._discoveryKey, level.name);
  }
}

final discoveryLevelProvider = NotifierProvider<DiscoveryLevelNotifier, DiscoveryLevel>(DiscoveryLevelNotifier.new);
