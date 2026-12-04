import 'package:diapason/extensions/localizations.dart';
import 'package:diapason/models/media_source.dart';
import 'package:diapason/models/tv_profile.dart';
import 'package:diapason/services/backends/media_source_service.dart';
import 'package:diapason/services/tv/tv_profile_service.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

/// What to call the accounts of whoever is listening: the user and server of a single one, the names of several.
String? tvAccountsSummary(List<MediaSourceConfig> accounts) {
  if (accounts.isEmpty) return null;
  if (accounts.length > 1) return accounts.map((a) => a.name).join(", ");
  final only = accounts.single;
  return [only.username, only.name].where((s) => s.isNotEmpty).toSet().join(" · ");
}

/// Who is logged in: the TV profile that is listening and its accounts. Before there is any profile (an account was
/// only just added to a fresh install), the account itself.
({String name, String detail, TvProfile? profile})? tvCurrentAccount(BuildContext context) {
  final services = GetIt.instance;
  final profiles = services.isRegistered<TvProfileService>() ? services<TvProfileService>() : null;
  final active = profiles?.active;
  if (profiles != null && active != null) {
    return (
      name: active.name,
      detail: tvAccountsSummary(profiles.sourcesOf(active)) ?? context.l10n.uiAccount(0, "s"),
      profile: active,
    );
  }
  if (!services.isRegistered<MediaSourceService>()) return null;
  final account = services<MediaSourceService>().sources.where((s) => s.enabled && s.kind.isConfigurable).firstOrNull;
  if (account == null) return null;
  return (name: account.username.isEmpty ? account.name : account.username, detail: account.name, profile: null);
}
