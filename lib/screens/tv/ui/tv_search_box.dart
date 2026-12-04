import 'dart:async';

import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// A box to search with. It takes the remote like any button; the keyboard only comes up once it is pressed.
class TvSearchBox extends StatefulWidget {
  const TvSearchBox({super.key, required this.hint, required this.onQuery, this.autofocus = false});

  final String hint;

  /// Told what to look for once the typing pauses or is submitted.
  final ValueChanged<String> onQuery;
  final bool autofocus;

  @override
  State<TvSearchBox> createState() => _TvSearchBoxState();
}

class _TvSearchBoxState extends State<TvSearchBox> {
  static const _typingPause = Duration(milliseconds: 450);

  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: "TV search field", skipTraversal: true);
  final _box = FocusNode(debugLabel: "TV search box");
  Timer? _pause;
  String _query = "";

  void _changed(String value) {
    _pause?.cancel();
    _pause = Timer(_typingPause, () => _search(value));
  }

  void _search(String value) {
    _pause?.cancel();
    if (!mounted || value.trim() == _query) return;
    _query = value.trim();
    widget.onQuery(_query);
  }

  @override
  void dispose() {
    _pause?.cancel();
    _text.dispose();
    _field.dispose();
    _box.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TvPressable(
    focusNode: _box,
    autofocus: widget.autofocus,
    centerOnFocus: false,
    onPressed: _field.requestFocus,
    builder: (context, focused) => TvFocusFrame(
      focused: focused,
      radius: 24,
      scale: 1.0,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(color: TvStyle.surface, borderRadius: BorderRadius.circular(24)),
        child: Row(
          children: [
            const Icon(TablerIcons.search, size: 20, color: TvStyle.textDim),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _field,
                style: TvStyle.body.copyWith(fontSize: 17),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration.collapsed(hintText: widget.hint),
                onChanged: _changed,
                onSubmitted: (value) {
                  _search(value);
                  _box.requestFocus();
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
