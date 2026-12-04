import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/screens/tv/ui/tv_form.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

class LoginSourceTypePage extends StatelessWidget {
  const LoginSourceTypePage({super.key, required this.onKindSelected, this.kinds, this.footer});

  /// The kinds on offer, when not all of them.
  final List<MediaSourceKind>? kinds;

  /// Shown under the choices on the TV.
  final Widget? footer;

  static const routeName = "login/source-type";

  final void Function(MediaSourceKind kind) onKindSelected;

  @override
  Widget build(BuildContext context) {
    final offered = kinds ?? MediaSourceKind.values.where((k) => k.isConfigurable && k.isAvailableHere).toList();
    if (DeviceFormFactorDetector.current.isTv) {
      return TvFormPage(
        title: context.l10n.uiWhereSYourMusic,
        subtitle: context.l10n.uiYouCanAddMoreSourcesLater,
        children: [
          for (final (i, kind) in offered.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TvRow(
                autofocus: i == 0,
                icon: sourceKindPresentation(kind, context).icon,
                title: sourceKindPresentation(kind, context).label,
                subtitle: _describe(kind, context),
                trailing: TablerIcons.chevron_right,
                onPressed: () => onKindSelected(kind),
              ),
            ),
          ?footer,
        ],
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.uiWhereSYourMusic,
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8.0),
          Text(
            context.l10n.uiYouCanAddMoreSourcesLater,
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32.0),

          for (final kind in offered)
            Card(
              margin: const EdgeInsets.only(bottom: 12.0),
              child: ListTile(
                leading: Icon(sourceKindPresentation(kind, context).icon, size: 32.0),
                title: Text(sourceKindPresentation(kind, context).label),
                subtitle: Text(_describe(kind, context)),
                trailing: const Icon(TablerIcons.chevron_right),
                onTap: () => onKindSelected(kind),
              ),
            ),
        ],
      ),
    );
  }

  static String _describe(MediaSourceKind kind, BuildContext context) => switch (kind) {
    MediaSourceKind.jellyfin => context.l10n.uiConnectToAJellyfinServer,
    MediaSourceKind.subsonic => context.l10n.uiNavidromeAirsonicGonicAndFriends,
    MediaSourceKind.plex => context.l10n.uiConnectToAPlexMediaServer,
    MediaSourceKind.local => context.l10n.uiMusicAlreadyOnThisDevice,
    MediaSourceKind.mpd => context.l10n.uiBrowseAMusicPlayerDaemonLibrary,
    MediaSourceKind.youtube || MediaSourceKind.radio => "",
    MediaSourceKind.dlna => AppLocalizations.of(context)!.dlnaSourceDescription,
  };
}

class LoginSourceFormPage extends StatelessWidget {
  const LoginSourceFormPage({super.key, required this.kind, required this.onSaved});

  static const routeName = "login/source-form";

  final MediaSourceKind kind;
  final void Function(MediaSourceConfig config) onSaved;

  String get _saveLabel => switch (kind) {
    MediaSourceKind.local => GlobalSnackbar.requireL10n.uiAddFolder,
    _ => GlobalSnackbar.requireL10n.uiConnect,
  };

  @override
  Widget build(BuildContext context) {
    if (DeviceFormFactorDetector.current.isTv) {
      return TvFormPage(
        title: sourceKindPresentation(kind, context).label,
        children: [
          _SourceKindGuidance(kind: kind),
          const SizedBox(height: 16),
          SourceForm(kind: kind, saveLabel: _saveLabel, onSaved: onSaved),
        ],
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sourceKindPresentation(kind, context).label,
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16.0),
          _SourceKindGuidance(kind: kind),
          const SizedBox(height: 24.0),
          SourceForm(kind: kind, saveLabel: _saveLabel, onSaved: onSaved),
        ],
      ),
    );
  }
}

class _SourceKindGuidance extends StatelessWidget {
  const _SourceKindGuidance({required this.kind});

  final MediaSourceKind kind;

  @override
  Widget build(BuildContext context) {
    return switch (kind) {
      MediaSourceKind.subsonic => Text(
        context.l10n.uiWorksWithNavidromeAirsonicGonicAnd,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      MediaSourceKind.plex => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.uiPlexNeedsATokenInsteadOf, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 8.0),
              Text(context.l10n.ui1SignInToPlexIn, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      MediaSourceKind.local => Text(
        context.l10n.uiPointDiapasonAtAFolderOf,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      MediaSourceKind.mpd => Text(
        context.l10n.uiBrowseAMusicPlayerDaemonLibrary2,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      MediaSourceKind.dlna => Text(
        AppLocalizations.of(context)!.dlnaGuidance,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      MediaSourceKind.jellyfin || MediaSourceKind.youtube || MediaSourceKind.radio => const SizedBox.shrink(),
    };
  }
}
