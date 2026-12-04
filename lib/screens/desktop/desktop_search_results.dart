import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/components/MusicScreen/music_screen_tab_view.dart';
import 'package:diapason/components/MusicScreen/search_all_results.dart';
import 'package:diapason/components/MusicScreen/youtube_results.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/youtube/youtube_availability.dart';
import 'package:diapason/components/MusicScreen/sort_and_filter_row.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

class DesktopSearchResults extends ConsumerStatefulWidget {
  const DesktopSearchResults({super.key, required this.query, this.initialType});

  final String query;

  /// Tab to show first (from a `song:` style prefix); follows changes to it.
  final ContentType? initialType;

  @override
  ConsumerState<DesktopSearchResults> createState() => _DesktopSearchResultsState();
}

class _DesktopSearchResultsState extends ConsumerState<DesktopSearchResults> {
  static final _tabs = [
    (ContentType.albums, GlobalSnackbar.requireL10n.uiAlbums2, TablerIcons.disc),
    (ContentType.performingArtists, GlobalSnackbar.requireL10n.uiArtists, TablerIcons.users),
    (ContentType.tracks, GlobalSnackbar.requireL10n.uiSongs, TablerIcons.music),
    (ContentType.playlists, GlobalSnackbar.requireL10n.uiPlaylists, TablerIcons.playlist),
  ];

  final Map<ContentType, SortAndFilterController> _controllers = {};
  // `mixed` stands for the "All" tab.
  late ContentType _active = widget.initialType ?? ContentType.mixed;
  bool _youtube = FinampSettingsHelper.finampSettings.youtubeSearchByDefault;

  @override
  void didUpdateWidget(DesktopSearchResults old) {
    super.didUpdateWidget(old);
    if (widget.initialType != old.initialType) {
      _active = widget.initialType ?? ContentType.mixed;
      _youtube = false;
    }
  }

  QueueItemSource get _source => QueueItemSource.rawId(
    type: QueueItemSourceType.allTracks,
    name: const QueueItemSourceName(type: QueueItemSourceNameType.shuffleAll),
    id: "shuffleAll",
  );

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text(
            context.l10n.uiResultsFor(widget.query),
            style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              _segment(p, ContentType.mixed, context.l10n.uiAll, TablerIcons.layout_grid),
              for (final tab in _tabs) _segment(p, tab.$1, tab.$2, tab.$3),
              if (ref.watch(youTubeAvailableProvider)) ...[
                const SizedBox(width: 8),
                _segment(p, ContentType.youtube, "YouTube", TablerIcons.brand_youtube),
              ],
            ],
          ),
        ),
        Expanded(
          child: _youtube && ref.watch(youTubeAvailableProvider)
              ? Material(
                  type: MaterialType.transparency,
                  child: YouTubeSearchResults(query: widget.query),
                )
              : _active == ContentType.mixed
              ? Material(
                  type: MaterialType.transparency,
                  child: SearchAllResults(query: widget.query, onSeeAll: (t) => setState(() => _active = t)),
                )
              : _results(_active),
        ),
      ],
    );
  }

  Widget _segment(DesktopPalette p, ContentType type, String label, IconData icon) {
    final isYouTube = type == ContentType.youtube;
    final active = isYouTube ? _youtube : (!_youtube && _active == type);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: active ? p.accentMuted : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: p.surface,
          onTap: () => setState(() {
            _youtube = isYouTube;
            if (!isYouTube) _active = type;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              children: [
                Icon(icon, size: 16, color: active ? p.accent : p.textSecondary),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? p.accent : p.textSecondary,
                    fontSize: 13,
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

  Widget _results(ContentType tab) {
    final controller = _controllers[tab] ??= SortAndFilterController.trackSettings(tab);
    final sortConfig = ref.watch(resolveSortProvider(controller)).copyWithSearch(widget.query);
    final displayable = MusicScreenPlayable(
      tab: tab,
      library: currentLibraryPlaceholder,
      source: _source,
      sortConfig: sortConfig,
    );
    return Material(
      key: ValueKey("${tab.name}:${widget.query}"),
      type: MaterialType.transparency,
      child: MusicScreenTabView(displayable: displayable),
    );
  }
}
