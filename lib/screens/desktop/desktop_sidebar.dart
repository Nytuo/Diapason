import 'package:diapason/extensions/localizations.dart';
import 'dart:async';

import 'package:diapason/components/AddToPlaylistScreen/new_playlist_dialog.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/components/MusicScreen/item_wrapper.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/desktop/desktop_app_menu.dart';
import 'package:diapason/screens/desktop/desktop_big_cover.dart';
import 'package:diapason/screens/desktop/desktop_kit.dart';
import 'package:diapason/screens/desktop/desktop_nav.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/utils/platform.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:window_manager/window_manager.dart';

final desktopPlaylistsProvider = FutureProvider.autoDispose<List<BaseItemDto>>((ref) async {
  return GetIt.instance<AggregateBackend>().getItems(
    includeItemTypes: ContentType.playlists.itemType?.jellyfinName,
    sortBy: "SortName",
    sortOrder: "Ascending",
  );
});

class DesktopSidebar extends ConsumerStatefulWidget {
  const DesktopSidebar({
    super.key,
    required this.current,
    required this.onSelect,
    required this.onOpenPlaylist,
    this.openPlaylistId,
    this.onOpenNowPlaying,
  });

  final DesktopNav current;
  final ValueChanged<DesktopNav> onSelect;

  final ValueChanged<BaseItemDto> onOpenPlaylist;

  final BaseItemId? openPlaylistId;

  /// Opens the now playing view from the big cover art; null hides the cover.
  final VoidCallback? onOpenNowPlaying;

