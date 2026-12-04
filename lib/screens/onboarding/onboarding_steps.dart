import 'dart:async';

import 'package:diapason/components/HomeScreen/home_layout_editor.dart';
import 'package:diapason/components/SourcesSettingsScreen/source_form.dart';
import 'package:diapason/screens/onboarding/onboarding_music.dart';
import 'package:diapason/screens/onboarding/onboarding_preview.dart';
import 'package:diapason/screens/visualizer_settings_screen.dart' show VisualizerStyleLabel;
import 'package:diapason/services/friendly_error.dart';
import 'package:diapason/services/recommendation/home_layout.dart';
import 'package:diapason/services/youtube/local_ytdlp_service.dart';
import 'package:diapason/services/youtube/ytdlp_installer.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/screens/downloads_settings_screen.dart';
import 'package:diapason/screens/equalizer_settings_screen.dart';
import 'package:diapason/screens/home_screen_settings_screen.dart';
import 'package:diapason/screens/language_selection_screen.dart';
import 'package:diapason/screens/onboarding/onboarding_store.dart';
import 'package:diapason/screens/onboarding/onboarding_widgets.dart';
import 'package:diapason/screens/scrobbling_settings_screen.dart';
import 'package:diapason/screens/settings_screen.dart';
import 'package:diapason/screens/ytdlp_settings_screen.dart';
import 'package:diapason/services/backup/backup_service.dart';
import 'package:diapason/services/recommendation/recommendation_prefs.dart';
import 'package:diapason/services/tag_editor/sidecar/tag_sidecar_client.dart';
import 'package:diapason/services/sidecar/sidecar_discovery_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

bool get onDesktop =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };

/// Opens a settings page, or says why not in test mode.
Future<void> openFromOnboarding(BuildContext context, OnboardingStore store, String routeName) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = context.l10n.onbNotInTest;
  if (!await store.openPage(context, routeName)) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.store, this.pref, this.icon, this.title);

  final OnboardingStore store;
  final Pref<bool> pref;
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    secondary: Icon(icon),
    title: Text(title),
    value: store.read(pref),
    onChanged: (value) => store.write(pref, value),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
  );
}

Widget _column(List<Widget> children) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [for (final (i, child) in children.indexed) Appear(order: i + 1, child: child)],
);

// ---------------------------------------------------------------- welcome

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({super.key, required this.store, required this.music});

  final OnboardingStore store;
  final OnboardingMusic music;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = store.read(Prefs.locale);
    Widget choice(String label, Locale? value) => ChoiceChip(
      label: Text(label),
      selected: locale?.languageCode == value?.languageCode,
      onSelected: (_) => store.write(Prefs.locale, value),
    );
    return _column([
      ExcludeSemantics(
        child: SizedBox(
          height: 64,
          child: OnboardingSpectrum(music: music, style: VisualizerStyle.mirroredBars, heightFactor: 1),
        ),
      ),
      _Heading(l10n.onbLanguage),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          choice(l10n.onbLanguageSystem, null),
          choice("English", const Locale("en")),
          choice("Français", const Locale("fr")),
          ActionChip(
            avatar: const Icon(TablerIcons.language, size: 16),
            label: Text(l10n.onbLanguageMore),
            onPressed: () => openFromOnboarding(context, store, LanguageSelectionScreen.routeName),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Text(
          l10n.onbMusicCredit(OnboardingMusic.title, OnboardingMusic.artist),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- restore

class RestoreStep extends StatefulWidget {
  const RestoreStep({super.key, required this.store, required this.onFinishNow});

  final OnboardingStore store;
  final VoidCallback onFinishNow;

  @override
  State<RestoreStep> createState() => _RestoreStepState();
}

class _RestoreStepState extends State<RestoreStep> {
  PickedBackup? _picked;
  BackupRestoreReport? _report;
  String? _error;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) _error = "$e";
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final picked = _picked;
    final report = _report;
    final created = picked?.created;
    return _column([
      if (_busy) const LinearProgressIndicator(),
      if (report != null) ...[
        OnbCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutcomeLine(ok: true, text: l10n.onbRestoreDone),
              if (report.summary().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(l10n.backupRestoredSummary(report.summary())),
                ),
              if (report.sourcesNeedingSignIn > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(l10n.backupSourcesNeedSignIn(report.sourcesNeedingSignIn)),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.onFinishNow,
                icon: const Icon(TablerIcons.confetti, size: 18),
                label: Text(l10n.onbRestoreFinishNow),
              ),
            ],
          ),
        ),
      ] else ...[
        OnbCard(
          child: ListTile(
            leading: const Icon(TablerIcons.file_import),
            title: Text(l10n.onbRestorePick),
            subtitle: picked == null ? null : Text(picked.name),
            trailing: const Icon(TablerIcons.chevron_right),
            onTap: _busy
                ? null
                : () => _run(() async {
                    final file = await widget.store.pickBackup();
                    if (mounted && file != null) setState(() => _picked = file);
                  }),
          ),
        ),
        if (picked != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (created != null)
                  Text(l10n.onbRestoreMade(MaterialLocalizations.of(context).formatMediumDate(created))),
                if (!picked.includesSignIns) Text(l10n.onbRestoreNoSignIns),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final result = await widget.store.restoreBackup(picked);
                          if (mounted) setState(() => _report = result);
                        }),
                  icon: const Icon(TablerIcons.restore, size: 18),
                  label: Text(l10n.onbRestoreConfirm),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(l10n.onbRestoreFresh, textAlign: TextAlign.center),
        ),
      ],
      if (_error != null) OutcomeLine(ok: false, text: _error!),
    ]);
  }
}

