import 'dart:async';
import 'dart:math';

import 'package:diapason/components/AddToPlaylistScreen/add_to_playlist_list.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/menus/playlist_actions_menu.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/desktop/desktop_sidebar.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/favorite_provider.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/search/search_ranking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// "Add to playlist" for a desktop window: roomy, searchable, with "New playlist" always in sight below the list.
Future<void> showDesktopPlaylistDialog({
  required BuildContext context,
  required List<BaseItemDto> items,
  BaseItemDto? parentPlaylist,
}) {
  final palette = DesktopThemeScope.maybeOf(context);
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (context) {
      final dialog = DesktopPlaylistDialog(items: items, parentPlaylist: parentPlaylist);
      return palette == null ? dialog : DesktopThemeScope(palette: palette, child: dialog);
    },
  );
}

class DesktopPlaylistDialog extends ConsumerStatefulWidget {
  const DesktopPlaylistDialog({super.key, required this.items, this.parentPlaylist});

  final List<BaseItemDto> items;
  final BaseItemDto? parentPlaylist;

  @override
  ConsumerState<DesktopPlaylistDialog> createState() => _DesktopPlaylistDialogState();
}

class _DesktopPlaylistDialogState extends ConsumerState<DesktopPlaylistDialog> {
  List<BaseItemDto>? _playlists;
  Object? _error;
  String _query = "";
  bool _creating = false;

  /// Playlists made here, with the id of the added track within each.
  final _created = <BaseItemId, String?>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final playlists = await GetIt.instance<AggregateBackend>().getItems(
        includeItemTypes: "Playlist",
        sortBy: "SortName",
      );
      if (mounted) setState(() => _playlists = playlists);
    } catch (e) {
      GlobalSnackbar.error(e);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _create() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final answer = await askForNewPlaylist(context, widget.items);
      if (answer == null) return;
      final (playlist, trackId) = await createdPlaylist(await answer.$1, widget.items);
      if (!mounted) return;
      ref.invalidate(desktopPlaylistsProvider);
      setState(() {
        _created[playlist.id] = trackId;
        _playlists = [playlist, ...?_playlists?.where((p) => p.id != playlist.id)];
        _query = "";
      });
    } catch (e) {
      GlobalSnackbar.error(e);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final screen = MediaQuery.sizeOf(context);
    final single = widget.items.length == 1 ? widget.items.first : null;
    final parent = widget.parentPlaylist;
    final searching = _query.trim().isNotEmpty;
    final shown = [
      for (final p in _playlists ?? const <BaseItemDto>[])
        if (p.id != parent?.id && (!searching || matchScore(_query, p.name ?? "") > 0)) p,
    ];

    final rows = <Widget>[
      if (!searching && single != null) _Favorite(item: single),
      if (!searching && parent != null)
        AddToPlaylistTile(
          key: ValueKey("parent-${parent.id.raw}"),
          playlist: parent,
          itemsToBeAdded: widget.items,
          playlistItemId: single?.playlistItemId,
        ),
      for (final playlist in shown)
        AddToPlaylistTile(
          key: ValueKey(playlist.id.raw),
          playlist: playlist,
          itemsToBeAdded: widget.items,
          playlistItemId: _created[playlist.id],
        ),
    ];

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: min(600, screen.width - 48),
        height: min(760, screen.height - 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  if (single != null) ...[
                    SizedBox.square(
                      dimension: 52,
                      child: AlbumImage(item: single, borderRadius: BorderRadius.circular(8)),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.addRemoveFromPlaylist, style: theme.textTheme.titleLarge),
                        Text(
                          single?.name ?? l10n.trackCount(widget.items.length),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    icon: const Icon(TablerIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: l10n.searchPlaylists,
                  prefixIcon: const Icon(TablerIcons.search, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            Expanded(
              child: _playlists == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator.adaptive()
                          : const Icon(TablerIcons.alert_circle, size: 48),
                    )
                  : rows.isEmpty
                  ? Center(child: Text(l10n.noPlaylistFound))
                  : ListView(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), children: rows),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: _creating ? null : _create,
                    icon: _creating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(TablerIcons.plus, size: 18),
                    label: Text(l10n.newPlaylist),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(MaterialLocalizations.of(context).closeButtonLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Favorite extends ConsumerWidget {
  const _Favorite({required this.item});

  final BaseItemDto item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorite = ref.watch(isFavoriteProvider(item));
    return PlaylistActionsPlaylistListTile(
      title: context.l10n.favorites,
      leading: AspectRatio(
        aspectRatio: 1,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
          child: const Icon(TablerIcons.heart, color: Colors.white),
        ),
      ),
      positiveIcon: TablerIcons.heart_filled,
      negativeIcon: TablerIcons.heart,
      initialState: favorite,
      tapFeedback: false,
      onToggle: (_) async => ref.read(isFavoriteProvider(item).notifier).updateFavorite(!favorite),
      enabled: !ref.watch(finampSettingsProvider.isOffline),
    );
  }
}
