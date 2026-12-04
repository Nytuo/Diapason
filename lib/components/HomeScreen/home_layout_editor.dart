import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

extension HomeBlockLook on HomeBlock {
  String label(AppLocalizations l10n) => switch (this) {
    HomeBlock.quickActions => l10n.quickActions,
    HomeBlock.library => l10n.smartHomeLibrary,
    HomeBlock.featured => l10n.desktopStyleFeatured,
    HomeBlock.jumpBackIn => l10n.smartHomeJumpBackIn,
    HomeBlock.mixes => l10n.smartHomeMixes,
    HomeBlock.oftenPlayed => l10n.smartHomeOftenPlayed,
    HomeBlock.picks => l10n.smartHomePicks,
    HomeBlock.recentlyAdded => l10n.smartHomeRecentlyAdded,
    HomeBlock.because => l10n.homeBlockBecause,
    HomeBlock.newToYou => l10n.smartHomeNewToYou,
    HomeBlock.rediscover => l10n.smartHomeRediscover,
    HomeBlock.genres => l10n.genres,
  };

  IconData get icon => switch (this) {
    HomeBlock.quickActions => TablerIcons.bolt,
    HomeBlock.library => TablerIcons.books,
    HomeBlock.featured => TablerIcons.carousel_horizontal,
    HomeBlock.jumpBackIn => TablerIcons.history,
    HomeBlock.mixes => TablerIcons.radio,
    HomeBlock.oftenPlayed => TablerIcons.repeat,
    HomeBlock.picks => TablerIcons.wand,
    HomeBlock.recentlyAdded => TablerIcons.clock_plus,
    HomeBlock.because => TablerIcons.heart_handshake,
    HomeBlock.newToYou => TablerIcons.compass,
    HomeBlock.rediscover => TablerIcons.rotate_clockwise,
    HomeBlock.genres => TablerIcons.tags,
  };
}

/// The home page's modules, to reorder and switch on or off. Shows what it is given and reports every change.
class HomeLayoutEditor extends StatelessWidget {
  const HomeLayoutEditor({super.key, required this.rows, required this.onChanged, this.onEditSection});

  final List<HomeRow> rows;
  final ValueChanged<List<HomeRow>> onChanged;

  /// Opens a section's settings, by its place among the sections; sections can then be removed too.
  final void Function(int sectionIndex)? onEditSection;

  static bool get _desktop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
        _ => false,
      };

  /// The carousel is the desktop's, the library shortcuts the phone's.
  static bool _applies(HomeRow row) => switch (row.block) {
    HomeBlock.featured => _desktop,
    HomeBlock.library => !_desktop,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (var i = 0; i < rows.length; i++)
        if (_applies(rows[i])) i,
    ];
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
      itemCount: shown.length,
      onReorderItem: (from, to) {
        final next = [...rows];
        final moved = next.removeAt(shown[from]);
        // Where the row now before [to] sits once the moved one is out.
        final remaining = [
          for (var i = 0; i < next.length; i++)
            if (_applies(next[i])) i,
        ];
        next.insert(to < remaining.length ? remaining[to] : next.length, moved);
        onChanged(next);
      },
      itemBuilder: (context, position) {
        final index = shown[position];
        final row = rows[index];
        final section = row.section;
        final sectionIndex = rows.take(index).where((r) => r.section != null).length;
        final key = row.block?.name ?? "section-$sectionIndex";
        return Padding(
          key: ValueKey("home-row-$key"),
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: scheme.primary.withValues(alpha: row.visible ? 0.1 : 0.03),
            borderRadius: BorderRadius.circular(8),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 6, right: 8),
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReorderableDragStartListener(
                    index: position,
                    child: const Padding(padding: EdgeInsets.all(6), child: Icon(TablerIcons.grip_vertical, size: 18)),
                  ),
                  Icon(row.block?.icon ?? TablerIcons.layout_list, size: 18, color: scheme.primary),
                ],
              ),
              title: Text(row.block?.label(l10n) ?? section!.getTitle(l10n)),
              subtitle: Text(section == null ? l10n.homeRowSuggestion : l10n.homeRowSection),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (section != null && onEditSection != null) ...[
                    IconButton(
                      tooltip: l10n.editSection,
                      iconSize: 18,
                      icon: const Icon(TablerIcons.edit),
                      onPressed: () => onEditSection!(sectionIndex),
                    ),
                    IconButton(
                      tooltip: l10n.removeSection,
                      iconSize: 18,
                      icon: const Icon(TablerIcons.trash),
                      onPressed: () => onChanged([...rows]..removeAt(index)),
                    ),
                  ],
                  Switch.adaptive(
                    key: ValueKey("home-switch-$key"),
                    value: row.visible,
                    onChanged: (value) => onChanged([...rows]..[index] = row.shown(value)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
