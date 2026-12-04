import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/smart_playlist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

Future<SmartPlaylist?> showSmartPlaylistEditor(BuildContext context, {SmartPlaylist? existing}) {
  return showDialog<SmartPlaylist>(
    context: context,
    builder: (_) => _SmartPlaylistEditorDialog(existing: existing),
  );
}

class _SmartPlaylistEditorDialog extends StatefulWidget {
  const _SmartPlaylistEditorDialog({this.existing});
  final SmartPlaylist? existing;

  @override
  State<_SmartPlaylistEditorDialog> createState() => _SmartPlaylistEditorDialogState();
}

class _SmartPlaylistEditorDialogState extends State<_SmartPlaylistEditorDialog> {
  late final SmartPlaylist _draft;
  late final TextEditingController _nameController;
  late final TextEditingController _limitController;

  @override
  void initState() {
    super.initState();
    _draft =
        widget.existing?.copy() ??
        SmartPlaylist(
          id: "smart-${DateTime.now().microsecondsSinceEpoch}",
          name: context.l10n.uiNewSmartPlaylist,
          rules: [SmartRule(field: SmartField.artist, op: SmartOp.contains, value: "")],
        );
    _nameController = TextEditingController(text: _draft.name);
    _limitController = TextEditingController(text: _draft.limit?.toString() ?? "");
  }

  @override
  void dispose() {
    _nameController.dispose();
    _limitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.existing == null ? context.l10n.uiNewSmartPlaylist : context.l10n.uiEditSmartPlaylist),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: InputDecoration(labelText: context.l10n.uiName),
                onChanged: (v) => _draft.name = v,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(context.l10n.uiMatch),
                  const SizedBox(width: 12),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: true, label: Text(context.l10n.uiAll2)),
                      ButtonSegment(value: false, label: Text(context.l10n.uiAny)),
                    ],
                    selected: {_draft.matchAll},
                    onSelectionChanged: (s) => setState(() => _draft.matchAll = s.first),
                  ),
                  Text(context.l10n.uiOfTheRules),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _draft.rules.length; i++) _ruleRow(i),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(
                    () => _draft.rules.add(SmartRule(field: SmartField.title, op: SmartOp.contains, value: "")),
                  ),
                  icon: const Icon(TablerIcons.plus, size: 18),
                  label: Text(context.l10n.uiAddRule),
                ),
              ),
              const Divider(),
              Row(
                children: [
                  Text(context.l10n.uiSortBy),
                  const SizedBox(width: 12),
                  DropdownButton<SmartSort>(
                    value: _draft.sort,
                    onChanged: (v) => setState(() => _draft.sort = v!),
                    items: SmartSort.values.map((s) => DropdownMenuItem(value: s, child: Text(s.label))).toList(),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: _draft.descending ? context.l10n.uiDescending : context.l10n.uiAscending,
                    onPressed: () => setState(() => _draft.descending = !_draft.descending),
                    icon: Icon(_draft.descending ? TablerIcons.sort_descending : TablerIcons.sort_ascending),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(context.l10n.uiLimit),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _limitController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(hintText: "none"),
                      onChanged: (v) => _draft.limit = int.tryParse(v.trim()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.uiCancel)),
        FilledButton(
          onPressed: () {
            _draft.name = _nameController.text.trim().isEmpty
                ? context.l10n.uiSmartPlaylist
                : _nameController.text.trim();
            Navigator.of(context).pop(_draft);
          },
          child: Text(context.l10n.uiSave),
        ),
      ],
      backgroundColor: theme.colorScheme.surfaceContainerHigh,
    );
  }

  Widget _ruleRow(int index) {
    final rule = _draft.rules[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: DropdownButton<SmartField>(
              isExpanded: true,
              value: rule.field,
              onChanged: (v) => setState(() => rule.field = v!),
              items: SmartField.values.map((f) => DropdownMenuItem(value: f, child: Text(f.label))).toList(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: DropdownButton<SmartOp>(
              isExpanded: true,
              value: rule.op,
              onChanged: (v) => setState(() => rule.op = v!),
              items: SmartOp.values.map((o) => DropdownMenuItem(value: o, child: Text(o.label))).toList(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: rule.field.isBool
                ? DropdownButton<String>(
                    isExpanded: true,
                    value: (rule.value.toLowerCase() == "true" || rule.value.toLowerCase() == "yes") ? "true" : "false",
                    onChanged: (v) => setState(() => rule.value = v!),
                    items: [
                      DropdownMenuItem(value: "true", child: Text(context.l10n.uiYes)),
                      DropdownMenuItem(value: "false", child: Text(context.l10n.uiNo)),
                    ],
                  )
                : _RuleValueField(key: ObjectKey(rule), rule: rule),
          ),
          IconButton(
            icon: const Icon(TablerIcons.x, size: 18),
            onPressed: _draft.rules.length == 1 ? null : () => setState(() => _draft.rules.removeAt(index)),
          ),
        ],
      ),
    );
  }
}

/// The value box of one rule. Owns its controller so rebuilding the dialog (changing another rule, removing one)
/// doesn't reset the text, cursor and keyboard state of the boxes.
class _RuleValueField extends StatefulWidget {
  const _RuleValueField({super.key, required this.rule});

  final SmartRule rule;

  @override
  State<_RuleValueField> createState() => _RuleValueFieldState();
}

class _RuleValueFieldState extends State<_RuleValueField> {
  late final TextEditingController _controller = TextEditingController(text: widget.rule.value)
    ..selection = TextSelection.collapsed(offset: widget.rule.value.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: widget.rule.field.isNumeric ? TextInputType.number : TextInputType.text,
      decoration: const InputDecoration(isDense: true, hintText: "value"),
      onChanged: (v) => widget.rule.value = v,
    );
  }
}
