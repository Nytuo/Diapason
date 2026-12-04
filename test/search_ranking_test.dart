import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/services/search/search_ranking.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exact beats prefix beats partial, and accents or case never matter', () {
    final exact = matchScore('beyonce', 'Beyoncé');
    final prefix = matchScore('beyo', 'Beyoncé');
    final inside = matchScore('yonc', 'Beyoncé');
    expect(exact, 100);
    expect(prefix, greaterThan(inside));
    expect(inside, greaterThan(0));
  });

  test('words may come in any order, span title and artist, and carry a typo', () {
    expect(matchScore('moon dark', 'The Dark Side of the Moon'), greaterThan(50));
    expect(matchScore('money floyd', 'Money', 'Pink Floyd'), greaterThan(40));
    expect(matchScore('metalica', 'Metallica'), greaterThan(0));
    expect(matchScore('radiohaed', 'Radiohead'), greaterThan(0));
    expect(matchScore('dsotm', 'Dark Side Of The Moon'), greaterThan(0));
    expect(matchScore('polka', 'Radiohead'), 0);
  });

  test('a failed search is retried with looser terms', () {
    expect(relaxedQueries('pink floydd'), containsAll(['floydd', 'pink']));
    expect(relaxedQueries('ab'), isEmpty);
  });

  test('an untouched home page configuration gets the smart home, an arranged one is kept', () {
    expect(RecommendationPrefs.defaultStyleFor(DefaultSettings.homeScreenConfiguration), HomeStyle.smart);
    expect(
      RecommendationPrefs.defaultStyleFor(DefaultSettings.homeScreenConfiguration.copyWith(actions: [])),
      HomeStyle.custom,
    );
  });
}