// ---------------------------------------------------------------- sources

class SourcesStep extends StatefulWidget {
  const SourcesStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  State<SourcesStep> createState() => _SourcesStepState();
}

class _SourcesStepState extends State<SourcesStep> {
  MediaSourceKind? _adding;
  String? _added;

  /// Discovery of DLNA servers goes out on the real network, which test mode doesn't.
  Iterable<MediaSourceKind> get _kinds => MediaSourceKind.values.where(
    (k) => k.isConfigurable && k.isAvailableHere && !(widget.store.isSandbox && k == MediaSourceKind.dlna),
  );

  Future<void> _choose(MediaSourceKind kind) async {
    setState(() => _added = null);
    if (kind == MediaSourceKind.jellyfin && !widget.store.isSandbox) {
      await widget.store.signInToJellyfin(context);
      if (mounted) setState(() {});
      return;
    }
    setState(() => _adding = _adding == kind ? null : kind);
  }

  Future<void> _save(MediaSourceConfig config) async {
    try {
      await widget.store.addSource(config);
      if (mounted) {
        setState(() {
          _adding = null;
          _added = config.name;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("$e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sources = widget.store.sources;
    final adding = _adding;
    return _column([
      if (sources.isEmpty)
        Text(l10n.onbSourcesNone, textAlign: TextAlign.center)
      else ...[
        _Heading(l10n.onbSourcesAdded),
        OnbCard(
          child: Column(
            children: [
              for (final source in sources)
                ListTile(
                  leading: Icon(sourceKindPresentation(source.kind, context).icon),
                  title: Text(source.name),
                  subtitle: Text(sourceKindPresentation(source.kind, context).label),
                  trailing: IconButton(
                    tooltip: l10n.onbSourcesRemove,
                    icon: const Icon(TablerIcons.trash, size: 18),
                    onPressed: () => widget.store.removeSource(source.sourceId),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (_added != null) OutcomeLine(ok: true, text: l10n.onbSourceAdded(_added!)),
      _Heading(l10n.onbSourcesAdd),
      ChoiceRow(
        children: [
          for (final kind in _kinds)
            ChoiceTile(
              icon: sourceKindPresentation(kind, context).icon,
              title: sourceKindPresentation(kind, context).label,
              selected: adding == kind,
              onTap: () => unawaited(_choose(kind)),
            ),
        ],
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: adding == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                key: ValueKey(adding),
                padding: const EdgeInsets.only(top: 14),
                child: OnbCard(
                  padding: const EdgeInsets.all(18),
                  child: adding == MediaSourceKind.jellyfin
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(l10n.onbJellyfinDemo),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () async {
                                await widget.store.signInToJellyfin(context);
                                if (mounted) setState(() => _adding = null);
                              },
                              child: Text(l10n.onbJellyfinDemoAdd),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.store.isSandbox)
                              Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(l10n.onbDemoFailHint)),
                            SourceForm(
                              key: ValueKey(adding),
                              kind: adding,
                              probe: widget.store.probe,
                              saveLabel: l10n.onbSourcesSaveLabel,
                              onSaved: (config) => unawaited(_save(config)),
                            ),
                          ],
                        ),
                ),
              ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- sidecar

class SidecarStep extends StatefulWidget {
  const SidecarStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  State<SidecarStep> createState() => _SidecarStepState();
}

class _SidecarStepState extends State<SidecarStep> {
  late final _url = TextEditingController(text: widget.store.read(Prefs.sidecarUrl));
  late final _local = TextEditingController(text: widget.store.read(Prefs.sidecarLocalUrl));
  late final _token = TextEditingController(text: widget.store.read(Prefs.sidecarToken));
  Outcome? _outcome;
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.store.startSidecarSearch().catchError((Object _) {}));
  }

  @override
  void dispose() {
    unawaited(widget.store.stopSidecarSearch());
    _url.dispose();
    _local.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _run(Future<Outcome> Function() action, String success) async {
    setState(() {
      _busy = true;
      _outcome = null;
    });
    Outcome outcome;
    try {
      outcome = await action();
    } catch (e) {
      outcome = Outcome(false, "$e");
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
      _message = outcome.message ?? success;
      _url.text = widget.store.read(Prefs.sidecarUrl);
      _local.text = widget.store.read(Prefs.sidecarLocalUrl);
      _token.text = widget.store.read(Prefs.sidecarToken);
    });
  }

  Future<void> _test() async {
    final l10n = context.l10n;
    if (_url.text.trim().isEmpty && _local.text.trim().isEmpty) {
      setState(() {
        _outcome = const Outcome(false);
        _message = l10n.onbNeedAddress;
      });
      return;
    }
    String trimmed(TextEditingController c) => c.text.trim().replaceAll(RegExp(r"/+$"), "");
    widget.store
      ..write(Prefs.sidecarUrl, trimmed(_url))
      ..write(Prefs.sidecarLocalUrl, trimmed(_local))
      ..write(Prefs.sidecarToken, _token.text.trim());
    await _run(widget.store.testSidecar, l10n.onbSidecarOk);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget field(TextEditingController controller, String label, IconData icon, {bool secret = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        obscureText: secret,
        autocorrect: false,
        keyboardType: secret ? null : TextInputType.url,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon, size: 18)),
      ),
    );
    return _column([
      ValueListenableBuilder<List<DiscoveredSidecar>>(
        valueListenable: widget.store.sidecars,
        builder: (context, found, _) => OnbCard(
          child: found.isEmpty
              ? ListTile(
                  leading: const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  title: Text(l10n.onbSidecarSearching),
                )
              : Column(
                  children: [
                    ListTile(dense: true, title: Text(l10n.onbSidecarFound)),
                    for (final sidecar in found)
                      ListTile(
                        leading: const Icon(TablerIcons.server_bolt),
                        title: Text(sidecar.name),
                        subtitle: Text(sidecar.baseUrl),
                        trailing: FilledButton.tonal(
                          onPressed: _busy
                              ? null
                              : () =>
                                    _run(() => widget.store.pairSidecar(sidecar), l10n.onbSidecarPaired(sidecar.name)),
                          child: Text(l10n.onbSidecarUse),
                        ),
                      ),
                  ],
                ),
        ),
      ),
      const SizedBox(height: 16),
      OnbCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(_url, l10n.onbSidecarUrl, TablerIcons.world),
            field(_local, l10n.onbSidecarLocal, TablerIcons.home),
            field(_token, l10n.onbSidecarToken, TablerIcons.key, secret: true),
            FilledButton.icon(
              onPressed: _busy ? null : _test,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(TablerIcons.plug_connected, size: 18),
              label: Text(l10n.onbTest),
            ),
            if (_outcome != null) OutcomeLine(ok: _outcome!.ok, text: _message ?? ""),
          ],
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- tag writer

class TaggerStep extends StatelessWidget {
  const TaggerStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) => _column([
    for (final source in store.sources.where((s) => s.kind == MediaSourceKind.subsonic))
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: _TaggerCard(key: ValueKey(source.sourceId), store: store, source: source),
      ),
  ]);
}

class _TaggerCard extends StatefulWidget {
  const _TaggerCard({super.key, required this.store, required this.source});

  final OnboardingStore store;
  final MediaSourceConfig source;

  @override
  State<_TaggerCard> createState() => _TaggerCardState();
}

class _TaggerCardState extends State<_TaggerCard> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  Outcome? _outcome;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.store.taggerSettings(widget.source.sourceId).then((settings) {
        if (!mounted) return;
        _url.text = settings.url;
        _token.text = settings.token;
      }),
    );
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final settings = TaggerSettings(url: _url.text.trim(), token: _token.text.trim());
    if (!settings.isConfigured) {
      setState(() => _outcome = Outcome(false, context.l10n.onbNeedAddress));
      return;
    }
    setState(() {
      _busy = true;
      _outcome = null;
    });
    final outcome = await widget.store.saveTagger(widget.source.sourceId, settings);
    if (mounted) {
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final outcome = _outcome;
    return OnbCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.source.name, style: Theme.of(context).textTheme.titleMedium),
          TextField(
            controller: _url,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: l10n.taggerUrl, hintText: "http://192.168.1.10:8688"),
          ),
          TextField(
            controller: _token,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.taggerToken),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(TablerIcons.plug_connected, size: 18),
            label: Text(l10n.onbTest),
          ),
          if (outcome != null) OutcomeLine(ok: outcome.ok, text: outcome.message ?? l10n.taggerOk),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- local yt-dlp

class YtDlpStep extends StatefulWidget {
  const YtDlpStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  State<YtDlpStep> createState() => _YtDlpStepState();
}

class _YtDlpStepState extends State<YtDlpStep> {
  bool _withJs = true;
  List<InstallStep> _steps = const [];
  InstallCancel? _cancel;
  Outcome? _outcome;

  bool get _installing => _cancel != null;

  @override
  void dispose() {
    // Leaving the step stops a download nobody is watching.
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _install() async {
    final cancel = InstallCancel();
    setState(() {
      _cancel = cancel;
      _outcome = null;
      _steps = const [];
    });
    Outcome? outcome;
    try {
      await widget.store.installYtDlp(
        jsRuntime: _withJs,
        cancel: cancel,
        onUpdate: (steps) {
          if (mounted) setState(() => _steps = steps);
        },
      );
    } on InstallCancelled {
      // Asked for.
    } catch (e) {
      outcome = Outcome(false, FriendlyError.describe(e).message);
    }
    if (mounted) {
      setState(() {
        _cancel = null;
        _outcome = outcome;
      });
    }
  }

  Future<void> _useExisting() async {
    Outcome? outcome;
    try {
      outcome = await widget.store.useExistingYtDlp();
    } catch (e) {
      outcome = Outcome(false, FriendlyError.describe(e).message);
    }
    if (mounted) setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return _column([
      ValueListenableBuilder<LocalYtDlpStatus>(
        valueListenable: widget.store.ytdlp,
        builder: (context, status, _) {
          final outcome = _outcome;
          return OnbCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (status.state == LocalYtDlpState.checking)
                      const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      Icon(
                        status.isReady ? TablerIcons.circle_check_filled : TablerIcons.brand_youtube,
                        size: 22,
                        color: scheme.primary,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(switch (status.state) {
                        LocalYtDlpState.checking => l10n.onbYtChecking,
                        LocalYtDlpState.ready => l10n.onbYtReady(status.version ?? ""),
                        LocalYtDlpState.unsupported => l10n.onbYtUnsupported,
                        LocalYtDlpState.notInstalled || LocalYtDlpState.broken => l10n.onbYtMissing,
                      }),
                    ),
                  ],
                ),
                if (status.problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(status.problem!, style: Theme.of(context).textTheme.bodySmall),
                  ),
                for (final step in _steps)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.label),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: switch (step.state) {
                            InstallStepState.pending || InstallStepState.failed => 0,
                            InstallStepState.running => step.progress,
                            InstallStepState.done || InstallStepState.skipped => 1,
                          },
                        ),
                      ],
                    ),
                  ),
                if (!status.isReady && status.state != LocalYtDlpState.unsupported) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _withJs,
                    onChanged: _installing ? null : (v) => setState(() => _withJs = v ?? false),
                    title: Text(l10n.onbYtDeno),
                  ),
                  FilledButton.icon(
                    key: const ValueKey("onboarding-ytdlp-install"),
                    onPressed: _installing || status.state == LocalYtDlpState.checking ? null : _install,
                    icon: const Icon(TablerIcons.download, size: 18),
                    label: Text(l10n.onbYtInstall),
                  ),
                  if (_installing)
                    TextButton(onPressed: () => _cancel?.cancel(), child: Text(l10n.ytdlpCancel))
                  else
                    TextButton(onPressed: _useExisting, child: Text(l10n.onbYtExisting)),
                ],
                if (outcome != null && !outcome.ok) OutcomeLine(ok: false, text: outcome.message ?? ""),
              ],
            ),
          );
        },
      ),
    ]);
  }
}

