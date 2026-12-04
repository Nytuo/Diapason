import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/utils/tv_zoom.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// A text field for the remote. It is landed on like any button; the keyboard only comes up once it is pressed, and
/// the focus comes back to it afterwards. Works inside a [Form].
class TvField extends StatefulWidget {
  const TvField({
    super.key,
    required this.label,
    this.controller,
    this.initialValue,
    this.hint,
    this.helper,
    this.obscure = false,
    this.readOnly = false,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.done,
    this.validator,
    this.onChanged,
    this.onSaved,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final String? hint;
  final String? helper;
  final bool obscure;
  final bool readOnly;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final FormFieldSetter<String>? onSaved;

  /// What the keyboard's own "done" does, instead of going back to the field.
  final ValueChanged<String>? onSubmitted;

  @override
  State<TvField> createState() => _TvFieldState();
}

class _TvFieldState extends State<TvField> {
  final _box = FocusNode(debugLabel: "TV field box");
  final _text = FocusNode(debugLabel: "TV field text", skipTraversal: true);

  @override
  void dispose() {
    _box.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const none = InputBorder.none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TvPressable(
          focusNode: _box,
          autofocus: widget.autofocus,
          onPressed: widget.readOnly ? () {} : _text.requestFocus,
          builder: (context, focused) => TvFocusFrame(
            focused: focused,
            radius: 12,
            scale: 1.0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 9),
              decoration: BoxDecoration(color: TvStyle.surface, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.label, style: TvStyle.caption.copyWith(fontSize: 11)),
                  TextFormField(
                    controller: widget.controller,
                    initialValue: widget.initialValue,
                    focusNode: _text,
                    readOnly: widget.readOnly,
                    obscureText: widget.obscure,
                    autocorrect: false,
                    keyboardType: widget.keyboardType,
                    textInputAction: widget.textInputAction,
                    validator: widget.validator,
                    onChanged: widget.onChanged,
                    onSaved: widget.onSaved,
                    onFieldSubmitted: widget.onSubmitted ?? (_) => _box.requestFocus(),
                    style: TvStyle.body.copyWith(fontSize: 16),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: widget.hint,
                      hintStyle: TvStyle.body.copyWith(fontSize: 16, color: Colors.white30),
                      errorMaxLines: 2,
                      contentPadding: const EdgeInsets.only(top: 3),
                      border: none,
                      enabledBorder: none,
                      focusedBorder: none,
                      errorBorder: none,
                      focusedErrorBorder: none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.helper != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(widget.helper!, style: TvStyle.caption.copyWith(fontSize: 11)),
          ),
      ],
    );
  }
}

/// A full-width choice: an icon, what it is, and a line about it.
class TvRow extends StatelessWidget {
  const TvRow({
    super.key,
    required this.title,
    required this.onPressed,
    this.icon,
    this.leading,
    this.subtitle,
    this.trailing,
    this.autofocus = false,
  });

  final String title;
  final IconData? icon;
  final Widget? leading;
  final String? subtitle;
  final IconData? trailing;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TvPressable(
    autofocus: autofocus,
    onPressed: onPressed,
    builder: (context, focused) {
      final color = focused ? TvStyle.onFocused : TvStyle.text;
      final dim = color.withValues(alpha: 0.65);
      return Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: focused ? TvStyle.surfaceFocused : TvStyle.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            if (leading != null || icon != null) ...[
              leading ?? Icon(icon, size: 22, color: color),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TvStyle.body.copyWith(color: color),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TvStyle.caption.copyWith(color: dim),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), Icon(trailing, size: 18, color: dim)],
          ],
        ),
      );
    },
  );
}

/// A page to fill in or choose from: a narrow column down the middle, scrolling with the focus.
class TvFormPage extends StatelessWidget {
  const TvFormPage({super.key, required this.title, required this.children, this.subtitle, this.width = 560});

  final String title;
  final String? subtitle;
  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => TvRows(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: TvStyle.marginY),
      child: Center(
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, textAlign: TextAlign.center, style: TvStyle.title),
              if (subtitle != null && subtitle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    style: TvStyle.body.copyWith(color: TvStyle.textDim),
                  ),
                ),
              const SizedBox(height: 22),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// A card over the screen, for a short question or form. Back closes it.
class TvDialog extends StatelessWidget {
  const TvDialog({super.key, required this.title, required this.children, this.width = 400});

  final String title;
  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => TvNative(
    referenceWidth: TvScreen.width,
    child: Theme(
      data: TvStyle.theme(Theme.of(context)),
      child: Material(
        type: MaterialType.transparency,
        child: TvRows(
          child: Center(
            child: Container(
              width: width,
              margin: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: const Color(0xFF1B1C22), borderRadius: BorderRadius.circular(18)),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: DefaultTextStyle.merge(
                  style: TvStyle.body,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TvStyle.heading),
                      const SizedBox(height: 14),
                      ...children,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Asks a yes-or-no question. [confirmFirst] puts the focus on yes; leave it off for anything that destroys.
Future<bool> showTvConfirm(
  BuildContext context, {
  required String title,
  required String confirm,
  String? message,
  String? cancel,
  bool confirmFirst = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => TvDialog(
      title: title,
      width: 440,
      children: [
        if (message != null) ...[
          Text(message, style: TvStyle.body.copyWith(color: TvStyle.textDim)),
          const SizedBox(height: 20),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TvButton(
              icon: TablerIcons.x,
              label: cancel ?? context.l10n.uiCancel,
              autofocus: !confirmFirst,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(width: 12),
            TvButton(
              icon: TablerIcons.check,
              label: confirm,
              autofocus: confirmFirst,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// Offers a short list of things to do, and gives back the one picked.
Future<T?> showTvChoices<T>(
  BuildContext context, {
  required String title,
  required List<({IconData icon, String label, T value})> choices,
}) => showDialog<T>(
  context: context,
  builder: (context) => TvDialog(
    title: title,
    children: [
      for (final (i, choice) in choices.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TvRow(
            icon: choice.icon,
            title: choice.label,
            autofocus: i == 0,
            onPressed: () => Navigator.of(context).pop(choice.value),
          ),
        ),
    ],
  ),
);
