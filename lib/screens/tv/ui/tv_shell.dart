import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:diapason/components/album_image.dart';
import 'package:diapason/components/update_dialog.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/screens/analytics_settings_screen.dart';
import 'package:diapason/screens/player_screen.dart';
import 'package:diapason/screens/settings_screen.dart';
import 'package:diapason/screens/tv/tv_profile_picker_screen.dart';
import 'package:diapason/screens/tv/tv_widgets.dart';
import 'package:diapason/screens/tv/ui/tv_account.dart';
import 'package:diapason/screens/tv/ui/tv_radio.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_home.dart';
import 'package:diapason/screens/tv/ui/tv_library.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/screens/tv/ui/tv_search.dart';
import 'package:diapason/services/current_album_image_provider.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:diapason/services/music_player_background_task.dart';
import 'package:diapason/services/updater_prefs.dart';
import 'package:diapason/utils/platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// The destinations of the rail: as few as the desktop sidebar's, the kinds of thing in the library being tabs of one
/// page.
enum TvPage {
  search(TablerIcons.search),
  home(TablerIcons.home),
  library(TablerIcons.books),
  playlists(TablerIcons.playlist),
  radio(TablerIcons.radio);

  const TvPage(this.icon);

  final IconData icon;
}

/// The TV's home base: a rail of destinations on the left, the chosen page beside it. The rail is folded to its icons
/// until the focus moves into it, from the left edge of the page or with the back button.
class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key});

  static const railWidth = 60.0;
  static const openRailWidth = 220.0;

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  TvPage _page = TvPage.home;
  bool _inRail = false;

  /// The library tab last looked at, which the library comes back to.
  ContentType _libraryTab = TvLibrarySection.tabs.first;

  final _rail = FocusScopeNode(debugLabel: "TV rail");
  final _content = FocusScopeNode(debugLabel: "TV page");

  /// One per destination: a node moved between entries would carry the highlight with it.
  final _destinations = {for (final page in TvPage.values) page: FocusNode(debugLabel: "TV destination ${page.name}")};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(AnalyticsConsentDialog.showIfNeeded(context));
    });
    // Android is sideloaded, so check GitHub for a newer APK on launch unless the user opted out.
    if (Platform.isAndroid && UpdaterPrefs.automaticCheckAllowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!await UpdaterPrefs.isAutoCheckEnabled()) return;
        if (mounted) await checkForUpdatesInteractive(context);
      });
    }
  }

  @override
  void dispose() {
    _rail.dispose();
    _content.dispose();
    for (final node in _destinations.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _openRail() => _destinations[_page]!.requestFocus();

  void _closeRail() {
    _content.requestFocus();
    if (_content.focusedChild != null) return;
    // Nothing there was focused before: take the first thing the page offers, if it has anything yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_content.hasPrimaryFocus) return;
      _content.traversalDescendants.where((n) => n.canRequestFocus && !n.skipTraversal).firstOrNull?.requestFocus();
    });
  }

  void _show(TvPage page) {
    if (page == _page) return _closeRail();
    setState(() => _page = page);
    // Once the old page is gone, hand over to the new one; its autofocus picks the spot.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _content.requestFocus();
    });
  }

  KeyEventResult _railKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _closeRail();
      return KeyEventResult.handled;
    }
    return event.logicalKey == LogicalKeyboardKey.arrowLeft ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  String _label(TvPage page) => switch (page) {
    TvPage.search => context.l10n.search,
    TvPage.home => context.l10n.home,
    TvPage.library => context.l10n.uiLibrary,
    TvPage.playlists => context.l10n.playlists,
    TvPage.radio => context.l10n.radioStationsTitle,
  };

  @override
  Widget build(BuildContext context) {
    // Another account or library means other contents.
    final user = ref.watch(FinampUserHelper.finampCurrentUserProvider);
    final page = KeyedSubtree(
      key: ValueKey((_page, user?.id, user?.currentViewId)),
      child: switch (_page) {
        TvPage.search => const TvSearch(),
        TvPage.home => const TvHome(),
        TvPage.library => TvLibrarySection(tab: _libraryTab, onTabChanged: (tab) => setState(() => _libraryTab = tab)),
        TvPage.playlists => const TvLibrary(tab: ContentType.playlists),
        TvPage.radio => const TvRadio(),
      },
    );

    return PopScope(
      // Back walks out one step at a time: page, rail, home, then out of the app.
      canPop: _inRail && _page == TvPage.home,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (!_inRail) {
          _openRail();
        } else {
          _show(TvPage.home);
        }
      },
      child: TvScreen(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: TvShell.railWidth),
              child: TvRows(focusNode: _content, onLeftEdge: _openRail, child: page),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: FocusScope(
                node: _rail,
                onFocusChange: (focused) => setState(() => _inRail = focused),
                onKeyEvent: _railKey,
                child: _buildRail(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRail(BuildContext context) {
    final open = _inRail;
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: open ? TvShell.openRailWidth : TvShell.railWidth,
      decoration: BoxDecoration(
        color: open ? const Color(0xF516171D) : TvStyle.background,
        boxShadow: [if (open) const BoxShadow(color: Colors.black54, blurRadius: 30)],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: TvStyle.marginY - 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AccountEntry(open: open),
          const SizedBox(height: 12),
          for (final page in TvPage.values)
            _RailEntry(
              icon: page.icon,
              label: _label(page),
              open: open,
              selected: page == _page,
              focusNode: _destinations[page],
              onPressed: () => _show(page),
            ),
          const Spacer(),
          _NowPlayingEntry(open: open),
          _RailEntry(
            icon: TablerIcons.settings,
            label: context.l10n.settings,
            open: open,
            onPressed: () => unawaited(Navigator.of(context).pushNamed(SettingsScreen.routeName)),
          ),
        ],
      ),
    );
  }
}

