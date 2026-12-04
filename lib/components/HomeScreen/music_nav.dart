import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/screens/tabs_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// One entry of the phone's bottom bar, holding several tabs: the same grouping as the desktop sidebar.
enum MusicNavGroup {
  home(TablerIcons.home),
  library(TablerIcons.books),
  explore(TablerIcons.compass),
  playlists(TablerIcons.playlist);

  const MusicNavGroup(this.icon);

  final IconData icon;

  static MusicNavGroup of(ContentType tab) => switch (tab) {
    ContentType.home => MusicNavGroup.home,
    ContentType.discover || ContentType.youtube => MusicNavGroup.explore,
    ContentType.playlists => MusicNavGroup.playlists,
    _ => MusicNavGroup.library,
  };

  String label(AppLocalizations l10n) => switch (this) {
    MusicNavGroup.home => l10n.home,
    MusicNavGroup.library => l10n.uiLibrary,
    MusicNavGroup.explore => l10n.uiExplore,
    MusicNavGroup.playlists => l10n.playlists,
  };

  /// [tabs] with each group's tabs side by side, in the order the listener gave them.
  static List<ContentType> arrange(Iterable<ContentType> tabs) => [
    for (final group in values) ...tabs.where((tab) => of(tab) == group),
  ];
}

/// The bottom bar: one destination per group that has a tab to show.
class MusicNavBar extends StatefulWidget {
  const MusicNavBar({super.key, required this.tabs, required this.controller});

  /// Arranged by [MusicNavGroup.arrange], one per page of [controller].
  final List<ContentType> tabs;
  final TabController controller;

  @override
  State<MusicNavBar> createState() => _MusicNavBarState();
}

class _MusicNavBarState extends State<MusicNavBar> {
  /// The tab last shown in each group, where its entry leads back to.
  final _lastTab = <MusicNavGroup, ContentType>{};

  @override
  Widget build(BuildContext context) {
    final groups = widget.tabs.map(MusicNavGroup.of).toSet().toList();
    final current = widget.tabs[widget.controller.index];
    final group = MusicNavGroup.of(current);
    _lastTab[group] = current;
    final scheme = Theme.of(context).colorScheme;
    return NavigationBar(
      height: 64,
      backgroundColor: scheme.surface.withValues(alpha: 0.94),
      indicatorColor: scheme.primaryContainer,
      selectedIndex: groups.indexOf(group),
      onDestinationSelected: (i) {
        final last = _lastTab[groups[i]];
        final index = last != null && widget.tabs.contains(last)
            ? widget.tabs.indexOf(last)
            : widget.tabs.indexWhere((tab) => MusicNavGroup.of(tab) == groups[i]);
        // Straight there, without sliding past the pages in between.
        widget.controller.index = index;
      },
      destinations: [
        for (final g in groups)
          NavigationDestination(
            key: ValueKey("music-nav-${g.name}"),
            icon: Icon(g.icon),
            selectedIcon: Icon(g.icon, color: scheme.onPrimaryContainer),
            label: g.label(context.l10n),
            tooltip: "",
          ),
      ],
    );
  }
}

/// A page reached from a group's pills that is a screen of its own rather than a tab.
typedef MusicNavLink = ({String label, IconData icon, String routeName});

/// The pages of the current group, under the header.
class MusicNavPills extends StatelessWidget {
  const MusicNavPills({super.key, required this.tabs, required this.controller, required this.links});

  /// All the tabs of [controller]; only those of the current one's group are shown.
  final List<ContentType> tabs;
  final TabController controller;
  final List<MusicNavLink> links;

  static const height = 42.0;

  @override
  Widget build(BuildContext context) {
    final current = tabs[controller.index];
    final group = MusicNavGroup.of(current);
    final scheme = Theme.of(context).colorScheme;
    Widget pill({required Widget child, required bool selected, required VoidCallback onTap}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.onSurface.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: () => Navigator.pushNamed(context, TabsSettingsScreen.routeName),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      height: height - 8,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final (i, tab) in tabs.indexed)
            if (MusicNavGroup.of(tab) == group)
              pill(
                selected: i == controller.index,
                onTap: () => controller.animateTo(i),
                child: Text(tab.toLocalisedString(context.l10n)),
              ),
          for (final link in links)
            pill(
              selected: false,
              onTap: () => Navigator.pushNamed(context, link.routeName),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(link.icon, size: 16), const SizedBox(width: 6), Text(link.label)],
              ),
            ),
        ],
      ),
    );
  }
}
