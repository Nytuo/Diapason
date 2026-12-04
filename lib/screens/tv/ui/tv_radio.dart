import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'dart:async';

import 'package:diapason/components/Radio/radio_station_tile.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/radio_station.dart';
import 'package:diapason/screens/player_screen.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/screens/tv/ui/tv_search_box.dart';
import 'package:diapason/services/backends/aggregate_backend.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/friendly_error.dart';
import 'package:diapason/services/radio/radio_browser_client.dart';
import 'package:diapason/services/radio/radio_station_store.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

final _log = Logger("TvRadio");

const _cardWidth = 128.0;
const _gap = 18.0;

/// Radio on its own screen; in the shell it is [TvRadio], beside the rail.
class TvRadioScreen extends StatelessWidget {
  const TvRadioScreen({super.key});

  @override
  Widget build(BuildContext context) => const TvScreen(child: TvRows(child: TvRadio()));
}

enum _Part { mine, browse, search }

/// Internet radio: the stations kept and played, the directory to browse, and a search of it.
class TvRadio extends ConsumerStatefulWidget {
  const TvRadio({super.key});

  @override
  ConsumerState<TvRadio> createState() => _TvRadioState();
}

class _TvRadioState extends ConsumerState<TvRadio> {
  _Part _part = _Part.mine;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final offline = ref.watch(finampSettingsProvider.isOffline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(TvStyle.marginX - 14, TvStyle.marginY - 6, TvStyle.marginX, 4),
          child: Row(
            children: [
              for (final part in _Part.values)
                TvTab(
                  label: switch (part) {
                    _Part.mine => l10n.radioStationsTabMine,
                    _Part.browse => l10n.radioStationsTabBrowse,
                    _Part.search => l10n.radioStationsTabSearch,
                  },
                  selected: part == _part,
                  autofocus: part == _part,
                  onPressed: () => setState(() => _part = part),
                ),
              const Spacer(),
              TvButton(
                icon: TablerIcons.plus,
                label: l10n.radioStationsAdd,
                size: 36,
                onPressed: () => unawaited(showRadioStationDialog(context)),
              ),
            ],
          ),
        ),
        if (offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 6, TvStyle.marginX, 0),
            child: Text(l10n.radioStationsOffline, style: TvStyle.caption),
          ),
        Expanded(
          child: switch (_part) {
            _Part.mine => const _Mine(),
            _Part.browse => const _Browse(),
            _Part.search => const _Search(),
          },
        ),
      ],
    );
  }
}

/// Tunes in and shows the player.
Future<void> _tune(BuildContext context, Future<bool> Function() play) async {
  if (!await play() || !context.mounted) return;
  await Navigator.of(context).pushNamed(PlayerScreen.routeName);
}

class _StationCard extends StatelessWidget {
  const _StationCard({
    required this.name,
    required this.detail,
    required this.logo,
    required this.onPressed,
    this.onLongPress,
    this.saved = false,
    this.autofocus = false,
    this.width = _cardWidth,
  });

  /// A station of the directory or one added by hand. Holding it saves, edits or removes it.
  factory _StationCard.station(
    BuildContext context,
    RadioStation station, {
    required bool saved,
    bool autofocus = false,
    double width = _cardWidth,
  }) => _StationCard(
    name: station.name,
    detail: [
      if ((station.country ?? "").isNotEmpty) station.country!,
      if (station.formatLabel.isNotEmpty) station.formatLabel,
      if (station.isCustom) Uri.tryParse(station.streamUrl)?.host ?? "",
    ].where((s) => s.isNotEmpty).join(" · "),
    logo: station.faviconUrl,
    saved: saved,
    autofocus: autofocus,
    width: width,
    onPressed: () => unawaited(_tune(context, () => playRadioStation(context, station))),
    onLongPress: () => unawaited(_showStationMenu(context, station)),
  );

  final String name;
  final String detail;
  final String? logo;
  final bool saved;
  final bool autofocus;
  final double width;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: TvPressable(
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onLongPress,
      builder: (context, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          TvFocusFrame(
            focused: focused,
            child: SizedBox.square(
              dimension: width,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(TvStyle.radius),
                    child: RadioStationLogo(url: logo, size: width),
                  ),
                  if (saved)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Icon(Icons.favorite, size: 18, color: Theme.of(context).colorScheme.primary),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TvStyle.body.copyWith(fontSize: 13, color: focused ? TvStyle.text : TvStyle.textDim),
          ),
          if (detail.isNotEmpty) Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TvStyle.caption),
        ],
      ),
    ),
  );
}

