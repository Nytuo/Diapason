import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/components/connect_devices.dart';
import 'package:diapason/services/connect/connect_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

/// Diapason Connect's devices, outside the player. Playback is normally moved from the devices button of the player
/// (the output menu); this page lists the same devices and also offers sending accounts to a TV.
class ConnectScreen extends StatelessWidget {
  const ConnectScreen({super.key});

  static const routeName = "/connect";

  ConnectService get _connect => GetIt.instance<ConnectService>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Diapason Connect"),
        actions: [
          IconButton(
            tooltip: context.l10n.uiLookAgain,
            icon: const Icon(TablerIcons.refresh),
            onPressed: () async {
              await _connect.stopDiscovery();
              await _connect.startDiscovery();
            },
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text(context.l10n.uiPickADeviceToPlayThere, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ),
          const ConnectDeviceList(),
        ],
      ),
    );
  }
}
