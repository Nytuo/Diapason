import 'package:diapason/models/jellyfin_models.dart';
import 'package:diapason/services/lyrics/lyrics_sources.dart';
import 'package:diapason/services/metadata_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

/// Makes the player show lyrics that were just written into [track]: what it had fetched is dropped, and the track's
/// own lyrics win over any source picked or upgraded to before. [removed] goes back to the automatic choice.
Future<void> refreshLyricsAfterSave(BaseItemDto track, {required bool removed}) async {
  if (GetIt.instance.isRegistered<LyricsSources>()) {
    await GetIt.instance<LyricsSources>().choices.choose(track.id, removed ? null : LyricsOrigin.server);
  }
  if (GetIt.instance.isRegistered<ProviderContainer>()) {
    GetIt.instance<ProviderContainer>()
      ..invalidate(chosenLyricsProvider(track.id))
      ..invalidate(metadataProvider);
  }
}