Future<void> _showStationMenu(BuildContext context, RadioStation station) async {
  final l10n = context.l10n;
  final saved = RadioStationStore.isSaved(station.id);
  final action = await showTvChoices<VoidCallback>(
    context,
    title: station.name,
    choices: [
      if (!saved)
        (icon: Icons.favorite_border, label: l10n.radioStationsSave, value: () => RadioStationStore.save(station))
      else if (station.isCustom) ...[
        (
          icon: TablerIcons.edit,
          label: l10n.radioStationsEdit,
          value: () => showRadioStationDialog(context, station: station),
        ),
        (icon: TablerIcons.trash, label: l10n.radioStationsDelete, value: () => confirmDeleteStation(context, station)),
      ] else
        (
          icon: TablerIcons.heart_off,
          label: l10n.radioStationsUnsave,
          value: () => RadioStationStore.remove(station.id),
        ),
    ],
  );
  if (context.mounted) action?.call();
}

/// Saved stations, those played lately and those set up on the servers, a shelf each.
class _Mine extends ConsumerStatefulWidget {
  const _Mine();

  @override
  ConsumerState<_Mine> createState() => _MineState();
}

class _MineState extends ConsumerState<_Mine> {
  late final Future<List<BaseItemDto>> _server = _loadServer();

  Future<List<BaseItemDto>> _loadServer() async {
    try {
      return await GetIt.instance<AggregateBackend>().getRadioStations();
    } catch (e, stack) {
      FriendlyError.report(_log, "Load the servers' radio stations", e, stack);
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final saved = ref.watch(savedRadioStationsProvider).value ?? const [];
    final savedIds = saved.map((s) => s.id).toSet();
    final recent = (ref.watch(recentRadioStationsProvider).value ?? const [])
        .where((s) => !savedIds.contains(s.id))
        .toList();

    Widget shelf(String title, List<RadioStation> stations, {required bool kept}) => TvShelf(
      title: title,
      children: [for (final station in stations) _StationCard.station(context, station, saved: kept)],
    );

    return FutureBuilder<List<BaseItemDto>>(
      future: _server,
      builder: (context, snapshot) {
        final server = snapshot.data ?? const <BaseItemDto>[];
        final waiting = snapshot.connectionState == ConnectionState.waiting;
        if (saved.isEmpty && recent.isEmpty && server.isEmpty) {
          return waiting ? const TvLoading() : TvMessage(l10n.radioStationsEmptyMine);
        }
        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          padding: const EdgeInsets.only(bottom: TvStyle.marginY),
          children: [
            if (saved.isNotEmpty) shelf(l10n.radioStationsSaved, saved, kept: true),
            if (recent.isNotEmpty) shelf(l10n.radioStationsRecent, recent, kept: false),
            if (server.isNotEmpty)
              TvShelf(
                title: l10n.radioStationsFromServer,
                children: [
                  for (final item in server)
                    _StationCard(
                      name: item.name ?? "",
                      detail: Uri.tryParse(item.path ?? "")?.host ?? "",
                      logo: null,
                      onPressed: () => unawaited(_tune(context, () => playRadioItem(context, item))),
                    ),
                ],
              ),
            if (recent.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 14, TvStyle.marginX, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TvButton(
                    icon: TablerIcons.clear_all,
                    label: l10n.radioStationsClearRecent,
                    size: 36,
                    onPressed: () => unawaited(RadioStationStore.clearRecent()),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Something fetched from the directory, with the waiting and the failing taken care of.
class _Loaded<T> extends StatefulWidget {
  const _Loaded({super.key, required this.load, required this.builder});

  final Future<List<T>> Function() load;
  final Widget Function(BuildContext context, List<T> items) builder;

  @override
  State<_Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends State<_Loaded<T>> {
  late Future<List<T>> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const TvLoading();
      if (snapshot.hasError) {
        _log.warning("Radio Browser listing failed", snapshot.error);
        return TvMessage(
          context.l10n.radioStationsLoadError(FriendlyError.message(snapshot.error!)),
          onRetry: () => setState(() => _future = widget.load()),
        );
      }
      final items = snapshot.data ?? <T>[];
      if (items.isEmpty) return TvMessage(context.l10n.radioStationsNoResults);
      return widget.builder(context, items);
    },
  );
}

class _StationGrid extends ConsumerWidget {
  const _StationGrid({required this.stations, this.autofocus = false});

  final List<RadioStation> stations;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = (ref.watch(savedRadioStationsProvider).value ?? const []).map((s) => s.id).toSet();
    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = EdgeInsets.fromLTRB(TvStyle.marginX, 10, TvStyle.marginX, TvStyle.marginY);
        final room = constraints.maxWidth - padding.horizontal;
        final columns = (room / (140 + _gap)).floor().clamp(2, 8);
        final width = (room - _gap * (columns - 1)) / columns;
        return GridView.builder(
          padding: padding,
          scrollCacheExtent: const ScrollCacheExtent.pixels(400),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: _gap,
            mainAxisSpacing: _gap,
            mainAxisExtent: TvItemCard.heightFor(width),
          ),
          itemCount: stations.length,
          itemBuilder: (context, i) => _StationCard.station(
            context,
            stations[i],
            saved: saved.contains(stations[i].id),
            autofocus: autofocus && i == 0,
            width: width,
          ),
        );
      },
    );
  }
}

enum _Listing { top, trending, countries, languages, tags }

class _Browse extends StatefulWidget {
  const _Browse();

  @override
  State<_Browse> createState() => _BrowseState();
}

class _BrowseState extends State<_Browse> {
  _Listing _listing = _Listing.top;

  void _open(RadioBrowserCategory category) {
    final client = RadioBrowserClient.instance;
    final Future<List<RadioStation>> Function() load = switch (_listing) {
      _Listing.countries => () => client.search(countryCode: category.code, limit: 200),
      _Listing.languages => () => client.search(language: category.name, limit: 200),
      _ => () => client.search(tag: category.name, limit: 200),
    };
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CategoryPage(category.name, load))));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final client = RadioBrowserClient.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: 8),
            children: [
              for (final listing in _Listing.values)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: TvButton(
                    icon: switch (listing) {
                      _Listing.top => TablerIcons.star,
                      _Listing.trending => TablerIcons.trending_up,
                      _Listing.countries => TablerIcons.world,
                      _Listing.languages => TablerIcons.language,
                      _Listing.tags => TablerIcons.tags,
                    },
                    label: switch (listing) {
                      _Listing.top => l10n.radioStationsTop,
                      _Listing.trending => l10n.radioStationsTrending,
                      _Listing.countries => l10n.radioStationsCountries,
                      _Listing.languages => l10n.radioStationsLanguages,
                      _Listing.tags => l10n.radioStationsTags,
                    },
                    size: 36,
                    selected: listing == _listing,
                    onPressed: () => setState(() => _listing = listing),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: switch (_listing) {
            _Listing.top || _Listing.trending => _Loaded<RadioStation>(
              key: ValueKey(_listing),
              load: _listing == _Listing.top ? () => client.top(limit: 100) : () => client.trending(limit: 100),
              builder: (context, stations) => _StationGrid(stations: stations),
            ),
            _ => _Loaded<RadioBrowserCategory>(
              key: ValueKey(_listing),
              load: switch (_listing) {
                _Listing.countries => client.countries,
                _Listing.languages => client.languages,
                _ => client.tags,
              },
              builder: (context, categories) =>
                  _CategoryGrid(categories: categories.where((c) => c.stationCount > 0).toList(), onChosen: _open),
            ),
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 2, TvStyle.marginX, 6),
          child: Text(l10n.radioStationsDirectoryCredit, style: TvStyle.caption.copyWith(fontSize: 10)),
        ),
      ],
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.categories, required this.onChosen});

  final List<RadioBrowserCategory> categories;
  final ValueChanged<RadioBrowserCategory> onChosen;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 10, TvStyle.marginX, 10),
    scrollCacheExtent: const ScrollCacheExtent.pixels(400),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 220,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      mainAxisExtent: 58,
    ),
    itemCount: categories.length,
    itemBuilder: (context, i) {
      final category = categories[i];
      return TvPressable(
        onPressed: () => onChosen(category),
        builder: (context, focused) {
          final color = focused ? TvStyle.onFocused : TvStyle.text;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: focused ? TvStyle.surfaceFocused : TvStyle.surface,
              borderRadius: BorderRadius.circular(TvStyle.radius),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TvStyle.body.copyWith(color: color),
                ),
                Text(
                  context.l10n.radioStationsStationCount(category.stationCount),
                  style: TvStyle.caption.copyWith(color: color.withValues(alpha: 0.65)),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _CategoryPage extends StatelessWidget {
  const _CategoryPage(this.title, this.load);

  final String title;
  final Future<List<RadioStation>> Function() load;

  @override
  Widget build(BuildContext context) => TvScreen(
    child: TvRows(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(TvStyle.marginX, TvStyle.marginY, TvStyle.marginX, 4),
            child: Text(title, style: TvStyle.title),
          ),
          Expanded(
            child: _Loaded<RadioStation>(
              load: load,
              builder: (context, stations) => _StationGrid(stations: stations, autofocus: true),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Search extends StatefulWidget {
  const _Search();

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  String _query = "";

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(TvStyle.marginX, 12, TvStyle.marginX, 4),
        child: TvSearchBox(
          hint: context.l10n.radioStationsSearchHint,
          onQuery: (query) => setState(() => _query = query),
        ),
      ),
      Expanded(
        child: _query.length < 2
            ? const SizedBox.shrink()
            : _Loaded<RadioStation>(
                key: ValueKey(_query),
                load: () => RadioBrowserClient.instance.search(name: _query, limit: 100),
                builder: (context, stations) => _StationGrid(stations: stations),
              ),
      ),
    ],
  );
}
