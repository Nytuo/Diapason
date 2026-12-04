import 'package:diapason/components/lyrics_source_chip.dart';
import 'package:diapason/l10n/app_localizations.dart';
import 'package:diapason/services/tag_editor/audio_tags.dart';
import 'package:diapason/services/tag_editor/lyrics_search.dart';
import 'package:diapason/services/tag_editor/tag_edit_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// Lyrics from the player's providers for the edited track. Tapping one shows it in full; pops with the text to put
/// in the lyrics tag.
class LyricsSearchDialog extends StatefulWidget {
  const LyricsSearchDialog({super.key, required this.session, this.search});

  final TagEditSession session;

  /// Injectable for tests.
  final TagLyricsSearch? search;

  @override
  State<LyricsSearchDialog> createState() => _LyricsSearchDialogState();
}

class _LyricsSearchDialogState extends State<LyricsSearchDialog> {
  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TagLyricsSearch _search = widget.search ?? TagLyricsSearch();
  List<LyricsCandidate>? _results;
  bool _busy = false;

  AudioTags get _tags => widget.session.edited.first;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: _tags[TagField.title]);
    _artist = TextEditingController(text: _tags.all(TagField.artists).firstOrNull);
    _run();
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final results = await _search.search(
      widget.session.tracks.first.item,
      title: _title.text,
      artist: _artist.text,
      album: _tags[TagField.album],
    );
    if (mounted) {
      setState(() {
        _results = results;
        _busy = false;
      });
    }
  }

  Future<void> _preview(LyricsCandidate candidate) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _LyricsPreviewDialog(candidate: candidate),
    );
    if (text != null && mounted) Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l.tagEditorLyricsSearchTitle),
      content: SizedBox(
        width: 640,
        height: 520,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _title,
                    decoration: InputDecoration(labelText: l.tagEditorFieldTitle, isDense: true),
                    onSubmitted: (_) => _run(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _artist,
                    decoration: InputDecoration(labelText: l.tagEditorFieldArtists, isDense: true),
                    onSubmitted: (_) => _run(),
                  ),
                ),
                IconButton(
                  tooltip: l.tagEditorMatchSearch,
                  onPressed: _busy ? null : _run,
                  icon: const Icon(TablerIcons.search),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: _results == null
                  ? const SizedBox.shrink()
                  : _results!.isEmpty
                  ? Center(child: Text(l.lyricsNoResults))
                  : ListView.builder(
                      itemCount: _results!.length,
                      itemBuilder: (context, i) {
                        final c = _results![i];
                        return ListTile(
                          title: Text([c.source, ?c.detail].join(" · "), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(c.plainText, maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: LyricsSyncBadge(c.sync),
                          onTap: () => _preview(c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(l.tagEditorCancel))],
    );
  }
}

class _LyricsPreviewDialog extends StatelessWidget {
  const _LyricsPreviewDialog({required this.candidate});

  final LyricsCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final word = candidate.wordText;
    final synced = candidate.syncedText;
    return AlertDialog(
      title: Text(candidate.source),
      content: SizedBox(
        width: 480,
        height: 420,
        child: SingleChildScrollView(child: SelectableText(word ?? synced ?? candidate.plainText)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.tagEditorCancel)),
        if (synced == null)
          FilledButton(onPressed: () => Navigator.pop(context, candidate.plainText), child: Text(l.tagEditorLyricsUse))
        else ...[
          TextButton(
            onPressed: () => Navigator.pop(context, candidate.plainText),
            child: Text(l.tagEditorLyricsUsePlain),
          ),
          if (word == null)
            FilledButton(onPressed: () => Navigator.pop(context, synced), child: Text(l.tagEditorLyricsUseSynced))
          else ...[
            TextButton(onPressed: () => Navigator.pop(context, synced), child: Text(l.tagEditorLyricsUseSynced)),
            FilledButton(onPressed: () => Navigator.pop(context, word), child: Text(l.tagEditorLyricsUseWords)),
          ],
        ],
      ],
    );
  }
}