/// Who is logged in, at the head of the rail: the avatar alone while it is folded. Pressing it changes accounts.
class _AccountEntry extends StatelessWidget {
  const _AccountEntry({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final profiles = GetIt.instance.isRegistered<TvProfileService>() ? GetIt.instance<TvProfileService>() : null;
    return ListenableBuilder(
      listenable: profiles ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final account = tvCurrentAccount(context);
        final profile = account?.profile;
        return _RailEntry(
          icon: TablerIcons.user_circle,
          label: account?.name ?? context.l10n.uiSwitchProfile,
          detail: account?.detail,
          open: open,
          leading: account == null
              ? null
              : TvAvatar(
                  color: profile == null ? Theme.of(context).colorScheme.primaryContainer : Color(profile.colorValue),
                  initial: profile?.initial ?? account.name.characters.first.toUpperCase(),
                  size: 32,
                ),
          onPressed: () => unawaited(Navigator.of(context).pushNamed(TvProfilePickerScreen.routeName)),
        );
      },
    );
  }
}

class _RailEntry extends StatelessWidget {
  const _RailEntry({
    required this.icon,
    required this.label,
    required this.open,
    required this.onPressed,
    this.selected = false,
    this.focusNode,
    this.leading,
    this.detail,
  });

  final IconData icon;
  final String label;
  final bool open;
  final bool selected;
  final FocusNode? focusNode;
  final Widget? leading;

  /// A second, smaller line under the label.
  final String? detail;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return TvPressable(
      focusNode: focusNode,
      onPressed: onPressed,
      label: open ? null : [label, ?detail].join(", "),
      builder: (context, focused) {
        final color = focused
            ? TvStyle.onFocused
            : selected
            ? accent
            : TvStyle.textDim;
        return Container(
          height: detail == null ? 40 : 48,
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: focused
                ? TvStyle.surfaceFocused
                : selected
                ? TvStyle.surface
                : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Center(child: leading ?? Icon(icon, size: 21, color: color)),
              ),
              if (open)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, right: 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: TvStyle.body.copyWith(color: color),
                        ),
                        if (detail != null)
                          Text(
                            detail!,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: TvStyle.caption.copyWith(color: focused ? color : TvStyle.textDim, fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The way to the player, near the foot of the rail once something is playing.
class _NowPlayingEntry extends StatelessWidget {
  const _NowPlayingEntry({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final audioHandler = GetIt.instance<MusicPlayerBackgroundTask>();
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _RailEntry(
            icon: TablerIcons.player_play,
            label: item.title,
            open: open,
            leading: SizedBox.square(
              dimension: 30,
              child: AlbumImage(imageListenable: currentAlbumImageProvider, borderRadius: BorderRadius.circular(15)),
            ),
            onPressed: () => unawaited(Navigator.of(context).pushNamed(PlayerScreen.routeName)),
          ),
        );
      },
    );
  }
}
