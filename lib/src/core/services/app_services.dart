import 'package:flutter/widgets.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/music/domain/music_parser.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';
import 'package:schlagier/src/features/music/presentation/qr_scanner_screen.dart';

typedef RoomServiceFactory = FirestoreRoomService Function();
typedef CatalogServiceFactory = MusicCatalogService Function();
typedef TrackPlayerBuilder =
    Widget Function(
      TrackCard card,
      bool useMidTrack40sClip,
      int clipExtraSeconds,
    );

Widget defaultTrackPlayerBuilder(
  TrackCard card,
  bool useMidTrack40sClip,
  int clipExtraSeconds,
) {
  final ParsedTrack parsed = MusicParser.parse(card.effectiveQrCodeData ?? '');
  return parsed.provider == MusicProvider.youtube
      ? MusicPlayerScreen(
          track: parsed,
          useMidTrack40sClip: useMidTrack40sClip,
          clipExtraSeconds: clipExtraSeconds,
        )
      : QrScannerScreen(
          track: card,
          useMidTrack40sClip: useMidTrack40sClip,
          clipExtraSeconds: clipExtraSeconds,
        );
}

/// Lets the app (and tests) swap the backend services and the track player.
/// Defaults use the real Firebase-backed implementations, created lazily so
/// that local mode keeps working when Firebase is not initialised.
class AppServices extends InheritedWidget {
  const AppServices({
    super.key,
    this.roomServiceFactory = FirestoreRoomService.new,
    this.catalogServiceFactory = MusicCatalogService.new,
    this.trackPlayerBuilder = defaultTrackPlayerBuilder,
    required super.child,
  });

  final RoomServiceFactory roomServiceFactory;
  final CatalogServiceFactory catalogServiceFactory;
  final TrackPlayerBuilder trackPlayerBuilder;

  static AppServices of(BuildContext context) {
    final AppServices? scope = context
        .getInheritedWidgetOfExactType<AppServices>();
    return scope ?? const AppServices(child: SizedBox.shrink());
  }

  @override
  bool updateShouldNotify(AppServices oldWidget) => false;
}
