import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:diapason/screens/desktop/desktop_router.dart';
import 'package:diapason/components/HomeScreen/smart_home.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/models/music_models.dart';
import 'package:diapason/screens/tv/ui/tv_actions.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/services/audio_service_helper.dart';
import 'package:diapason/services/finamp_settings_helper.dart';
import 'package:diapason/services/music_providers.dart';
import 'package:diapason/services/music_screen_provider.dart';
import 'package:diapason/services/quick_actions_service.dart';
import 'package:diapason/services/recommendation/home_feed.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

/// The home page on a TV: the same modules as everywhere else ([HomeLayout]), each as a shelf.
class TvHome extends ConsumerWidget {
  const TvHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final configuration = ref.watch(finampSettingsProvider.homeScreenConfiguration);
    final rows = SmartHome.visibleRows(ref.watch(homeLayoutProvider), configuration.sections, offline);
    final usesFeed = rows.any((r) => r.block?.needsFeed ?? false);
    final feed = usesFeed ? ref.watch(homeFeedProvider) : null;
    final data = feed?.value;
    final l10n = context.l10n;

    // The first thing drawn that can take the focus gets it.
    var focusGiven = false;
    bool takeFocus() {
      if (focusGiven) return false;
      return focusGiven = true;
    }

    Widget? shelf(String title, List<BaseItemDto> items) {
      if (items.isEmpty) return null;
      final first = takeFocus();
      return TvShelf(
        key: ValueKey(title),
        title: title,
        children: [
          for (final (i, item) in items.indexed)
            TvItemCard(
              item: item,
              autofocus: first && i == 0,
              onPressed: () => tvOpen(context, item, list: items, source: tvListSource(title)),
              onLongPress: () => tvMenu(context, item),
            ),
        ],
      );
    }

    Widget? quickActions() {
      if (configuration.actions.isEmpty) return null;
      final first = takeFocus();
      return SizedBox(
        height: 64,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: 12),
          itemCount: configuration.actions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final action = configuration.actions[i];
            return TvButton(
              icon: action.action.getIcon(),
              label: action.getTitle(context.l10n),
              autofocus: first && i == 0,
              onPressed: () => unawaited(QuickActionsService.handleAction(action, context)),
            );
          },
        ),
      );
    }

    Widget? mixes(List<BaseItemDto> seeds) {
      if (seeds.isEmpty) return null;
      final first = takeFocus();
      return TvShelf(
        title: l10n.smartHomeMixes,
        children: [
          for (final (i, seed) in seeds.indexed)
            TvItemCard(
              item: seed,
              title: l10n.smartHomeMixTitle(seed.name ?? ""),
              autofocus: first && i == 0,
              onPressed: () async {
                try {
                  await GetIt.instance<AudioServiceHelper>().startInstantMixForItem(seed);
                } catch (e) {
                  GlobalSnackbar.error(e);
                }
              },
              onLongPress: () => tvMenu(context, seed),
            ),
        ],
      );
    }

    List<Widget?> block(HomeRow row) {
      final section = row.section;
      if (section != null) {
        return [TvSectionShelf(key: ValueKey(section.id), section: section, autofocus: takeFocus())];
      }
      if (row.block == HomeBlock.quickActions) return [quickActions()];
      if (data == null) return const [];
      return switch (row.block!) {
        HomeBlock.jumpBackIn => [shelf(l10n.smartHomeJumpBackIn, data.jumpBackIn)],
        HomeBlock.mixes => [mixes(data.mixSeeds)],
        HomeBlock.oftenPlayed => [shelf(l10n.smartHomeOftenPlayed, data.oftenPlayed)],
        HomeBlock.picks => [shelf(l10n.smartHomePicks, data.picks)],
        HomeBlock.recentlyAdded => [shelf(l10n.smartHomeRecentlyAdded, data.recentlyAdded)],
        HomeBlock.because => [
          for (final because in data.because) shelf(l10n.smartHomeBecause(because.artist), because.albums),
        ],
        HomeBlock.newToYou => [shelf(l10n.smartHomeNewToYou, data.newToYou)],
        HomeBlock.rediscover => [shelf(l10n.smartHomeRediscover, data.rediscover)],
        HomeBlock.genres => [shelf(l10n.smartHomeGenres, data.genres)],
        // The side rail leads to the library, and the desktop's carousel needs a pointer.
        HomeBlock.quickActions || HomeBlock.library || HomeBlock.featured => const [],
      };
    }

    // While suggestions are still coming, nothing may grab the focus ahead of the shelves above the others.
    if (usesFeed && data == null && feed!.isLoading) return const TvLoading();
    final shelves = [for (final row in rows) ...block(row).nonNulls];
    if (shelves.isEmpty) {
      return TvMessage(l10n.watchEmptyList, onRetry: () => unawaited(SmartHome.refresh(ref)));
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: TvStyle.marginY),
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      children: shelves,
    );
  }
}

/// One of the listener's own home sections.
class TvSectionShelf extends ConsumerWidget {
  const TvSectionShelf({super.key, required this.section, this.autofocus = false});

  final HomeScreenSectionConfiguration section;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = section.getTitle(context.l10n);
    final displayable = ref.watch(resolveSectionProvider(section)).value;
    if (displayable == null || displayable is UnavailableHomeSectionPlayable) return const SizedBox.shrink();
    final page = ref.watch(pagedContentProvider(displayable));
    final items = page.items;
    if (items == null) {
      if (!page.isLoading && page.error == null) {
        ref.read(pagedContentProvider(displayable).notifier).fetchHomeScreenItems();
      }
      return const SizedBox.shrink();
    }
    final dtos = [
      for (final item in items)
        if (item is FinampPlayableDto) item.item,
    ];
    if (dtos.isEmpty) return const SizedBox.shrink();
    return TvShelf(
      title: title,
      children: [
        for (final (i, item) in dtos.indexed)
          TvItemCard(
            item: item,
            autofocus: autofocus && i == 0,
            onPressed: () => tvOpen(context, item, list: dtos, source: displayable.source),
            onLongPress: () => tvMenu(context, item),
          ),
        SizedBox(
          width: 128,
          height: 128,
          child: TvPressable(
            onPressed: () => openSectionScreen(context, section),
            builder: (context, focused) => TvFocusFrame(
              focused: focused,
              child: Container(
                decoration: BoxDecoration(color: TvStyle.surface, borderRadius: BorderRadius.circular(TvStyle.radius)),
                alignment: Alignment.center,
                child: Text(context.l10n.seeAll, textAlign: TextAlign.center, style: TvStyle.body),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
