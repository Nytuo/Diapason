import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'dart:async';

import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/tv_profile.dart';
import 'package:diapason/screens/music_screen.dart';
import 'package:diapason/screens/sources_settings_screen.dart';
import 'package:diapason/screens/tv/tv_profile_edit_screen.dart';
import 'package:diapason/screens/tv/tv_widgets.dart';
import 'package:diapason/screens/tv/ui/tv_account.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// "Who's listening?": the first thing on a shared TV, and where to go to change accounts. Each profile keeps its own.
class TvProfilePickerScreen extends StatefulWidget {
  const TvProfilePickerScreen({super.key});

  static const routeName = "/tv/profiles";

  @override
  State<TvProfilePickerScreen> createState() => _TvProfilePickerScreenState();
}

class _TvProfilePickerScreenState extends State<TvProfilePickerScreen> {
  TvProfileService get _service => GetIt.instance<TvProfileService>();

  bool _managing = false;

  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _edit(TvProfile profile) =>
      Navigator.of(context).pushNamed(TvProfileEditScreen.routeName, arguments: profile.id);

  Future<void> _choose(TvProfile profile) async {
    if (_managing) return _edit(profile);
    await _service.select(profile.id);
    if (mounted) await Navigator.of(context).pushNamedAndRemoveUntil(MusicScreen.routeName, (_) => false);
  }

  Future<void> _add() async {
    final name = await showDialog<String>(context: context, builder: (context) => const _NewProfileDialog());
    if (name == null || !mounted) return;
    final profile = await _service.create(name);
    await _service.select(profile.id);
    if (!mounted) return;
    // The new profile starts empty: take them straight to adding their first account.
    await Navigator.of(context).pushNamed(SourcesSettingsScreen.routeName);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profiles = _service.profiles;
    final active = _service.active?.id;
    final focusFirst = active == null || !profiles.any((p) => p.id == active);
    return TvScreen(
      child: TvRows(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _managing ? l10n.uiManageProfiles : l10n.uiWhoSListening,
                style: TvStyle.title.copyWith(fontSize: 34),
              ),
              const SizedBox(height: 8),
              Text(
                _managing ? l10n.uiChooseAProfileToRenameIt : l10n.uiEachProfileHasItsOwnAccounts,
                style: TvStyle.body.copyWith(color: TvStyle.textDim),
              ),
              const SizedBox(height: 28),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth - TvStyle.marginX * 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 22,
                    children: [
                      for (var i = 0; i < profiles.length; i++)
                        _ProfileTile(
                          key: ValueKey(profiles[i].id),
                          profile: profiles[i],
                          accounts: tvAccountsSummary(_service.sourcesOf(profiles[i])),
                          managing: _managing,
                          current: profiles[i].id == active,
                          autofocus: focusFirst ? i == 0 : profiles[i].id == active,
                          onPressed: () => unawaited(_choose(profiles[i])),
                          onLongPress: () => unawaited(_edit(profiles[i])),
                        ),
                      if (_service.canAddMore) _AddTile(autofocus: profiles.isEmpty, onPressed: _add),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (profiles.isNotEmpty)
                TvButton(
                  icon: _managing ? TablerIcons.check : TablerIcons.pencil,
                  label: _managing ? l10n.uiDone : l10n.uiManageProfiles,
                  onPressed: () => setState(() => _managing = !_managing),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.avatar,
    required this.name,
    required this.lines,
    required this.onPressed,
    this.onLongPress,
    this.autofocus = false,
  });

  static const width = 150.0;
  static const avatarSize = 116.0;

  final Widget Function(bool focused) avatar;
  final String name;
  final List<Widget> lines;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: TvPressable(
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onLongPress,
      builder: (context, focused) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TvFocusFrame(focused: focused, radius: avatarSize / 2, scale: 1.1, child: avatar(focused)),
          const SizedBox(height: 16),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TvStyle.heading.copyWith(color: focused ? TvStyle.text : TvStyle.textDim),
          ),
          const SizedBox(height: 3),
          ...lines,
        ],
      ),
    ),
  );
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    super.key,
    required this.profile,
    required this.accounts,
    required this.managing,
    required this.current,
    required this.onPressed,
    required this.onLongPress,
    this.autofocus = false,
  });

  final TvProfile profile;
  final String? accounts;
  final bool managing;
  final bool current;
  final bool autofocus;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final count = profile.sourceIds.length;
    return _Tile(
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onLongPress,
      name: profile.name,
      avatar: (_) => Stack(
        clipBehavior: Clip.none,
        children: [
          TvAvatar(color: Color(profile.colorValue), initial: profile.initial, size: _Tile.avatarSize),
          if (managing || current)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: managing ? TvStyle.surfaceFocused : accent, shape: BoxShape.circle),
                child: Icon(managing ? TablerIcons.pencil : TablerIcons.check, size: 16, color: TvStyle.onFocused),
              ),
            ),
        ],
      ),
      lines: [
        Text(context.l10n.uiAccount(count, count == 1 ? "" : "s"), style: TvStyle.caption),
        if (accounts != null)
          Text(
            accounts!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TvStyle.caption,
          ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onPressed, this.autofocus = false});

  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => _Tile(
    autofocus: autofocus,
    onPressed: onPressed,
    name: context.l10n.uiAddProfile,
    avatar: (_) => const TvAvatar(color: TvStyle.surface, initial: "+", icon: TablerIcons.plus, size: _Tile.avatarSize),
    lines: const [],
  );
}

/// Asks for a name. Owns its text controller so it outlives the dialog's closing animation.
class _NewProfileDialog extends StatefulWidget {
  const _NewProfileDialog();

  @override
  State<_NewProfileDialog> createState() => _NewProfileDialogState();
}

class _NewProfileDialogState extends State<_NewProfileDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _create() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) => TvDialog(
    title: context.l10n.uiNewProfile,
    children: [
      TvField(label: context.l10n.uiName, controller: _controller, autofocus: true, onSubmitted: (_) => _create()),
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TvButton(icon: TablerIcons.x, label: context.l10n.uiCancel, onPressed: () => Navigator.of(context).pop()),
          const SizedBox(width: 12),
          TvButton(icon: TablerIcons.check, label: context.l10n.uiCreate, onPressed: _create),
        ],
      ),
    ],
  );
}