  @override
  ConsumerState<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends ConsumerState<DesktopSidebar> with WindowListener {
  /// The tab last shown in each group, where its sidebar entry leads back to.
  final _lastPage = <DesktopNavGroup, DesktopNav>{};

  bool _playlistsExpanded = true;
  bool _creating = false;

  /// macOS hides the traffic lights in fullscreen, so the header doesn't need to clear them then.
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isMacOS) {
      windowManager.addListener(this);
      unawaited(windowManager.isFullScreen().then((v) => mounted ? setState(() => _fullscreen = v) : null));
    }
  }

  @override
  void dispose() {
    if (Platform.isMacOS) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowEnterFullScreen() => setState(() => _fullscreen = true);

  @override
  void onWindowLeaveFullScreen() => setState(() => _fullscreen = false);

  Future<void> _createPlaylist() async {
    if (_creating) return;
    final result = await showDialog<(Future<BaseItemId>, String?)?>(
      context: context,
      builder: (_) => const NewPlaylistDialog(itemsToAdd: []),
    );
    if (result == null) return;
    setState(() => _creating = true);
    try {
      await result.$1;
      ref.invalidate(desktopPlaylistsProvider);
      if (mounted) setState(() => _playlistsExpanded = true);
    } catch (e) {
      GlobalSnackbar.error(e);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    final group = widget.current.group;
    if (group != null) _lastPage[group] = widget.current;
    return DesktopPanel(
      chrome: true,
      width: DesktopMetrics.sidebarWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, p),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              children: [
                _navButton(
                  p,
                  icon: DesktopNav.home.icon,
                  label: DesktopNav.home.label,
                  active: widget.current == DesktopNav.home && widget.openPlaylistId == null,
                  onTap: () => widget.onSelect(DesktopNav.home),
                ),
                for (final g in DesktopNavGroup.values)
                  _navButton(
                    p,
                    icon: g.icon,
                    label: g.label,
                    active: group == g && widget.openPlaylistId == null,
                    onTap: () => widget.onSelect(_lastPage[g] ?? g.pages.first),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Divider(height: 1, color: p.borderSubtle),
                ),
                _playlistsSection(context, p),
              ],
            ),
          ),
          const DesktopBigCover(),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, DesktopPalette p) {
    // Clears the macOS traffic lights, which sit over the panel's top-left corner.
    final topInset = Platform.isMacOS && !_fullscreen ? 38.0 : 14.0;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(20, topInset, 10, 4),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Image.asset(
              "assets/icon/icon_combined.png",
              width: 28,
              height: 28,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "Diapason",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: p.title.copyWith(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.4),
            ),
          ),
          const DesktopAppMenu(),
        ],
      ),
    );
    return DragToMoveArea(child: header);
  }

  Widget _navButton(
    DesktopPalette p, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? p.accentMuted : Colors.transparent,
        borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
        child: InkWell(
          borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
          hoverColor: p.surfaceHover,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: active ? p.accent : p.textSecondary),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? p.accent : p.textSecondary,
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _playlistsSection(BuildContext context, DesktopPalette p) {
    final active = widget.current == DesktopNav.playlists && widget.openPlaylistId == null;
    final playlists = ref.watch(desktopPlaylistsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Material(
            color: active ? p.accentMuted : Colors.transparent,
            borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
            child: InkWell(
              borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
              hoverColor: p.surfaceHover,
              onTap: () => widget.onSelect(DesktopNav.playlists),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                child: Row(
                  children: [
                    Icon(DesktopNav.playlists.icon, size: 18, color: active ? p.accent : p.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        DesktopNav.playlists.label,
                        style: TextStyle(
                          color: active ? p.accent : p.textSecondary,
                          fontSize: 13,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    _miniIcon(
                      p,
                      _creating ? TablerIcons.loader_2 : TablerIcons.plus,
                      context.l10n.uiNewPlaylist,
                      _creating ? null : _createPlaylist,
                    ),
                    _miniIcon(
                      p,
                      _playlistsExpanded ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                      _playlistsExpanded ? context.l10n.uiCollapse : context.l10n.uiExpand,
                      () => setState(() => _playlistsExpanded = !_playlistsExpanded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_playlistsExpanded) ...[
          _row(
            p,
            icon: DesktopNav.smart.icon,
            label: context.l10n.uiSmartPlaylists,
            active: widget.current == DesktopNav.smart && widget.openPlaylistId == null,
            onTap: () => widget.onSelect(DesktopNav.smart),
          ),
          playlists.when(
            loading: () => _subtleRow(p, context.l10n.uiLoading),
            error: (e, _) => _subtleRow(p, context.l10n.uiCouldnTLoadPlaylists),
            data: (items) => items.isEmpty
                ? _subtleRow(p, context.l10n.uiNoPlaylistsYet)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final pl in items) _playlistTile(context, p, pl)],
                  ),
          ),
        ],
      ],
    );
  }

  Widget _miniIcon(DesktopPalette p, IconData icon, String tooltip, VoidCallback? onTap) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 15, color: p.textTertiary),
        ),
      ),
    );
  }

  Widget _subtleRow(DesktopPalette p, String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 42, top: 4, bottom: 6),
      child: Text(
        label,
        style: TextStyle(color: p.textTertiary, fontSize: 12, fontStyle: FontStyle.italic),
      ),
    );
  }

  Widget _playlistTile(BuildContext context, DesktopPalette p, BaseItemDto pl) => _row(
    p,
    icon: TablerIcons.music,
    label: pl.name ?? context.l10n.uiUnknownPlaylist,
    active: widget.openPlaylistId == pl.id,
    onTap: () => widget.onOpenPlaylist(pl),
    onSecondaryTap: () => openItemMenu(context: context, item: pl),
  );

  Widget _row(
    DesktopPalette p, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    VoidCallback? onSecondaryTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? p.accentMuted : Colors.transparent,
        borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
        child: InkWell(
          borderRadius: BorderRadius.circular(DesktopMetrics.radiusItem),
          hoverColor: p.surfaceHover,
          onTap: onTap,
          onSecondaryTap: onSecondaryTap,
          child: Padding(
            padding: const EdgeInsets.only(left: 18, top: 7, right: 12, bottom: 7),
            child: Row(
              children: [
                Icon(icon, size: 15, color: active ? p.accent : p.textTertiary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? p.accent : p.textSecondary,
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
