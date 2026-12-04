import 'package:diapason/screens/tv/ui/tv_cards.dart';
import 'package:diapason/screens/tv/ui/tv_focus.dart';
import 'package:diapason/screens/tv/ui/tv_screen.dart';
import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/screens/login_screen.dart';
import 'package:diapason/screens/tv/tv_landing.dart';
import 'package:diapason/screens/tv/tv_source_offer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// First launch of a TV that has no accounts. Typing a server address and a password with a remote is miserable, so
/// the phone does it: this screen waits for accounts sent from Diapason Connect, with typing as the way out.
class TvSetupScreen extends StatelessWidget {
  const TvSetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TvSourceOfferListener(
      onImported: () {
        if (!context.mounted) return;
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const TvLanding()));
      },
      child: TvScreen(
        child: TvRows(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: TvStyle.marginX, vertical: TvStyle.marginY),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Builder(
                      builder: (context) =>
                          Icon(TablerIcons.device_mobile, size: 64, color: Theme.of(context).colorScheme.primary),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      context.l10n.uiSetUpFromYourPhone,
                      textAlign: TextAlign.center,
                      style: TvStyle.title.copyWith(fontSize: 32),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.l10n.ui1OpenDiapasonOnYourPhone,
                      style: TvStyle.body.copyWith(fontSize: 16, color: TvStyle.textDim, height: 1.7),
                    ),
                    const SizedBox(height: 30),
                    TvButton(
                      autofocus: true,
                      icon: TablerIcons.keyboard,
                      label: context.l10n.uiEnterTheDetailsHereInstead,
                      onPressed: () =>
                          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
