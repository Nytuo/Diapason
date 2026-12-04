import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the player and album pages take their colours from the cover, or keep the app's accent colour.
/// Kept in shared_preferences, outside the Hive-backed settings.
abstract final class AlbumColorsPrefs {
  static const _key = "album_accent_colors";

  static SharedPreferences? _prefs;

  static Future<void> load() async => _prefs = await SharedPreferences.getInstance();

  static bool get loaded => _prefs != null;

  static bool get enabled => _prefs?.getBool(_key) ?? true;

  static Future<void> setEnabled(bool value) async {
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(_key, value);
  }
}

class AlbumColorsNotifier extends Notifier<bool> {
  @override
  bool build() {
    if (!AlbumColorsPrefs.loaded) {
      AlbumColorsPrefs.load().then((_) => ref.invalidateSelf());
    }
    return AlbumColorsPrefs.enabled;
  }

  Future<void> set(bool value) async {
    state = value;
    await AlbumColorsPrefs.setEnabled(value);
  }
}

final albumColorsProvider = NotifierProvider<AlbumColorsNotifier, bool>(AlbumColorsNotifier.new);
