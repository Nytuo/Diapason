import 'dart:async';

import 'package:diapason/components/MusicScreen/item_wrapper.dart';
import 'package:diapason/components/global_snackbar.dart';
import 'package:diapason/models/finamp_models.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/screens/album_screen.dart';
import 'package:diapason/screens/artist_screen.dart';
import 'package:diapason/screens/genre_screen.dart';
import 'package:diapason/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

/// A queue named after the list the tracks were picked from.
QueueItemSource tvListSource(String name) => QueueItemSource.rawId(
  type: QueueItemSourceType.unknown,
  name: QueueItemSourceName(type: QueueItemSourceNameType.preTranslated, pretranslatedName: name),
  id: "tv:$name",
);

Future<void> tvPlay(
  List<BaseItemDto> tracks,
  QueueItemSource source, {
  int? startingIndex,
  bool shuffle = false,
}) async {
  if (tracks.isEmpty) return;
  try {
    await GetIt.instance<QueueService>().startPlayback(
      items: tracks,
      source: source,
      startingIndex: startingIndex,
      order: shuffle ? FinampPlaybackOrder.shuffled : FinampPlaybackOrder.linear,
    );
  } catch (e) {
    GlobalSnackbar.error(e);
  }
}

/// What a press on [item] does: albums, artists and the like open their page, a track plays along with the other
/// tracks of [list].
void tvOpen(BuildContext context, BaseItemDto item, {List<BaseItemDto>? list, QueueItemSource? source}) {
  switch (BaseItemDtoType.fromItem(item)) {
    case BaseItemDtoType.track:
      final tracks = list?.where((i) => BaseItemDtoType.fromItem(i) == BaseItemDtoType.track).toList() ?? [item];
      final index = tracks.indexOf(item);
      unawaited(
        tvPlay(
          index < 0 ? [item] : tracks,
          source ?? tvListSource(item.name ?? ""),
          startingIndex: index < 0 ? 0 : index,
        ),
      );
    case BaseItemDtoType.artist:
      unawaited(Navigator.of(context).pushNamed(ArtistScreen.routeName, arguments: item));
    case BaseItemDtoType.genre:
      unawaited(Navigator.of(context).pushNamed(GenreScreen.routeName, arguments: item));
    default:
      unawaited(Navigator.of(context).pushNamed(AlbumScreen.routeName, arguments: item));
  }
}

/// The full menu of [item], reached by holding the select button.
void tvMenu(BuildContext context, BaseItemDto item) => openItemMenu(context: context, item: item);
