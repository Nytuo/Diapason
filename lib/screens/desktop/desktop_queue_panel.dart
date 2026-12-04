import 'package:diapason/components/PlayerScreen/queue_list.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/desktop/desktop_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// The header of a panel standing beside the content (lyrics, queue): its name and a way to close it.
class DesktopSidePanelHeader extends StatelessWidget {
  const DesktopSidePanelHeader({super.key, required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = DesktopThemeScope.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: 18, right: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.title.copyWith(fontSize: 15)),
          ),
          Material(
            type: MaterialType.transparency,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              iconSize: 18,
              color: p.textSecondary,
              icon: const Icon(TablerIcons.x),
              onPressed: onClose,
            ),
          ),
        ],
      ),
    );
  }
}

/// The play queue beside whatever page is open, so it can be followed and rearranged while browsing.
class DesktopQueuePanel extends StatefulWidget {
  const DesktopQueuePanel({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<DesktopQueuePanel> createState() => _DesktopQueuePanelState();
}

class _DesktopQueuePanelState extends State<DesktopQueuePanel> {
  final _scroll = ScrollController();
  final _previousTracksHeader = GlobalKey();
  final _jumpToCurrent = GlobalKey<JumpToCurrentButtonState>();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        DesktopSidePanelHeader(title: context.l10n.queue, onClose: widget.onClose),
        Expanded(
          // The rows paint their highlights on a material of their own, above the panel's fill.
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                QueueList(
                  scrollController: _scroll,
                  previousTracksHeaderKey: _previousTracksHeader,
                  jumpToCurrentKey: _jumpToCurrent,
                ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: JumpToCurrentButton(key: _jumpToCurrent, previousTracksHeaderKey: _previousTracksHeader),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