// ---------------------------------------------------------------- appearance

class ThemeStep extends StatelessWidget {
  const ThemeStep({super.key, required this.store});

  final OnboardingStore store;

  static const accents = <Color?>[
    null,
    Color(0xFF00A4DC),
    Color(0xFF7C4DFF),
    Color(0xFFE91E63),
    Color(0xFFFF5252),
    Color(0xFFFF9800),
    Color(0xFFFFC107),
    Color(0xFF4CAF50),
    Color(0xFF009688),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mode = store.read(Prefs.themeMode);
    final accent = store.read(Prefs.accent);
    final ambient = store.read(Prefs.ambient);
    Widget modeTile(ThemeMode value, IconData icon, String label) =>
        ChoiceTile(icon: icon, title: label, selected: mode == value, onTap: () => store.write(Prefs.themeMode, value));
    return _column([
      ChoiceRow(
        minWidth: 100,
        children: [
          modeTile(ThemeMode.system, TablerIcons.brightness_auto, l10n.system),
          modeTile(ThemeMode.light, TablerIcons.sun, l10n.light),
          modeTile(ThemeMode.dark, TablerIcons.moon_stars, l10n.dark),
        ],
      ),
      _Heading(l10n.onbThemeAccent),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final color in accents)
            _Swatch(
              color: color,
              label: color == null ? l10n.onbThemeDefault : "#${color.toARGB32().toRadixString(16).substring(2)}",
              selected: accent?.toARGB32() == color?.toARGB32(),
              onTap: () => store.write(Prefs.accent, color),
            ),
        ],
      ),
      _Heading(l10n.onbThemeBackground),
      ChoiceRow(
        minWidth: 100,
        children: [
          for (final (value, icon, label) in [
            ("off", TablerIcons.square, l10n.desktopStyleAmbientOff),
            ("colors", TablerIcons.color_swatch, l10n.desktopStyleAmbientColors),
            ("cover", TablerIcons.photo, l10n.desktopStyleAmbientCover),
          ])
            ChoiceTile(
              icon: icon,
              title: label,
              selected: ambient == value,
              onTap: () => store.write(Prefs.ambient, value),
            ),
        ],
      ),
      const SizedBox(height: 14),
      OnbCard(
        child: Column(
          children: [
            SwitchListTile.adaptive(
              secondary: const Icon(TablerIcons.album),
              title: Text(l10n.albumColorsTitle),
              subtitle: Text(l10n.albumColorsSubtitle),
              value: store.read(Prefs.albumColors),
              onChanged: (value) => store.write(Prefs.albumColors, value),
            ),
            _Toggle(store, Prefs.amoled, TablerIcons.contrast, l10n.onbThemeAmoled),
            if (onDesktop) _Toggle(store, Prefs.reduceEffects, TablerIcons.bolt_off, l10n.onbThemeReduce),
          ],
        ),
      ),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.label, required this.selected, required this.onTap});

  final Color? color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedScale(
            scale: selected ? 1.18 : 1,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                gradient: color == null
                    ? SweepGradient(colors: [scheme.primary, scheme.tertiary, scheme.primary])
                    : null,
                border: Border.all(color: selected ? scheme.onSurface : Colors.transparent, width: 3),
              ),
              child: selected ? const Icon(TablerIcons.check, size: 18, color: Colors.white) : null,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- home

