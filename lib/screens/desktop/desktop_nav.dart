import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

enum DesktopNav {
  home(TablerIcons.home, null),
  albums(TablerIcons.disc, ContentType.albums),
  artists(TablerIcons.users, ContentType.performingArtists),
  songs(TablerIcons.music, ContentType.tracks),
  genres(TablerIcons.tags, ContentType.genres),
  playlists(TablerIcons.playlist, ContentType.playlists),
  smart(TablerIcons.bolt, null),
  discover(TablerIcons.compass, ContentType.discover),
  youtube(TablerIcons.brand_youtube, null),
  radio(TablerIcons.radio, null),
  folders(TablerIcons.folder, null),
  queue(TablerIcons.list_numbers, null);

  const DesktopNav(this.icon, this.contentType);

  final IconData icon;
  final ContentType? contentType;

  /// The sidebar entry this page sits under as a tab, if it has none of its own.
  DesktopNavGroup? get group => DesktopNavGroup.values.where((g) => g.pages.contains(this)).firstOrNull;

  String get label => switch (this) {
    DesktopNav.home => GlobalSnackbar.requireL10n.uiHome2,
    DesktopNav.albums => GlobalSnackbar.requireL10n.uiAlbums2,
    DesktopNav.artists => GlobalSnackbar.requireL10n.uiArtists,
    DesktopNav.songs => GlobalSnackbar.requireL10n.uiSongs,
    DesktopNav.genres => GlobalSnackbar.requireL10n.uiGenres,
    DesktopNav.playlists => GlobalSnackbar.requireL10n.uiPlaylists,
    DesktopNav.smart => GlobalSnackbar.requireL10n.uiSmart,
    DesktopNav.discover => GlobalSnackbar.requireL10n.uiDiscover,
    DesktopNav.youtube => GlobalSnackbar.requireL10n.uiYoutube,
    DesktopNav.radio => GlobalSnackbar.requireL10n.uiRadio,
    DesktopNav.folders => GlobalSnackbar.requireL10n.uiFolders,
    DesktopNav.queue => GlobalSnackbar.requireL10n.uiQueue,
  };
}

/// One sidebar entry holding several pages, shown as tabs above the content.
enum DesktopNavGroup {
  library(TablerIcons.books, [
    DesktopNav.albums,
    DesktopNav.artists,
    DesktopNav.songs,
    DesktopNav.genres,
    DesktopNav.folders,
  ]),
  explore(TablerIcons.compass, [DesktopNav.discover, DesktopNav.radio, DesktopNav.youtube]);

  const DesktopNavGroup(this.icon, this.pages);

  final IconData icon;
  final List<DesktopNav> pages;

  String get label => switch (this) {
    DesktopNavGroup.library => GlobalSnackbar.requireL10n.uiLibrary,
    DesktopNavGroup.explore => GlobalSnackbar.requireL10n.uiExplore,
  };
}
