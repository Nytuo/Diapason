import 'package:diapason/components/finamp_app_bar_back_button.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/services/backends/backend_registry.dart';
import 'package:diapason/services/tag_editor/sidecar/tag_sidecar_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// Sets up the tag writer (a feature of the Diapason Sidecar) of each Subsonic source.
class TaggerSettingsScreen extends StatelessWidget {
  const TaggerSettingsScreen({super.key});

  static const routeName = "/settings/tagger";

  @override
  Widget build(BuildContext context) {
    final sources = GetIt.instance<BackendRegistry>().ofKind(MediaSourceKind.subsonic).toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.taggerTitle), leading: FinampAppBarBackButton()),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 200),
        children: [
          Text(context.l10n.taggerIntro),
          if (sources.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 24), child: Text(context.l10n.taggerNoSource)),
          for (final source in sources) _SourceTagger(sourceId: source.sourceId, name: source.config.name),
        ],
      ),
    );
  }
}

class _SourceTagger extends StatefulWidget {
  const _SourceTagger({required this.sourceId, required this.name});

  final String sourceId;
  final String name;

  @override
  State<_SourceTagger> createState() => _SourceTaggerState();
}

class _SourceTaggerState extends State<_SourceTagger> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  String? _status;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    TaggerSettings.load(widget.sourceId).then((settings) {
      if (!mounted) return;
      _url.text = settings.url;
      _token.text = settings.token;
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final settings = TaggerSettings(url: _url.text.trim(), token: _token.text.trim());
    setState(() {
      _busy = true;
      _status = null;
    });
    String status;
    var failed = false;
    try {
      await settings.save(widget.sourceId);
      if (!settings.isConfigured) {
        status = l10n.taggerCleared;
      } else {
        status = await TaggerClient(settings).check() ? l10n.taggerOkReadOnly : l10n.taggerOk;
      }
    } catch (e) {
      status = "$e";
      failed = true;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = status;
        _failed = failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(labelText: context.l10n.taggerUrl, hintText: "http://192.168.1.10:8688"),
          ),
          TextField(
            controller: _token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: context.l10n.taggerToken),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(TablerIcons.plug_connected, size: 18),
            label: Text(context.l10n.taggerSave),
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status!, style: TextStyle(color: _failed ? Theme.of(context).colorScheme.error : null)),
            ),
        ],
      ),
    );
  }
}
