import 'package:diapason/components/global_snackbar.dart';
import 'dart:convert';

enum SmartField {
  title,
  artist,
  album,
  genre,
  year,
  favorite,
  playCount;

  bool get isNumeric => this == SmartField.year || this == SmartField.playCount;
  bool get isBool => this == SmartField.favorite;

  String get label => switch (this) {
    SmartField.title => GlobalSnackbar.requireL10n.uiTitle,
    SmartField.artist => GlobalSnackbar.requireL10n.uiArtist,
    SmartField.album => GlobalSnackbar.requireL10n.uiAlbum2,
    SmartField.genre => GlobalSnackbar.requireL10n.uiGenre,
    SmartField.year => GlobalSnackbar.requireL10n.uiYear,
    SmartField.favorite => GlobalSnackbar.requireL10n.uiFavorite2,
    SmartField.playCount => GlobalSnackbar.requireL10n.uiPlayCount,
  };
}

enum SmartOp {
  contains,
  equals,
  notEquals,
  greaterThan,
  lessThan;

  String get label => switch (this) {
    SmartOp.contains => GlobalSnackbar.requireL10n.uiContains,
    SmartOp.equals => GlobalSnackbar.requireL10n.uiIs,
    SmartOp.notEquals => GlobalSnackbar.requireL10n.uiIsNot,
    SmartOp.greaterThan => GlobalSnackbar.requireL10n.uiGreaterThan,
    SmartOp.lessThan => GlobalSnackbar.requireL10n.uiLessThan,
  };
}

class SmartRule {
  SmartRule({required this.field, required this.op, required this.value});

  SmartField field;
  SmartOp op;
  String value;

  Map<String, dynamic> toJson() => {"field": field.name, "op": op.name, "value": value};

  factory SmartRule.fromJson(Map<String, dynamic> j) => SmartRule(
    field: SmartField.values.byName(j["field"] as String),
    op: SmartOp.values.byName(j["op"] as String),
    value: j["value"] as String? ?? "",
  );

  SmartRule copy() => SmartRule(field: field, op: op, value: value);
}

enum SmartSort {
  title,
  artist,
  album,
  year,
  playCount,
  random;

  String get label => switch (this) {
    SmartSort.title => GlobalSnackbar.requireL10n.uiTitle,
    SmartSort.artist => GlobalSnackbar.requireL10n.uiArtist,
    SmartSort.album => GlobalSnackbar.requireL10n.uiAlbum2,
    SmartSort.year => GlobalSnackbar.requireL10n.uiYear,
    SmartSort.playCount => GlobalSnackbar.requireL10n.uiPlayCount,
    SmartSort.random => GlobalSnackbar.requireL10n.uiRandom,
  };
}

class SmartPlaylist {
  SmartPlaylist({
    required this.id,
    required this.name,
    this.matchAll = true,
    List<SmartRule>? rules,
    this.sort = SmartSort.title,
    this.descending = false,
    this.limit,
  }) : rules = rules ?? [];

  final String id;
  String name;

  bool matchAll;
  List<SmartRule> rules;
  SmartSort sort;
  bool descending;
  int? limit;

  Map<String, dynamic> toJson() => {
    "id": id,
    "name": name,
    "matchAll": matchAll,
    "rules": rules.map((r) => r.toJson()).toList(),
    "sort": sort.name,
    "descending": descending,
    "limit": limit,
  };

  String encode() => jsonEncode(toJson());

  factory SmartPlaylist.fromJson(Map<String, dynamic> j) => SmartPlaylist(
    id: j["id"] as String,
    name: j["name"] as String? ?? "Smart Playlist",
    matchAll: j["matchAll"] as bool? ?? true,
    rules: (j["rules"] as List? ?? []).map((e) => SmartRule.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    sort: SmartSort.values.byName(j["sort"] as String? ?? "title"),
    descending: j["descending"] as bool? ?? false,
    limit: j["limit"] as int?,
  );

  factory SmartPlaylist.decode(String s) => SmartPlaylist.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));

  SmartPlaylist copy() => SmartPlaylist.decode(encode());
}
