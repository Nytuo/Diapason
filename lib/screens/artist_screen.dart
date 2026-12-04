import 'package:diapason/screens/tv/ui/tv_detail.dart';
import 'package:diapason/utils/device_form_factor.dart';
import 'package:diapason/components/ArtistScreen/artist_screen_content.dart';
import 'package:diapason/components/now_playing_bar.dart';
import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/finamp_user_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

class ArtistScreen extends ConsumerWidget {
  const ArtistScreen({super.key, this.widgetArtist, this.genreFilter});

  static const routeName = "/music/artist";

  /// The artist to show. Can also be provided as an argument in a named route
  final BaseItemDto? widgetArtist;

  // The genreFilter to apply
  final BaseItemDto? genreFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BaseItemDto artist = widgetArtist ?? ModalRoute.settingsOf(context)!.arguments as BaseItemDto;
    final finampUserHelper = GetIt.instance<FinampUserHelper>();

    if (DeviceFormFactorDetector.current.isTv) return TvArtistScreen(artist: artist);

    return Scaffold(
      extendBody: true,
      body: ArtistScreenContent(
        parent: artist,
        library: finampUserHelper.currentUser?.currentView,
        genreFilter: genreFilter,
      ),
      bottomNavigationBar: const NowPlayingBar(),
    );
  }
}
