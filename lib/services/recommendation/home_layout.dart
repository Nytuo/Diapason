/// The one home page, made of modules: blocks Diapason fills from the listener's taste, and the sections the
/// listener sets up (`FinampHomeScreenConfiguration.sections`), in any order, each shown or hidden.
library;

import 'package:diapason/models/finamp_models.dart';

/// A module Diapason provides.
enum HomeBlock {
  quickActions,
  library,
  featured,
  jumpBackIn,
  mixes,
  oftenPlayed,
  picks,
  recentlyAdded,
  because,
  newToYou,
  rediscover,
  genres;

  /// Filled by the recommendation feed, which needs the servers.
  bool get needsFeed => switch (this) {
    quickActions || library || featured => false,
    _ => true,
  };
}

/// A place on the home page: a [block], or (when it is null) the next of the listener's sections.
class HomeSlot {
  const HomeSlot(this.block, {this.visible = true});

  const HomeSlot.section({this.visible = true}) : block = null;

  final HomeBlock? block;
  final bool visible;

  static const _section = "section";
  static const _hidden = "-";

  String get token => "${visible ? "" : _hidden}${block?.name ?? _section}";

  static HomeSlot? fromToken(String token) {
    final visible = !token.startsWith(_hidden);
    final name = visible ? token : token.substring(_hidden.length);
    if (name == _section) return HomeSlot.section(visible: visible);
    final block = HomeBlock.values.where((b) => b.name == name).firstOrNull;
    return block == null ? null : HomeSlot(block, visible: visible);
  }

  HomeSlot shown(bool value) => HomeSlot(block, visible: value);

  @override
  bool operator ==(Object other) => other is HomeSlot && other.block == block && other.visible == visible;

  @override
  int get hashCode => Object.hash(block, visible);

  @override
  String toString() => token;
}

/// A slot with the section it stands for filled in.
class HomeRow {
  const HomeRow(this.slot, [this.section]);

  final HomeSlot slot;
  final HomeScreenSectionConfiguration? section;

  HomeBlock? get block => slot.block;
  bool get visible => slot.visible;

  HomeRow shown(bool value) => HomeRow(slot.shown(value), section);
}

class HomeLayout {
  const HomeLayout(this.slots);

  final List<HomeSlot> slots;

  /// What a new listener gets: Diapason's suggestions, with the [sections] there ready to be switched on.
  factory HomeLayout.suggestions(int sections) => HomeLayout([
    for (final block in HomeBlock.values) HomeSlot(block, visible: block != HomeBlock.featured),
    for (var i = 0; i < sections; i++) const HomeSlot.section(visible: false),
  ]);

  /// For someone who had arranged their own page: their actions and [sections], with the suggestions switched off.
  factory HomeLayout.sectionsFirst(int sections) {
    const shown = [HomeBlock.quickActions, HomeBlock.library, HomeBlock.featured, HomeBlock.genres];
    return HomeLayout([
      for (final block in shown) HomeSlot(block),
      for (var i = 0; i < sections; i++) const HomeSlot.section(),
      for (final block in HomeBlock.values)
        if (!shown.contains(block)) HomeSlot(block, visible: false),
    ]);
  }

  /// Suggestions and sections together.
  factory HomeLayout.everything(int sections) => HomeLayout([
    for (final slot in HomeLayout.suggestions(0).slots) slot,
    for (var i = 0; i < sections; i++) const HomeSlot.section(),
  ]);

  factory HomeLayout.fromTokens(List<String> tokens) =>
      HomeLayout([for (final token in tokens) ?HomeSlot.fromToken(token)]);

  List<String> get tokens => [for (final slot in slots) slot.token];

  /// The page from top to bottom. Section slots take [sections] in their order; sections without a slot (added
  /// elsewhere in the app) follow, shown; blocks the layout doesn't know yet come last, hidden.
  List<HomeRow> rows(List<HomeScreenSectionConfiguration> sections) {
    final rows = <HomeRow>[];
    final seen = <HomeBlock>{};
    var next = 0;
    for (final slot in slots) {
      final block = slot.block;
      if (block != null) {
        if (seen.add(block)) rows.add(HomeRow(slot));
      } else if (next < sections.length) {
        rows.add(HomeRow(slot, sections[next++]));
      }
    }
    while (next < sections.length) {
      rows.add(HomeRow(const HomeSlot.section(), sections[next++]));
    }
    for (final block in HomeBlock.values) {
      if (!seen.contains(block)) rows.add(HomeRow(HomeSlot(block, visible: false)));
    }
    return rows;
  }

  /// The layout [rows] describe; their sections, in this order, are [sectionsOf].
  factory HomeLayout.of(List<HomeRow> rows) => HomeLayout([for (final row in rows) row.slot]);

  static List<HomeScreenSectionConfiguration> sectionsOf(List<HomeRow> rows) => [for (final row in rows) ?row.section];

  @override
  bool operator ==(Object other) =>
      other is HomeLayout && other.slots.length == slots.length && other.tokens.join(",") == tokens.join(",");

  @override
  int get hashCode => tokens.join(",").hashCode;
}
