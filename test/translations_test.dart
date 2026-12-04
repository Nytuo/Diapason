import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _arb(String language) =>
    jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>;

Set<String> _placeholders(String text) => RegExp(r'\{(\w+)[},]').allMatches(text).map((m) => m.group(1)!).toSet();

void main() {
  test('every string has a French translation, with the same placeholders', () {
    final english = _arb('en');
    final french = _arb('fr');
    final keys = english.keys.where((k) => !k.startsWith('@'));

    expect(keys.where((k) => !french.containsKey(k)), isEmpty, reason: 'add these to lib/l10n/app_fr.arb');
    for (final key in keys) {
      // Plural and select messages carry words in braces of their own.
      if (RegExp(r', *(plural|select),').hasMatch(french[key] as String)) continue;
      final wanted = _placeholders(english[key] as String);
      expect(_placeholders(french[key] as String).difference(wanted), isEmpty, reason: key);
    }
  });
}
