import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/tv_profile.dart';
import 'package:diapason/screens/sources_settings_screen.dart';
import 'package:diapason/screens/tv/tv_widgets.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// Rename, recolour, add accounts to, or delete one profile. Takes the profile id as the route argument.
class TvProfileEditScreen extends StatefulWidget {
  const TvProfileEditScreen({super.key, required this.profileId});

  static const routeName = "/tv/profiles/edit";

  final String profileId;

  @override
  State<TvProfileEditScreen> createState() => _TvProfileEditScreenState();
}

class _TvProfileEditScreenState extends State<TvProfileEditScreen> {
  TvProfileService get _service => GetIt.instance<TvProfileService>();

  late final TextEditingController _name = TextEditingController(text: _profile?.name ?? "");

  TvProfile? get _profile => _service.profiles.where((p) => p.id == widget.profileId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _service.addListener(_changed);
  }

  @override
  void dispose() {
    _service.removeListener(_changed);
    _name.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _addAccount() async {
    // New accounts go to the listening profile, so make this the listening profile first.
    await _service.select(widget.profileId);
    if (mounted) await Navigator.of(context).pushNamed(SourcesSettingsScreen.routeName);
    if (mounted) setState(() {});
  }

  Future<void> _delete() async {
    final profile = _profile;
    if (profile == null) return;
    final confirmed = await showTvConfirm(
      context,
      title: context.l10n.uiDelete(profile.name),
      message: context.l10n.uiTheirAccountsAreForgottenOnThis,
      confirm: context.l10n.uiDelete2,
    );
    if (!confirmed) return;
    await _service.delete(profile.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (profile == null) return const TvScreen(child: SizedBox.shrink());
    final accounts = _service.sourcesOf(profile);
    final l10n = context.l10n;

    final who = Column(
      children: [
        TvAvatar(color: Color(profile.colorValue), initial: profile.initial, size: 128),
        const SizedBox(height: 20),
        TvField(label: l10n.uiName, controller: _name, onChanged: (value) => _service.rename(profile.id, value)),
        const SizedBox(height: 18),
        // Wide enough for four colours, so the eight make two even rows.
        SizedBox(
          width: 4 * 40 + 3 * 12,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              for (final color in TvProfile.defaultColors)
                TvPressable(
                  onPressed: () => _service.recolor(profile.id, color),
                  builder: (context, focused) => TvFocusFrame(
                    focused: focused,
                    radius: 20,
                    scale: 1.18,
                    child: TvAvatar(
                      color: Color(color),
                      initial: "",
                      size: 40,
                      icon: color == profile.colorValue ? TablerIcons.check : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final what = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.uiAccounts, style: TvStyle.heading),
        const SizedBox(height: 10),
        if (accounts.isEmpty) Text(l10n.uiNoAccountsYetAddOneTo, style: TvStyle.body.copyWith(color: TvStyle.textDim)),
        for (final account in accounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(sourceKindPresentation(account.kind, context).icon, size: 20, color: TvStyle.textDim),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "${account.name}  ·  ${sourceKindPresentation(account.kind, context).label}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        TvButton(autofocus: true, icon: TablerIcons.plus, label: l10n.uiAddAnAccount, onPressed: _addAccount),
        const SizedBox(height: 10),
        TvButton(icon: TablerIcons.trash, label: l10n.uiDeleteProfile, onPressed: _delete),
      ],
    );

    return TvScreen(
      child: TvRows(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: TvStyle.marginY),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 300, child: who),
                const SizedBox(width: 56),
                Expanded(child: what),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
