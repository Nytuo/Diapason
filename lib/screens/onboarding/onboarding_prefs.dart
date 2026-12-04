import 'package:shared_preferences/shared_preferences.dart';

/// Whether the setup assistant still has to run, and where it was.
///
/// Only the real assistant writes here; test mode never does.
abstract final class OnboardingPrefs {
  static const _completedKey = "onboarding_completed";
  static const _pendingKey = "onboarding_pending";
  static const _stepKey = "onboarding_step";

  static SharedPreferences? _prefs;

  static Future<void> load() async => _prefs = await SharedPreferences.getInstance();

  static bool get completed => _prefs?.getBool(_completedKey) ?? false;

  /// Started and not finished, e.g. while away signing in to Jellyfin, or the app was closed half way.
  static bool get pending => _prefs?.getBool(_pendingKey) ?? false;

  static String? get step => _prefs?.getString(_stepKey);

  /// A fresh install gets the assistant; someone who already has an account or a source doesn't. Before [load] (as in
  /// tests of other screens) the answer is no.
  static bool shouldShow({required bool hasUser, required bool hasSources}) =>
      _prefs != null && (pending || (!completed && !hasUser && !hasSources));

  static Future<void> setPending(bool value) async => _prefs?.setBool(_pendingKey, value);

  static Future<void> setStep(String id) async => _prefs?.setString(_stepKey, id);

  static Future<void> complete() async {
    await _prefs?.setBool(_completedKey, true);
    await _prefs?.setBool(_pendingKey, false);
    await _prefs?.remove(_stepKey);
  }
}
