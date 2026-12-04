import 'dart:math';

const _accents = {
  "a": "àáâãäåāă",
  "c": "çćč",
  "d": "ďđ",
  "e": "èéêëēėęě",
  "i": "ìíîïīį",
  "l": "łľ",
  "n": "ñńň",
  "o": "òóôõöøōő",
  "r": "řŕ",
  "s": "śšş",
  "t": "ťţ",
  "u": "ùúûüūůű",
  "y": "ýÿ",
  "z": "źżž",
};

final Map<String, String> _plain = {
  for (final e in _accents.entries)
    for (final c in e.value.split("")) c: e.key,
};

/// Lower case, without accents or punctuation, single spaces: how names and queries are compared.
String searchFold(String text) {
  final out = StringBuffer();
  for (final c in text.toLowerCase().split("")) {
    out.write(_plain[c] ?? c);
  }
  return out.toString().replaceAll(RegExp(r"['’`]"), "").replaceAll(RegExp(r"[!-/:-@\[-`{-~\s]+"), " ").trim();
}

/// Edits (insert, delete, replace, swap neighbours) turning [a] into [b], giving up past [limit].
int editDistance(String a, String b, {int limit = 2}) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  var before = List<int>.filled(b.length + 1, 0);
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final row = List<int>.filled(b.length + 1, i);
    var best = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var value = min(min(row[j - 1] + 1, previous[j] + 1), previous[j - 1] + cost);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) value = min(value, before[j - 2] + 1);
      row[j] = value;
      best = min(best, value);
    }
    if (best > limit) return limit + 1;
    before = previous;
    previous = row;
  }
  return previous[b.length];
}

bool _closeToWord(String token, List<String> words) {
  final allowed = token.length >= 7 ? 2 : (token.length >= 4 ? 1 : 0);
  if (allowed == 0) return words.any((w) => w.startsWith(token));
  return words.any((w) {
    if (w.startsWith(token)) return true;
    // Compare with the start of the word too, so a typo is forgiven while still typing.
    final head = w.substring(0, min(w.length, token.length));
    return editDistance(token, head, limit: allowed) <= allowed || editDistance(token, w, limit: allowed) <= allowed;
  });
}

/// How well [title] (with [extra] text such as the artist and album) answers [query]: 0 not at all, 100 exactly.
double matchScore(String query, String title, [String? extra]) {
  final q = searchFold(query);
  if (q.isEmpty) return 0;
  final t = searchFold(title);
  final tokens = q.split(" ");
  final words = t.split(" ");
  final all = [...words, if (extra != null) ...searchFold(extra).split(" ")];
  // Shorter titles are closer matches.
  final penalty = min(t.length, 60) / 20;
  if (t == q) return 100;
  if (t.startsWith(q)) return 90 - penalty;
  if (tokens.every((token) => words.any((w) => w.startsWith(token)))) return 75 - penalty;
  if (t.contains(q)) return 65 - penalty;
  if (tokens.every((token) => all.any((w) => w.startsWith(token)))) return 55 - penalty;
  final joined = all.join(" ");
  if (tokens.every(joined.contains)) return 45 - penalty;
  if (tokens.every((token) => _closeToWord(token, all))) return 30 - penalty;
  if (q.length >= 3) {
    // Letters in order, e.g. initials: "dsotm".
    var index = 0;
    for (final c in t.split("")) {
      if (index < q.length && c == q[index]) index++;
    }
    final initials = words.map((w) => w.isEmpty ? "" : w[0]).join();
    if (initials.startsWith(q)) return 35 - penalty;
    if (index == q.length && q.length * 2 >= t.length) return 12;
  }
  return 0;
}

/// What to ask the server again when [query] found nothing: its words one at a time, longest first, then the start
/// of the longest one, so a typo near the end still finds candidates.
List<String> relaxedQueries(String query) {
  final words = query.trim().split(RegExp(r"\s+")).where((w) => w.length >= 3).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  if (words.isEmpty) return const [];
  final longest = words.first;
  return {
    if (words.length > 1) ...words.take(2),
    if (longest.length >= 4) longest.substring(0, max(3, (longest.length * 0.6).floor())),
  }.toList();
}