class HomeStep extends StatelessWidget {
  const HomeStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sections = store.read(Prefs.homeSections);
    final layout = store.read(Prefs.homeLayout);
    final rows = layout.rows(sections);
    final level = store.read(Prefs.discovery);
    final grid = store.read(Prefs.grid);

    /// A starting point; every module stays free to move afterwards.
    Widget preset(IconData icon, String title, String body, HomeLayout value) => ChoiceTile(
      icon: icon,
      title: title,
      subtitle: body,
      selected: HomeLayout.of(rows) == HomeLayout.of(value.rows(sections)),
      onTap: () => store.write(Prefs.homeLayout, value),
    );

    return _column([
      ChoiceRow(
        minWidth: 160,
        children: [
          preset(
            TablerIcons.sparkles,
            l10n.onbHomeSmart,
            l10n.onbHomeSmartBody,
            HomeLayout.suggestions(sections.length),
          ),
          preset(
            TablerIcons.layout_list,
            l10n.onbHomeCustom,
            l10n.onbHomeCustomBody,
            HomeLayout.sectionsFirst(sections.length),
          ),
          preset(
            TablerIcons.layout_dashboard,
            l10n.onbHomeBoth,
            l10n.onbHomeBothBody,
            HomeLayout.everything(sections.length),
          ),
        ],
      ),
      _Heading(l10n.homeModulesTitle),
      OnbCard(
        child: HomeLayoutEditor(
          rows: rows,
          onChanged: (next) {
            store.write(Prefs.homeSections, HomeLayout.sectionsOf(next));
            store.write(Prefs.homeLayout, HomeLayout.of(next));
          },
        ),
      ),
      Center(
        child: TextButton.icon(
          icon: const Icon(TablerIcons.settings, size: 16),
          label: Text(l10n.onbHomeEdit),
          onPressed: () => openFromOnboarding(context, store, HomeScreenSettingsScreen.routeName),
        ),
      ),
      _Heading(l10n.onbHomeDiscovery),
      SegmentedButton<DiscoveryLevel>(
        segments: [
          ButtonSegment(value: DiscoveryLevel.familiar, label: Text(l10n.smartHomeFamiliar)),
          ButtonSegment(value: DiscoveryLevel.balanced, label: Text(l10n.smartHomeBalanced)),
          ButtonSegment(value: DiscoveryLevel.explore, label: Text(l10n.smartHomeExplore)),
        ],
        selected: {level},
        onSelectionChanged: (s) => store.write(Prefs.discovery, s.first),
      ),
      _Heading(l10n.onbHomeLibraryView),
      ChoiceRow(
        minWidth: 120,
        children: [
          ChoiceTile(
            icon: TablerIcons.layout_grid,
            title: l10n.onbGrid,
            selected: grid,
            onTap: () => store.write(Prefs.grid, true),
          ),
          ChoiceTile(
            icon: TablerIcons.list,
            title: l10n.onbList,
            selected: !grid,
            onTap: () => store.write(Prefs.grid, false),
          ),
        ],
      ),
    ]);
  }
}

