import 'package:diapason/screens/tv/ui/tv_detail.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/components/AlbumScreen/album_screen_content.dart';
import 'package:diapason/components/now_playing_bar.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AlbumScreen extends ConsumerWidget {
  const AlbumScreen({super.key, this.parent, this.genreFilter});

  static const routeName = "/music/album";

  /// The album to show. Can also be provided as an argument in a named route
  final BaseItemDto? parent;

  // The genreFilter to apply
  final BaseItemDto? genreFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BaseItemDto resolvedParent = parent ?? ModalRoute.settingsOf(context)!.arguments as BaseItemDto;

    if (DeviceFormFactorDetector.current.isTv) return TvAlbumScreen(item: resolvedParent);

    return Scaffold(
      extendBody: true,
      body: AlbumScreenContent(parent: resolvedParent, genreFilter: genreFilter),
      bottomNavigationBar: const NowPlayingBar(),
    );
  }
}