// ---------------------------------------------------------------- control bar

class ControlBarStep extends StatelessWidget {
  const ControlBarStep({super.key, required this.store, required this.music});

  final OnboardingStore store;
  final OnboardingMusic music;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget chip(Pref<bool> pref, IconData icon, String label) => FilterChip(
      avatar: Icon(icon, size: 16),
      // The icon stays; the fill says what is on.
      showCheckmark: false,
      label: Text(label),
      selected: store.read(pref),
      onSelected: (v) => store.write(pref, v),
    );
    return _column([
      ControlBarPreview(store: store, music: music, desktop: onDesktop),
      const SizedBox(height: 8),
      Text(l10n.onbBarPreviewHint, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 12),
      OnbCard(
        child: Column(
          children: [
            _Toggle(store, Prefs.waveform, TablerIcons.wave_sine, l10n.onbBarWaveform),
            _Toggle(store, Prefs.spectrum, TablerIcons.chart_bar, l10n.onbBarSpectrum),
            if (store.read(Prefs.spectrum))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.onbBarStyle, style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final style in VisualizerStyle.values)
                          ChoiceChip(
                            label: Text(style.label(l10n)),
                            selected: store.read(Prefs.spectrumStyle) == style,
                            onSelected: (_) => store.write(Prefs.spectrumStyle, style),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            if (onDesktop)
              _Toggle(store, Prefs.bigCover, TablerIcons.photo, l10n.onbBarBigCover)
            else ...[
              _Toggle(store, Prefs.barProgress, TablerIcons.progress, l10n.onbBarProgress),
              _Toggle(store, Prefs.featureChips, TablerIcons.badges, l10n.onbBarChips),
              _Toggle(store, Prefs.hideBottomActions, TablerIcons.layout_bottombar_collapse, l10n.onbBarBottom),
            ],
          ],
        ),
      ),
      if (!onDesktop) ...[
        _Heading(l10n.onbBarNotification),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            chip(Prefs.notifShuffle, TablerIcons.arrows_shuffle, l10n.onbBarShuffle),
            chip(Prefs.notifFavorite, TablerIcons.heart, l10n.onbBarFavorite),
            chip(Prefs.notifStop, TablerIcons.player_stop, l10n.onbBarStop),
            chip(Prefs.notifSeek, TablerIcons.arrows_horizontal, l10n.onbBarSeek),
          ],
        ),
      ],
    ]);
  }
}

// ---------------------------------------------------------------- sound

class SoundStep extends StatelessWidget {
  const SoundStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final crossfade = store.read(Prefs.crossfade).clamp(0, 12);
    return _column([
      OnbCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(TablerIcons.arrows_join),
                const SizedBox(width: 12),
                Expanded(child: Text(l10n.onbSoundCrossfade)),
                Text(crossfade == 0 ? l10n.onbSoundCrossfadeOff : l10n.onbSoundSeconds(crossfade)),
              ],
            ),
            Slider(
              max: 12,
              divisions: 12,
              value: crossfade.toDouble(),
              label: "$crossfade",
              onChanged: (v) => store.write(Prefs.crossfade, v.round()),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      OnbCard(
        child: Column(
          children: [
            _Toggle(store, Prefs.normalize, TablerIcons.volume, l10n.onbSoundNormalize),
            _Toggle(store, Prefs.autoRadio, TablerIcons.radio, l10n.onbSoundRadio),
            _Toggle(store, Prefs.animatedLyrics, TablerIcons.microphone_2, l10n.onbSoundAnimated),
            _Toggle(store, Prefs.wordLyrics, TablerIcons.letter_case, l10n.onbSoundWord),
            if (store.read(Prefs.wordLyrics))
              _Toggle(store, Prefs.netease, TablerIcons.cloud_search, l10n.onbSoundNetease),
            ListTile(
              leading: const Icon(TablerIcons.adjustments),
              title: Text(l10n.onbSoundEqualizer),
              trailing: const Icon(TablerIcons.chevron_right),
              onTap: () => openFromOnboarding(context, store, EqualizerSettingsScreen.routeName),
            ),
          ],
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- online services

class OnlineStep extends StatefulWidget {
  const OnlineStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  State<OnlineStep> createState() => _OnlineStepState();
}

class _OnlineStepState extends State<OnlineStep> {
  late final _token = TextEditingController(text: widget.store.read(Prefs.listenBrainzToken));
  Outcome? _outcome;
  bool _busy = false;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final token = _token.text.trim();
    if (token.isEmpty) return;
    setState(() {
      _busy = true;
      _outcome = null;
    });
    Outcome outcome;
    try {
      outcome = await widget.store.checkListenBrainz(token);
    } catch (e) {
      outcome = Outcome(false, "$e");
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final outcome = _outcome;
    Widget link(IconData icon, String title, String subtitle, String route) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: FilledButton.tonal(
        onPressed: () => openFromOnboarding(context, widget.store, route),
        child: Text(l10n.onbSetUp),
      ),
    );
    return _column([
      OnbCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _token,
              obscureText: true,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.onbListenBrainz,
                prefixIcon: const Icon(TablerIcons.brain, size: 18),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _connect,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(TablerIcons.link, size: 18),
              label: Text(l10n.onbListenBrainzConnect),
            ),
            if (outcome != null)
              OutcomeLine(ok: outcome.ok, text: outcome.ok ? l10n.onbListenBrainzOk : l10n.onbListenBrainzBad),
          ],
        ),
      ),
      const SizedBox(height: 12),
      OnbCard(
        child: Column(
          children: [
            link(TablerIcons.broadcast, l10n.onbLastFm, l10n.onbLastFmBody, ScrobblingSettingsScreen.routeName),
            // Desktops set yt-dlp up in a step of its own.
            if (!kIsWeb && !onDesktop)
              link(TablerIcons.brand_youtube, l10n.onbYoutube, l10n.onbYoutubeBody, YtDlpSettingsScreen.routeName),
          ],
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- discord

class DiscordStep extends StatelessWidget {
  const DiscordStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final enabled = store.read(Prefs.discord);
    final icon = store.read(Prefs.discordIcon);
    return _column([
      AnimatedOpacity(
        opacity: enabled ? 1 : 0.45,
        duration: const Duration(milliseconds: 250),
        child: OnbCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Image.asset(icon.toImage(), width: 52, height: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.onbDiscordPreview, style: theme.textTheme.labelMedium),
                    Text(OnboardingMusic.title, style: theme.textTheme.titleSmall),
                    Text(OnboardingMusic.artist, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      OnbCard(child: _Toggle(store, Prefs.discord, TablerIcons.brand_discord, l10n.discordRPCSettingTitle)),
      if (enabled) ...[
        _Heading(l10n.discordRPCIconSettingTitle),
        ChoiceRow(
          minWidth: 110,
          children: [
            for (final value in DiscordRpcIcon.values)
              _IconChoice(icon: value, selected: icon == value, onTap: () => store.write(Prefs.discordIcon, value)),
          ],
        ),
      ],
    ]);
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({required this.icon, required this.selected, required this.onTap});

  final DiscordRpcIcon icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: icon.toLocalisedString(context),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: scheme.surfaceContainerHigh,
            border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: Image.asset(icon.toImage(), height: 40),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- privacy

class PrivacyStep extends StatelessWidget {
  const PrivacyStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _column([
      OnbCard(
        child: Column(
          children: [
            _Toggle(store, Prefs.analytics, TablerIcons.chart_bar, l10n.uiShareAnonymousUsageCounts),
            _Toggle(store, Prefs.bugReports, TablerIcons.bug, l10n.uiSendAnonymousBugReports),
            if (!kIsWeb && (onDesktop || defaultTargetPlatform == TargetPlatform.android))
              _Toggle(store, Prefs.autoUpdate, TablerIcons.refresh, l10n.onbUpdates),
          ],
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- done

class DoneStep extends StatelessWidget {
  const DoneStep({super.key, required this.store});

  final OnboardingStore store;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget further(IconData icon, String label, String route) => ActionChip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      onPressed: () => openFromOnboarding(context, store, route),
    );
    return _column([
      Center(
        child: Chip(
          avatar: const Icon(TablerIcons.server, size: 16),
          label: Text(l10n.onbDoneSources(store.sources.length)),
        ),
      ),
      _Heading(l10n.onbDoneFurther),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (!kIsWeb) further(TablerIcons.download, l10n.onbDoneDownloads, DownloadsSettingsScreen.routeName),
          further(TablerIcons.layout_dashboard, l10n.onbHomeEdit, HomeScreenSettingsScreen.routeName),
          further(TablerIcons.settings, l10n.onbDoneAllSettings, SettingsScreen.routeName),
        ],
      ),
    ]);
  }
}
