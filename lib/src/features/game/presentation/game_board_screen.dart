import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/core/widgets/beta_release_widgets.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/game/presentation/power_up_presentation.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class GameBoardScreen extends StatefulWidget {
  const GameBoardScreen({
    super.key,
    required this.firebaseReady,
    this.roomCode = 'DEMO42',
    this.playerName = '',
    this.initialRoom,
  });

  final bool firebaseReady;
  final String roomCode;
  final String playerName;
  final GameRoom? initialRoom;

  @override
  State<GameBoardScreen> createState() => _GameBoardScreenState();
}

class _GameBoardScreenState extends State<GameBoardScreen> {
  late GameRoom room;
  late GameStatus _lastStatus;

  FirestoreRoomService? _roomService;
  StreamSubscription<GameRoom>? _roomSubscription;

  String? _myPlayerId;
  String _syncInfo = 'Local mode';
  bool _connecting = false;
  bool _actionInFlight = false;
  String? _lastRoundSummary;
  String? _lastPresenceNotice;
  final List<String> _activityFeed = <String>[];
  String? _pendingPlaybackTrackId;
  String? _playedTrackId;
  String? _guessFeedback;
  Route<void>? _trackPlayerRoute;

  final TextEditingController _titleGuessController = TextEditingController();
  final TextEditingController _artistGuessController = TextEditingController();

  final List<TrackCard> _drawPile = <TrackCard>[];
  final Random _random = Random.secure();

  bool get _isRealtime => _roomService != null && _myPlayerId != null;

  bool get _trackPlaybackPending =>
      room.currentTrack != null &&
      room.currentTrack!.id == _pendingPlaybackTrackId;

  bool get _hasPlayedCurrentTrack =>
      room.currentTrack != null && room.currentTrack!.id == _playedTrackId;

  bool get _challengeActionsBlocked =>
      _trackPlaybackPending || _connecting || _actionInFlight;

  String _localizedSyncInfo() {
    const String prefix = 'Realtime room: ';
    if (_syncInfo.startsWith(prefix)) {
      return tr(
        context,
        'Realtime room: {code}',
        args: <String, Object?>{'code': _syncInfo.substring(prefix.length)},
      );
    }
    return tr(context, _syncInfo);
  }

  PlayerState get _viewer {
    if (_myPlayerId != null) {
      final PlayerState? remotePlayer = room.players[_myPlayerId!];
      if (remotePlayer != null) {
        return remotePlayer;
      }
    }
    return room.activePlayer;
  }

  bool get _isMyTurn {
    if (_myPlayerId == null) {
      return true;
    }
    return room.turnPlayerId == _myPlayerId;
  }

  String get _viewerPlayerId {
    if (_myPlayerId != null) {
      return _myPlayerId!;
    }
    return room.activePlayer.id;
  }

  @override
  void initState() {
    super.initState();
    room = widget.initialRoom == null
        ? GameRoom.demo()
        : GameRoom.fromMap(
            widget.initialRoom!.roomCode,
            widget.initialRoom!.toMap(),
          );
    if (!widget.firebaseReady) {
      _drawPile.addAll(
        room.players.values.expand((PlayerState player) => player.timeline),
      );
    }
    _lastStatus = room.status;
    if (widget.firebaseReady) {
      unawaited(_connectRealtime());
    } else {
      _syncInfo = 'Local mode (Firebase unavailable)';
      _recordActivity('Opened table in local mode.');
    }
  }

  @override
  void dispose() {
    _roomSubscription?.cancel();
    _revision.dispose();
    _titleGuessController.dispose();
    _artistGuessController.dispose();
    super.dispose();
  }

  Future<void> _connectRealtime() async {
    final AppServices services = AppServices.of(context);
    await _roomSubscription?.cancel();
    _roomSubscription = null;
    setState(() {
      _connecting = true;
      _syncInfo = 'Connecting to Firebase...';
    });

    try {
      final FirestoreRoomService service = services.roomServiceFactory();
      final String uid = await service.ensureSignedIn();
      final String? packId = room.selectedPackId;
      if (packId == null) {
        throw RoomActionException(message: 'No track pack selected.');
      }
      _drawPile
        ..clear()
        ..addAll(await services.catalogServiceFactory().loadTracks(packId));

      // The player already joined via the lobby; re-saving the room here
      // would be rejected by rules for non-turn-holder members.
      final StreamSubscription<GameRoom> subscription = service
          .watchRoom(widget.roomCode)
          .listen(
            (GameRoom remoteRoom) {
              if (!mounted) {
                return;
              }
              _applyRoom(remoteRoom);
            },
            onError: (Object _) {
              if (!mounted) {
                return;
              }
              setState(() {
                _syncInfo = 'Realtime error. Fallback to local mode.';
                _roomService = null;
                _myPlayerId = null;
              });
            },
          );

      if (!mounted) {
        await subscription.cancel();
        return;
      }

      setState(() {
        _roomService = service;
        _myPlayerId = uid;
        _roomSubscription = subscription;
        _syncInfo = 'Realtime room: ${widget.roomCode}';
      });
      _recordActivity('Connected to table ${widget.roomCode}.');
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _syncInfo = 'Firebase not configured. Running local mode.';
        _roomService = null;
        _myPlayerId = null;
      });
      _recordActivity('Realtime unavailable. Using local mode.');
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  TrackCard _drawNextCard() {
    final List<TrackCard> availableTracks = _drawPile
        .where((TrackCard track) => !room.usedTrackIds.contains(track.id))
        .toList(growable: false);
    if (availableTracks.isEmpty) {
      throw StateError('No unused tracks remain.');
    }
    return availableTracks[_random.nextInt(availableTracks.length)];
  }

  void _applyRoom(GameRoom updated) {
    final GameStatus previousStatus = _lastStatus;
    final GameRoom previousRoom = room;
    final String? roundSummary = _buildRoundSummary(previousRoom, updated);
    final _RoundOutcome? roundOutcome = _buildRoundOutcome(
      previousRoom,
      updated,
    );
    setState(() {
      room = updated;
      _lastStatus = updated.status;
      _lastRoundSummary = roundSummary;
    });
    if (_pendingPlaybackTrackId != null &&
        updated.currentTrack?.id != _pendingPlaybackTrackId) {
      final Route<void>? route = _trackPlayerRoute;
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
      _trackPlayerRoute = null;
      _pendingPlaybackTrackId = null;
      _playedTrackId = null;
    }
    _handleRoundPhaseEffects(previousStatus, updated.status);
    _showPresenceNoticeIfNeeded(previousRoom, updated);
    _showRoundSummaryIfNeeded(
      previousStatus,
      updated.status,
      roundSummary,
      roundOutcome,
    );

    if (previousStatus != GameStatus.gameOver &&
        updated.status == GameStatus.gameOver) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GameSummaryScreen(room: room)),
        );
      });
    }
  }

  String? _buildRoundSummary(GameRoom before, GameRoom after) {
    if (before.status != GameStatus.challenging ||
        after.status == GameStatus.challenging) {
      return _lastRoundSummary;
    }

    final List<String> cardWinners = <String>[];
    final List<String> tokenLosers = <String>[];

    for (final MapEntry<String, PlayerState> entry in after.players.entries) {
      final PlayerState? previous = before.players[entry.key];
      if (previous == null) {
        continue;
      }

      final PlayerState current = entry.value;
      if (current.timeline.length > previous.timeline.length) {
        cardWinners.add(current.name);
      }
      if (current.tokensCount < previous.tokensCount) {
        tokenLosers.add(current.name);
      }
    }

    if (cardWinners.isEmpty && tokenLosers.isEmpty) {
      return 'Round resolved: no card gained this time.';
    }

    final String winnersPart = cardWinners.isEmpty
        ? 'No player gained a card'
        : 'Card gained by ${cardWinners.join(', ')}';
    final String lossesPart = tokenLosers.isEmpty
        ? 'no token loss'
        : 'token spent by ${tokenLosers.join(', ')}';

    return '$winnersPart; $lossesPart.';
  }

  void _applyLocalUpdate(void Function() mutate) {
    final GameRoom previousRoom = GameRoom.fromMap(room.roomCode, room.toMap());
    mutate();
    final GameRoom updatedRoom = GameRoom.fromMap(room.roomCode, room.toMap());
    final GameStatus previousStatus = _lastStatus;
    final String? roundSummary = _buildRoundSummary(previousRoom, updatedRoom);
    final _RoundOutcome? roundOutcome = _buildRoundOutcome(
      previousRoom,
      updatedRoom,
    );

    setState(() {
      room = updatedRoom;
      _lastStatus = updatedRoom.status;
      _lastRoundSummary = roundSummary;
    });

    _handleRoundPhaseEffects(previousStatus, updatedRoom.status);
    _showRoundSummaryIfNeeded(
      previousStatus,
      updatedRoom.status,
      roundSummary,
      roundOutcome,
    );

    if (previousStatus != GameStatus.gameOver &&
        updatedRoom.status == GameStatus.gameOver) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GameSummaryScreen(room: room)),
        );
      });
    }
  }

  void _handleRoundPhaseEffects(GameStatus previous, GameStatus next) {
    return;
  }

  void _showRoundSummaryIfNeeded(
    GameStatus previous,
    GameStatus next,
    String? summary,
    _RoundOutcome? outcome,
  ) {
    if (summary == null ||
        previous != GameStatus.challenging ||
        next == GameStatus.challenging ||
        next == GameStatus.gameOver) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _recordActivity(summary);
      showDialog<void>(
        context: context,
        builder: (BuildContext context) {
          final Size screen = MediaQuery.sizeOf(context);
          final bool horizontal = screen.width > screen.height;
          final Widget continueButton = FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SzlagierColors.acceptance,
              foregroundColor: Colors.white,
              minimumSize: horizontal
                  ? const Size(200, 48)
                  : const Size.fromHeight(48),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr(context, 'Continue')),
          );
          if (!horizontal) {
            return AlertDialog(
              title: Text(
                tr(context, 'Round result'),
                textAlign: TextAlign.center,
              ),
              content: SingleChildScrollView(
                child: _RoundOutcomeCard(summary: summary, outcome: outcome),
              ),
              actions: <Widget>[
                SizedBox(width: double.infinity, child: continueButton),
              ],
            );
          }
          return AlertDialog(
            backgroundColor: SzlagierColors.panel,
            insetPadding: EdgeInsets.symmetric(
              horizontal: screen.width * 0.05,
              vertical: 8,
            ),
            contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: SzlagierColors.purple),
            ),
            elevation: 12,
            shadowColor: SzlagierColors.purple,
            content: SizedBox(
              width: screen.width * 0.9,
              child: _RoundOutcomeCard(
                summary: summary,
                outcome: outcome,
                horizontal: true,
              ),
            ),
            actionsAlignment: MainAxisAlignment.end,
            actions: <Widget>[continueButton],
          );
        },
      );
    });
  }

  Future<bool> _runRemoteAction(
    Future<void> Function(FirestoreRoomService service, String uid) action,
  ) async {
    final FirestoreRoomService? service = _roomService;
    final String? uid = _myPlayerId;
    if (service == null || uid == null || _actionInFlight) {
      return false;
    }

    setState(() {
      _actionInFlight = true;
    });

    try {
      await _runWithRetry(() => action(service, uid));
      return true;
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      _showInfo('Action failed. Try again.');
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }

    return false;
  }

  Future<void> _runWithRetry(Future<void> Function() action) async {
    const int maxAttempts = 3;
    int attempt = 0;

    while (true) {
      attempt += 1;
      try {
        await action();
        return;
      } on RoomActionException catch (error) {
        if (!error.retryable || attempt >= maxAttempts) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
    }
  }

  void _showInfo(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(context, message))));
  }

  void _recordActivity(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _activityFeed.insert(0, message);
      if (_activityFeed.length > 8) {
        _activityFeed.removeLast();
      }
    });
  }

  void _showPresenceNoticeIfNeeded(GameRoom previousRoom, GameRoom nextRoom) {
    if (previousRoom.roomCode != nextRoom.roomCode) {
      return;
    }

    final Set<String> previousPlayers = previousRoom.players.keys.toSet();
    final Set<String> nextPlayers = nextRoom.players.keys.toSet();
    final List<String> leftIds = previousPlayers
        .difference(nextPlayers)
        .toList(growable: false);

    if (leftIds.isEmpty && previousRoom.hostPlayerId == nextRoom.hostPlayerId) {
      return;
    }

    final List<String> messages = <String>[];
    if (leftIds.isNotEmpty) {
      final String leftNames = leftIds
          .map((String id) => previousRoom.players[id]?.name ?? 'A player')
          .join(', ');
      messages.add('Player left: $leftNames.');
    }

    if (previousRoom.hostPlayerId != nextRoom.hostPlayerId) {
      final String hostName =
          nextRoom.players[nextRoom.hostPlayerId]?.name ?? 'A player';
      messages.add('Host transferred to $hostName.');
    }

    final String notice = messages.join(' ');
    if (notice.isEmpty || notice == _lastPresenceNotice) {
      return;
    }

    _lastPresenceNotice = notice;
    _recordActivity(notice);
  }

  Future<void> _leaveTable() async {
    if (_actionInFlight) {
      return;
    }

    final bool confirmed = await _confirmLeaveTable();
    if (!confirmed) {
      return;
    }

    if (!_isRealtime) {
      _goBackToMultiplayerMenu();
      return;
    }

    final FirestoreRoomService? service = _roomService;
    final String? uid = _myPlayerId;
    if (service == null || uid == null) {
      _goBackToMultiplayerMenu();
      return;
    }

    setState(() {
      _actionInFlight = true;
    });

    try {
      await service.leaveRoom(roomCode: widget.roomCode, actorId: uid);
      await _roomSubscription?.cancel();
      _roomSubscription = null;
      if (!mounted) {
        return;
      }
      _goBackToMultiplayerMenu();
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      if (!mounted) return;
      _showInfo(tr(context, 'Could not leave table.'));
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }
  }

  Future<bool> _confirmLeaveTable() async {
    final bool? shouldLeave = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(tr(context, 'Leave table?')),
          content: Text(
            tr(
              context,
              'You will leave the current match and return to the multiplayer menu.',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr(context, 'Stay')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr(context, 'Leave table')),
            ),
          ],
        );
      },
    );

    return shouldLeave ?? false;
  }

  void _goBackToMultiplayerMenu() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) =>
            MultiplayerModeScreen(firebaseReady: widget.firebaseReady),
      ),
      (Route<dynamic> route) => false,
    );
  }

  void _startRound() {
    final TrackCard card = _drawNextCard();
    if (_isRealtime) {
      unawaited(_openPlayerAfterRemoteStart(card));
      return;
    }

    _applyLocalUpdate(() => room.startRound(card));
    _recordActivity('Started a new round.');
    unawaited(_openTrackPlayer(card));
  }

  Future<void> _openPlayerAfterRemoteStart(TrackCard card) async {
    final bool success = await _runRemoteAction(
      (FirestoreRoomService service, String uid) => service.startRound(
        roomCode: widget.roomCode,
        actorId: uid,
        track: card,
      ),
    );
    if (!success || !mounted) {
      return;
    }
    _recordActivity('Started a new round.');
    await _openTrackPlayer(card);
  }

  Future<void> _openTrackPlayer(TrackCard card) async {
    setState(() {
      _pendingPlaybackTrackId = card.id;
      _playedTrackId = card.id;
    });

    final TrackPlayerBuilder playerBuilder = AppServices.of(
      context,
    ).trackPlayerBuilder;
    final MaterialPageRoute<void> route = MaterialPageRoute<void>(
      builder: (BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: _revision,
        builder: (BuildContext context, int _, Widget? child) => Stack(
          children: <Widget>[
            playerBuilder(
              card,
              room.rules.useMidTrack40sClip,
              room.clipExtraSeconds,
            ),
            if (BetaFeatureFlags.enablePowerUps &&
                room.rules.enablePowerUps &&
                room.matchStarted)
              Positioned(
                right: 12,
                top: 4,
                child: SafeArea(
                  child: Material(
                    color: SzlagierColors.panel,
                    borderRadius: BorderRadius.circular(20),
                    child: IconButton(
                      tooltip: tr(context, 'Power-ups'),
                      color: SzlagierColors.purple,
                      onPressed: _showPowerUps,
                      icon: const Icon(Icons.bolt),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    _trackPlayerRoute = route;
    await Navigator.of(context).push(route);
    if (_trackPlayerRoute == route) _trackPlayerRoute = null;
    if (!mounted) {
      return;
    }
    setState(() {
      if (_pendingPlaybackTrackId == card.id) {
        _pendingPlaybackTrackId = null;
      }
    });
    _recordActivity('Playback closed for ${card.artist}.');
  }

  void _skipTrack() {
    final TrackCard replacement = _drawNextCard();
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.skipTrack(
            roomCode: widget.roomCode,
            actorId: uid,
            replacement: replacement,
          ),
        ),
      );
      return;
    }

    _applyLocalUpdate(() => room.skipCurrentTrack(replacement: replacement));
    _recordActivity('Skipped the current track.');
  }

  void _buyCard() {
    final TrackCard card = _drawNextCard();
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.buyCard(
            roomCode: widget.roomCode,
            actorId: uid,
            boughtCard: card,
          ),
        ),
      );
      return;
    }

    _applyLocalUpdate(() => room.buyCardWithoutGuess(boughtCard: card));
    _recordActivity('Bought a card without guessing.');
  }

  bool _canUsePowerUp(PowerUpType type) {
    if (_connecting ||
        _actionInFlight ||
        !room.matchStarted ||
        !BetaFeatureFlags.enablePowerUps ||
        !room.rules.enablePowerUps) {
      return false;
    }
    final bool beforePlacement =
        room.status == GameStatus.playing && room.currentTrack != null;
    switch (type) {
      case PowerUpType.bis:
        return _isMyTurn && beforePlacement && room.rules.useMidTrack40sClip;
      case PowerUpType.forcedTrackSwap:
        return !_isMyTurn &&
            beforePlacement &&
            _drawPile.any(
              (TrackCard track) => !room.usedTrackIds.contains(track.id),
            );
      case PowerUpType.vinylShield:
        return _isMyTurn && beforePlacement && !room.vinylShieldActive;
      case PowerUpType.goldenDecade:
        return _isMyTurn &&
            beforePlacement &&
            !room.goldenDecadeActive &&
            room.activePlayer.timeline.isNotEmpty;
      case PowerUpType.amnesty:
        return _isMyTurn && beforePlacement && !room.amnestyActive;
      case PowerUpType.micSteal:
        return !_isMyTurn &&
            room.status == GameStatus.challenging &&
            !room.vinylShieldActive &&
            !room.hasRespondedToChallenge(_viewerPlayerId) &&
            !room.micStealPlayers.contains(_viewerPlayerId);
      case PowerUpType.antiqueSale:
        return _isMyTurn &&
            room.status == GameStatus.playing &&
            room.currentTrack == null &&
            !room.antiqueSaleActive;
      case PowerUpType.duet:
        return _isMyTurn &&
            beforePlacement &&
            room.duetPartnerId == null &&
            room.players.length > 1;
    }
  }

  void _showPowerUps() {
    if (!BetaFeatureFlags.enablePowerUps) {
      _showInfo(tr(context, 'Coming soon in the full version of the game.'));
      return;
    }
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        title: Text(tr(dialogContext, 'Power-ups')),
        content: SizedBox(
          width: 460,
          child: ValueListenableBuilder<int>(
            valueListenable: _revision,
            builder: (BuildContext context, int _, Widget? child) {
              final PlayerState? player = room.players[_viewerPlayerId];
              if (player == null) {
                return Text(tr(context, 'Player left the room.'));
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      tr(
                        context,
                        'Your tokens: {count}',
                        args: <String, Object?>{'count': player.tokensCount},
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed:
                          player.tokensCount >= 2 &&
                              !_actionInFlight &&
                              !_connecting &&
                              room.matchStarted &&
                              room.status != GameStatus.gameOver
                          ? () => _buyPowerUp()
                          : null,
                      icon: const Icon(Icons.shopping_bag_outlined),
                      label: Text(
                        tr(context, 'Shop: random power-up (-2 tokens)'),
                      ),
                    ),
                    ExpansionTile(
                      key: const ValueKey<String>('shop-power-ups'),
                      title: Text(tr(context, 'Possible power-ups')),
                      children: <Widget>[
                        for (final PowerUpType type in PowerUpType.values)
                          _powerUpRow(
                            dialogContext,
                            type,
                            key: ValueKey<String>('shop-${type.name}'),
                            owned: false,
                          ),
                      ],
                    ),
                    if (player.powerUps.isEmpty)
                      Text(tr(context, 'No power-ups yet.')),
                    for (int i = 0; i < player.powerUps.length; i++)
                      _powerUpRow(
                        dialogContext,
                        player.powerUps[i],
                        key: ValueKey<String>('owned-power-up-$i'),
                        owned: true,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr(dialogContext, 'Close')),
          ),
        ],
      ),
    );
  }

  Widget _powerUpRow(
    BuildContext panelContext,
    PowerUpType type, {
    required Key key,
    required bool owned,
  }) {
    void showInfo() =>
        unawaited(_showPowerUpInfo(panelContext, type, allowUse: owned));

    return InkWell(
      key: key,
      onLongPress: showInfo,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            PowerUpIcon(type: type),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(context, type.nameKey))),
            IconButton(
              tooltip: tr(
                context,
                'Power-up information: {name}',
                args: <String, Object?>{'name': tr(context, type.nameKey)},
              ),
              onPressed: showInfo,
              icon: const Icon(Icons.info_outline),
            ),
            if (owned)
              FilledButton(
                onPressed: _canUsePowerUp(type)
                    ? () {
                        Navigator.of(panelContext).pop();
                        unawaited(_usePowerUp(type));
                      }
                    : null,
                child: Text(tr(context, 'Use')),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPowerUpInfo(
    BuildContext panelContext,
    PowerUpType type, {
    required bool allowUse,
  }) async {
    if (!BetaFeatureFlags.enablePowerUps) {
      _showInfo(tr(context, 'Coming soon in the full version of the game.'));
      return;
    }
    final bool? use = await showDialog<bool>(
      context: panelContext,
      builder: (BuildContext infoContext) => ValueListenableBuilder<int>(
        valueListenable: _revision,
        builder: (BuildContext context, int _, Widget? child) {
          final bool canUse =
              allowUse &&
              (room.players[_viewerPlayerId]?.powerUps.contains(type) ??
                  false) &&
              _canUsePowerUp(type);
          return AlertDialog(
            key: const ValueKey<String>('power-up-info'),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 12,
            ),
            title: Row(
              children: <Widget>[
                PowerUpIcon(type: type),
                const SizedBox(width: 12),
                Expanded(child: Text(tr(context, type.nameKey))),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 440,
                child: Text(tr(context, type.rulesKey)),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(infoContext).pop(false),
                child: Text(tr(context, 'Close')),
              ),
              if (allowUse)
                FilledButton(
                  onPressed: canUse
                      ? () => Navigator.of(infoContext).pop(true)
                      : null,
                  child: Text(tr(context, 'Use')),
                ),
            ],
          );
        },
      ),
    );
    if (use != true || !mounted || !panelContext.mounted) return;
    if (!(room.players[_viewerPlayerId]?.powerUps.contains(type) ?? false) ||
        !_canUsePowerUp(type)) {
      _showInfo(tr(context, 'Power-up is unavailable.'));
      return;
    }
    Navigator.of(panelContext).pop();
    unawaited(_usePowerUp(type));
  }

  void _buyPowerUp() {
    if (!BetaFeatureFlags.enablePowerUps) {
      _showInfo(tr(context, 'Coming soon in the full version of the game.'));
      return;
    }
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) =>
              service.buyPowerUp(roomCode: widget.roomCode, actorId: uid),
        ),
      );
    } else {
      _applyLocalUpdate(() => room.buyPowerUp(_viewerPlayerId));
    }
  }

  Future<void> _usePowerUp(PowerUpType type) async {
    if (!BetaFeatureFlags.enablePowerUps) {
      _showInfo(tr(context, 'Coming soon in the full version of the game.'));
      return;
    }
    String? partnerId;
    if (type == PowerUpType.duet) {
      partnerId = await showDialog<String>(
        context: context,
        builder: (BuildContext context) => SimpleDialog(
          title: Text(tr(context, 'Choose a duet partner')),
          children: room.players.values
              .where((PlayerState player) => player.id != _viewerPlayerId)
              .map(
                (PlayerState player) => SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(player.id),
                  child: Text(player.name),
                ),
              )
              .toList(),
        ),
      );
      if (partnerId == null || !mounted) return;
    }
    TrackCard? replacement;
    if (type == PowerUpType.forcedTrackSwap) {
      try {
        replacement = _drawNextCard();
      } on StateError catch (error) {
        _showInfo(error.message);
        return;
      }
    }
    final String? expectedTrackId = room.currentTrack?.id;
    if (_isRealtime) {
      await _runRemoteAction(
        (FirestoreRoomService service, String uid) => service.usePowerUp(
          roomCode: widget.roomCode,
          actorId: uid,
          type: type,
          expectedTrackId: expectedTrackId,
          replacement: replacement,
          partnerId: partnerId,
        ),
      );
    } else {
      try {
        _applyLocalUpdate(
          () => room.usePowerUp(
            playerId: _viewerPlayerId,
            type: type,
            replacement: replacement,
            partnerId: partnerId,
          ),
        );
      } on StateError catch (error) {
        _showInfo(error.message);
      }
    }
  }

  void _placeActiveCard(int index) {
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.choosePlacement(
            roomCode: widget.roomCode,
            actorId: uid,
            index: index,
          ),
        ),
      );
      return;
    }

    _applyLocalUpdate(() => room.choosePlacementForActivePlayer(index));
    _recordActivity('Placed the current card on the timeline.');
  }

  void _submitGuess() {
    final String title = _titleGuessController.text;
    final String artist = _artistGuessController.text;
    setState(() {
      _guessFeedback =
          'Guess submitted. Other players will vote after the card is revealed.';
    });
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.submitGuess(
            roomCode: widget.roomCode,
            actorId: uid,
            title: title,
            artist: artist,
          ),
        ),
      );
    } else {
      _applyLocalUpdate(() => room.submitGuess(title: title, artist: artist));
    }
    _titleGuessController.clear();
    _artistGuessController.clear();
  }

  void _skipGuess() {
    setState(() {
      _guessFeedback =
          'Guess skipped. Other players can now challenge the placement.';
    });
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) =>
              service.skipGuess(roomCode: widget.roomCode, actorId: uid),
        ),
      );
      return;
    }
    _applyLocalUpdate(room.skipGuess);
  }

  void _reviewGuess(bool accepted) {
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.reviewGuess(
            roomCode: widget.roomCode,
            actorId: uid,
            accepted: accepted,
          ),
        ),
      );
      return;
    }
    _applyLocalUpdate(
      () => room.reviewGuess(playerId: _viewerPlayerId, accepted: accepted),
    );
  }

  void _placeChallengeToken(int index) {
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) =>
              service.placeChallengeToken(
                roomCode: widget.roomCode,
                actorId: uid,
                targetIndex: index,
              ),
        ),
      );
      return;
    }

    final String fallbackPlayer = room.players.keys.firstWhere(
      (String id) => id != room.turnPlayerId,
      orElse: () => room.turnPlayerId,
    );
    _applyLocalUpdate(
      () => room.placeChallengeToken(
        playerId: fallbackPlayer,
        targetIndex: index,
      ),
    );
    _recordActivity('Challenge token placed on slot $index.');
  }

  void _passChallenge() {
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) =>
              service.passChallenge(roomCode: widget.roomCode, actorId: uid),
        ),
      );
      return;
    }

    _applyLocalUpdate(() => room.passChallenge(playerId: _viewerPlayerId));
    _recordActivity('Passed on challenging this placement.');
  }

  void _revealRound() {
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) =>
              service.revealRound(roomCode: widget.roomCode, actorId: uid),
        ),
      );
      _titleGuessController.clear();
      _artistGuessController.clear();
      return;
    }

    _applyLocalUpdate(room.revealRound);
    _recordActivity('Round revealed.');
    _titleGuessController.clear();
    _artistGuessController.clear();
  }

  _RoundOutcome? _buildRoundOutcome(GameRoom before, GameRoom after) {
    if (before.status != GameStatus.challenging ||
        after.status == GameStatus.challenging ||
        before.currentTrack == null ||
        before.timeLocation == null) {
      return null;
    }

    final TrackCard track = before.currentTrack!;
    final List<TrackCard> timeline = before.activePlayer.timeline;
    int correctIndex = 0;
    while (correctIndex < timeline.length &&
        timeline[correctIndex].year <= track.year) {
      correctIndex += 1;
    }

    final String? winningChallengerId = before.placedTokens
        .where((PlacedToken token) => token.targetIndex == correctIndex)
        .map((PlacedToken token) => token.playerId)
        .cast<String?>()
        .firstWhere((String? _) => true, orElse: () => null);

    return _RoundOutcome(
      track: track,
      guessedIndex: before.timeLocation!,
      correctIndex: correctIndex,
      activePlayerName: before.activePlayer.name,
      challengerName: winningChallengerId == null
          ? null
          : before.players[winningChallengerId]?.name,
      guessedTitle: before.guessedTitle,
      guessedArtist: before.guessedArtist,
      timeline: timeline.toList(growable: false),
    );
  }

  void _toggleReady(bool value) {
    final String playerId = _viewerPlayerId;
    if (_isRealtime) {
      unawaited(
        _runRemoteAction(
          (FirestoreRoomService service, String uid) => service.toggleReady(
            roomCode: widget.roomCode,
            actorId: uid,
            isReady: value,
          ),
        ),
      );
      return;
    }

    final PlayerState? player = room.players[playerId];
    if (player == null) {
      return;
    }
    _applyLocalUpdate(() {
      player.isReady = value;
    });
    _recordActivity(value ? 'You are ready.' : 'You are not ready yet.');
  }

  final ValueNotifier<int> _revision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _revision.value++;
  }

  void _showDetails() {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        bool showPowerUps = false;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setDialogState) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 12,
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 820),
              decoration: SzlagierTheme.glow(color: SzlagierColors.purple),
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.info_outline,
                        color: SzlagierColors.pink,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(context, 'Details'),
                          style: Theme.of(dialogContext).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: tr(context, 'Close'),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Row(
                    children: <Widget>[
                      Semantics(
                        selected: !showPowerUps,
                        child: TextButton(
                          key: const ValueKey<String>('details-overview-tab'),
                          onPressed: () =>
                              setDialogState(() => showPowerUps = false),
                          style: TextButton.styleFrom(
                            foregroundColor: showPowerUps
                                ? null
                                : SzlagierColors.pink,
                          ),
                          child: Text(tr(context, 'Details')),
                        ),
                      ),
                      if (BetaFeatureFlags.enablePowerUps)
                        Semantics(
                          selected: showPowerUps,
                          child: TextButton(
                            key: const ValueKey<String>(
                              'details-power-ups-tab',
                            ),
                            onPressed: () =>
                                setDialogState(() => showPowerUps = true),
                            style: TextButton.styleFrom(
                              foregroundColor: showPowerUps
                                  ? SzlagierColors.pink
                                  : null,
                            ),
                            child: Text(tr(context, 'Power-ups')),
                          ),
                        ),
                    ],
                  ),
                  if (BetaFeatureFlags.isBetaBuild &&
                      !BetaFeatureFlags.enablePowerUps) ...<Widget>[
                    const SizedBox(height: 8),
                    const BetaFeatureNotice(),
                  ],
                  Flexible(
                    child: ValueListenableBuilder<int>(
                      valueListenable: _revision,
                      builder: (BuildContext context, int _, Widget? child) =>
                          SingleChildScrollView(
                            key: ValueKey<bool>(showPowerUps),
                            child: showPowerUps
                                ? Column(
                                    children: <Widget>[
                                      for (final PowerUpType type
                                          in PowerUpType.values)
                                        Padding(
                                          key: ValueKey<String>(
                                            'details-${type.name}',
                                          ),
                                          padding: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          child: PowerUpRulesTile(type: type),
                                        ),
                                    ],
                                  )
                                : _buildDetailsContent(),
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showMyTimeline() {
    final String playerId = _viewerPlayerId;
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => SafeArea(
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 12,
          ),
          child: Container(
            width: 760,
            height: 240,
            padding: const EdgeInsets.all(12),
            decoration: SzlagierTheme.glow(color: SzlagierColors.purple),
            child: ValueListenableBuilder<int>(
              valueListenable: _revision,
              builder: (BuildContext context, int _, Widget? child) {
                final PlayerState? player = room.players[playerId];
                final List<TrackCard> cards = player == null
                    ? <TrackCard>[]
                    : (List<TrackCard>.of(player.timeline)..sort(
                        (TrackCard a, TrackCard b) => a.year.compareTo(b.year),
                      ));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                player?.name ??
                                    tr(context, 'Player left the room.'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              if (player != null)
                                Text(
                                  tr(
                                    context,
                                    '{cards} cards • {tokens} tokens',
                                    args: <String, Object?>{
                                      'cards': cards.length,
                                      'tokens': player.tokensCount,
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          icon: const Icon(Icons.close),
                          label: Text(tr(context, 'Close')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: player == null
                          ? const SizedBox.shrink()
                          : cards.isEmpty
                          ? Center(
                              child: Text(
                                tr(context, 'No cards on your timeline.'),
                              ),
                            )
                          : ListView.builder(
                              key: const ValueKey<String>('my-timeline-list'),
                              scrollDirection: Axis.horizontal,
                              itemCount: cards.length,
                              itemBuilder: (BuildContext context, int index) {
                                final TrackCard card = cards[index];
                                return Container(
                                  width: 190,
                                  margin: const EdgeInsets.only(right: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: SzlagierTheme.panel(
                                    borderColor: SzlagierColors.purple,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        '${card.year}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                              color: SzlagierColors.purple,
                                            ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        card.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        card.artist,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailsContent() {
    final List<PlayerState> players = room.players.values.toList(
      growable: false,
    );
    final Widget playersColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _ProgressPanel(players: players, cardsToWin: room.rules.cardsToWin),
        const SizedBox(height: 12),
        _PlayersPanel(
          players: players,
          viewerId: _viewerPlayerId,
          onToggleReady: _toggleReady,
          toggleEnabled: !(_connecting || _actionInFlight),
        ),
      ],
    );
    final Widget activityColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _NowPlayingPanel(
          status: room.status,
          turnPlayerName: room.activePlayer.name,
          currentTrack: room.currentTrack,
          syncInfo: _localizedSyncInfo(),
          roomCode: widget.roomCode,
          waiting: !_isMyTurn,
          actionInFlight: _actionInFlight,
        ),
        const SizedBox(height: 12),
        if (room.currentTrack == null &&
            (room.players.length < 2 ||
                room.readyPlayersCount < 2)) ...<Widget>[
          _WaitingForPlayersPanel(
            playerCount: room.players.length,
            readyPlayersCount: room.readyPlayersCount,
          ),
          const SizedBox(height: 12),
        ],
        _PhaseGuidePanel(
          status: room.status,
          isMyTurn: _isMyTurn,
          currentTrackLoaded: room.currentTrack != null,
          trackPlayed: _hasPlayedCurrentTrack,
          challengeCount: room.placedTokens.length,
          readyPlayersCount: room.readyPlayersCount,
          trackPlaybackPending: _trackPlaybackPending,
        ),
        const SizedBox(height: 12),
        _MatchActivityFeed(entries: _activityFeed),
      ],
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              playersColumn,
              const SizedBox(height: 16),
              activityColumn,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: playersColumn),
            const SizedBox(width: 16),
            Expanded(child: activityColumn),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PlayerState active = room.activePlayer;
    final PlayerState viewer = _viewer;
    final List<PlayerState> players = room.players.values.toList(
      growable: false,
    );
    final bool controlsLocked = _connecting || _actionInFlight;
    final bool trackLocked = _trackPlaybackPending;
    final bool canStartRound =
        room.canStartRound && _isMyTurn && !controlsLocked;
    final bool canOpenCurrentTrack =
        (room.status == GameStatus.guessing ||
            room.status == GameStatus.playing) &&
        room.currentTrack != null &&
        _isMyTurn &&
        !controlsLocked;
    final bool canSkip =
        room.status == GameStatus.playing &&
        room.currentTrack != null &&
        _isMyTurn &&
        viewer.tokensCount >= 1 &&
        !trackLocked &&
        !controlsLocked;
    final bool canBuy =
        room.status == GameStatus.playing &&
        room.currentTrack == null &&
        _isMyTurn &&
        viewer.tokensCount >= (room.antiqueSaleActive ? 2 : 3) &&
        !controlsLocked;
    final bool canReveal =
        room.canReveal && _isMyTurn && !trackLocked && !controlsLocked;
    final bool showGuessPanel = room.status == GameStatus.guessing && _isMyTurn;
    final bool waitingForPlayers =
        room.currentTrack == null &&
        (room.players.length < 2 || room.readyPlayersCount < 2);

    final Widget statusSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _NowPlayingPanel(
          status: room.status,
          turnPlayerName: active.name,
          currentTrack: room.currentTrack,
          syncInfo: _localizedSyncInfo(),
          roomCode: widget.roomCode,
          waiting: !_isMyTurn,
          actionInFlight: _actionInFlight,
        ),
        const SizedBox(height: 16),
        if (widget.firebaseReady && !_isRealtime && !_connecting)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: _connectRealtime,
              child: Text(tr(context, 'Reconnect realtime')),
            ),
          ),
        const SizedBox(height: 8),
        if (waitingForPlayers) ...<Widget>[
          _WaitingForPlayersPanel(
            playerCount: room.players.length,
            readyPlayersCount: room.readyPlayersCount,
          ),
          const SizedBox(height: 12),
        ],
        _PhaseGuidePanel(
          status: room.status,
          isMyTurn: _isMyTurn,
          currentTrackLoaded: room.currentTrack != null,
          trackPlayed: _hasPlayedCurrentTrack,
          challengeCount: room.placedTokens.length,
          readyPlayersCount: room.readyPlayersCount,
          trackPlaybackPending: trackLocked,
        ),
      ],
    );
    final Widget timelineSection = _buildTimelineArea(active);
    final List<Widget> actionButtons = <Widget>[
      if (BetaFeatureFlags.enablePowerUps &&
          room.rules.enablePowerUps &&
          room.matchStarted)
        OutlinedButton.icon(
          onPressed: _showPowerUps,
          icon: const Icon(Icons.bolt),
          label: Text(
            tr(
              context,
              'Power-ups ({count})',
              args: <String, Object?>{'count': viewer.powerUps.length},
            ),
          ),
        ),
      if (!_isMyTurn && room.players.containsKey(_viewerPlayerId))
        OutlinedButton.icon(
          onPressed: _showMyTimeline,
          icon: const Icon(Icons.timeline),
          label: Text(
            tr(
              context,
              'My timeline ({count})',
              args: <String, Object?>{'count': viewer.timeline.length},
            ),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: SzlagierColors.purple,
            side: const BorderSide(color: SzlagierColors.purple),
          ),
        ),
      FilledButton(
        onPressed: canStartRound
            ? _startRound
            : canOpenCurrentTrack
            ? () => _openTrackPlayer(room.currentTrack!)
            : null,
        child: Text(tr(context, 'Play track')),
      ),
      OutlinedButton(
        onPressed: canSkip ? _skipTrack : null,
        child: Text(tr(context, 'Skip (-1 token)')),
      ),
      OutlinedButton(
        onPressed: canBuy ? _buyCard : null,
        child: Text(
          tr(
            context,
            room.antiqueSaleActive
                ? 'Buy card (-2 tokens)'
                : 'Buy card (-3 tokens)',
          ),
        ),
      ),
      FilledButton.tonal(
        onPressed: canReveal ? _revealRound : null,
        child: Text(tr(context, 'Reveal card')),
      ),
      if (room.status == GameStatus.guessReview &&
          !_isMyTurn &&
          !room.guessApprovals.containsKey(_viewerPlayerId)) ...<Widget>[
        FilledButton.tonal(
          style: FilledButton.styleFrom(
            backgroundColor: SzlagierColors.acceptance,
            foregroundColor: Colors.white,
          ),
          onPressed: () => _reviewGuess(true),
          child: Text(tr(context, 'Accept guess')),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: SzlagierColors.rejection,
            side: const BorderSide(color: SzlagierColors.rejection),
          ),
          onPressed: () => _reviewGuess(false),
          child: Text(tr(context, 'Reject guess')),
        ),
      ],
      if (room.status == GameStatus.challenging &&
          !_isMyTurn &&
          !room.vinylShieldActive &&
          !room.hasRespondedToChallenge(_viewerPlayerId))
        OutlinedButton(
          onPressed: _challengeActionsBlocked ? null : _passChallenge,
          child: Text(tr(context, 'Pass')),
        ),
    ];
    final Widget actionsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr(context, 'Round actions'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Wrap(spacing: 8, runSpacing: 8, children: actionButtons),
        ),
        if (BetaFeatureFlags.isBetaBuild &&
            !BetaFeatureFlags.enablePowerUps) ...<Widget>[
          const SizedBox(height: 8),
          const BetaFeatureNotice(),
        ],
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            children: <Widget>[
              Text(
                tr(
                  context,
                  'Your tokens: {count}',
                  args: <String, Object?>{'count': viewer.tokensCount},
                ),
                style: const TextStyle(color: SzlagierColors.token),
              ),
              Text(
                tr(
                  context,
                  'Ready players: {count}/2 required',
                  args: <String, Object?>{'count': room.readyPlayersCount},
                ),
              ),
              Text(
                tr(
                  context,
                  'Status: {status}',
                  args: <String, Object?>{
                    'status': tr(context, room.status.name),
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final Widget hudSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _ProgressPanel(players: players, cardsToWin: room.rules.cardsToWin),
        const SizedBox(height: 12),
        _PlayersPanel(
          players: players,
          viewerId: _viewerPlayerId,
          onToggleReady: _toggleReady,
          toggleEnabled: !controlsLocked,
        ),
      ],
    );
    final Widget infoSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (room.vinylShieldActive)
          Text(tr(context, 'Challenges are blocked by the vinyl shield.')),
        if (room.duetPartnerId != null &&
            room.players[room.duetPartnerId] != null)
          Text(
            tr(
              context,
              'Duet partner: {name}',
              args: <String, Object?>{
                'name': room.players[room.duetPartnerId]!.name,
              },
            ),
          ),
        if (!_isMyTurn)
          Text(
            tr(
              context,
              'Waiting for {name} to finish turn...',
              args: <String, Object?>{'name': room.activePlayer.name},
            ),
          ),
        if (!_isMyTurn &&
            room.status == GameStatus.challenging &&
            !room.vinylShieldActive)
          _ChallengeHint(
            tokens: viewer.tokensCount,
            hasResponded: room.hasRespondedToChallenge(_viewerPlayerId),
            allowWithoutTokens: room.rules.allowChallengeWithoutTokens,
          ),
        const SizedBox(height: 12),
        if (room.status == GameStatus.guessReview)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr(
                    context,
                    '{name} submitted this guess:',
                    args: <String, Object?>{'name': active.name},
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    context,
                    'Title: {value}',
                    args: <String, Object?>{'value': room.guessedTitle ?? '-'},
                  ),
                ),
                Text(
                  tr(
                    context,
                    'Artist: {value}',
                    args: <String, Object?>{'value': room.guessedArtist ?? '-'},
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    context,
                    'Vote whether the guess matches the revealed card.',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    context,
                    'Correct title: {value}',
                    args: <String, Object?>{
                      'value': room.currentTrack?.title ?? '-',
                    },
                  ),
                ),
                Text(
                  tr(
                    context,
                    'Correct artist: {value}',
                    args: <String, Object?>{
                      'value': room.currentTrack?.artist ?? '-',
                    },
                  ),
                ),
              ],
            ),
          ),
        if (_guessFeedback != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _guessFeedback!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );

    final bool wide = MediaQuery.sizeOf(context).width >= 700;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: wide ? 44 : null,
        title: Text(
          '${tr(context, 'Schlagier')} - ${tr(context, 'Virtual table')}',
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _showDetails,
            icon: const Icon(Icons.info_outline),
            label: Text(tr(context, 'Details')),
            style: TextButton.styleFrom(foregroundColor: SzlagierColors.pink),
          ),
          TextButton(
            onPressed: _actionInFlight ? null : _leaveTable,
            child: Text(tr(context, 'Leave table')),
          ),
        ],
      ),
      bottomSheet: showGuessPanel
          ? _GuessPanel(
              artistController: _artistGuessController,
              titleController: _titleGuessController,
              enabled: !controlsLocked,
              allowSingleGuess: room.amnestyActive,
              onSubmit: _submitGuess,
              onSkip: _skipGuess,
            )
          : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Key contentKey = ValueKey<String>(
              '${room.status.name}-${room.currentTrack?.id ?? 'idle'}-${room.readyPlayersCount}',
            );
            if (constraints.maxWidth < 700) {
              return SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Column(
                      key: contentKey,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        statusSection,
                        const SizedBox(height: 12),
                        timelineSection,
                        const SizedBox(height: 16),
                        actionsSection,
                        const SizedBox(height: 16),
                        hudSection,
                        const SizedBox(height: 12),
                        infoSection,
                        const SizedBox(height: 12),
                        _MatchActivityFeed(entries: _activityFeed),
                      ],
                    ),
                  ),
                ),
              );
            }
            final double bottomPad = showGuessPanel ? 140 : 12;
            final double timelineHeight =
                (constraints.maxHeight - 170 - bottomPad).clamp(170.0, 460.0);
            return SingleChildScrollView(
              child: Padding(
                key: contentKey,
                padding: EdgeInsets.fromLTRB(12, 8, 12, bottomPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          _isMyTurn
                              ? tr(context, 'Your turn')
                              : tr(
                                  context,
                                  '{name} is playing',
                                  args: <String, Object?>{'name': active.name},
                                ),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: _isMyTurn ? SzlagierColors.pink : null,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        Chip(
                          label: Text(
                            tr(
                              context,
                              'Status: {status}',
                              args: <String, Object?>{
                                'status': tr(context, room.status.name),
                              },
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        Chip(
                          label: Text(
                            tr(
                              context,
                              'Tokens: {count}',
                              args: <String, Object?>{
                                'count': viewer.tokensCount,
                              },
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                          labelStyle: const TextStyle(
                            color: SzlagierColors.token,
                          ),
                        ),
                        if (waitingForPlayers)
                          Text(tr(context, 'Waiting for players'))
                        else
                          _PhaseGuidePanel(
                            compact: true,
                            status: room.status,
                            isMyTurn: _isMyTurn,
                            currentTrackLoaded: room.currentTrack != null,
                            trackPlayed: _hasPlayedCurrentTrack,
                            challengeCount: room.placedTokens.length,
                            readyPlayersCount: room.readyPlayersCount,
                            trackPlaybackPending: trackLocked,
                          ),
                        if (waitingForPlayers)
                          FilledButton.tonal(
                            onPressed: controlsLocked
                                ? null
                                : () => _toggleReady(!viewer.isReady),
                            child: Text(
                              viewer.isReady
                                  ? tr(
                                      context,
                                      'Ready ({count}/2)',
                                      args: <String, Object?>{
                                        'count': room.readyPlayersCount,
                                      },
                                    )
                                  : tr(
                                      context,
                                      'I am ready ({count}/2)',
                                      args: <String, Object?>{
                                        'count': room.readyPlayersCount,
                                      },
                                    ),
                            ),
                          ),
                        if (widget.firebaseReady &&
                            !_isRealtime &&
                            !_connecting)
                          TextButton(
                            onPressed: _connectRealtime,
                            child: Text(tr(context, 'Reconnect realtime')),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _buildTimelineArea(active, height: timelineHeight),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: SzlagierTheme.glow(
                        color: SzlagierColors.purple,
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: actionButtons,
                      ),
                    ),
                    const SizedBox(height: 8),
                    infoSection,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTimelineArea(PlayerState active, {double? height}) {
    final bool roomy = height != null;
    final List<Widget> tape = <Widget>[];
    final bool showPlacement =
        room.status == GameStatus.challenging && room.timeLocation != null;
    final List<int> openChallengeSlots = showPlacement
        ? room.challengeSlots()
        : const <int>[];
    for (int i = 0; i <= active.timeline.length; i++) {
      final bool canPlace =
          room.status == GameStatus.playing &&
          room.currentTrack != null &&
          _isMyTurn &&
          !_trackPlaybackPending &&
          _hasPlayedCurrentTrack &&
          !_connecting &&
          !_actionInFlight;
      final bool isActivePlacement = showPlacement && i == room.timeLocation;
      final bool canChallengeHere =
          showPlacement &&
          !_isMyTurn &&
          !room.vinylShieldActive &&
          !room.hasRespondedToChallenge(_viewerPlayerId) &&
          !_challengeActionsBlocked &&
          (_viewer.tokensCount >= 1 ||
              room.rules.allowChallengeWithoutTokens) &&
          openChallengeSlots.contains(i);
      final List<String> challengerNames = room.placedTokens
          .where((PlacedToken token) => token.targetIndex == i)
          .map((PlacedToken token) => room.players[token.playerId]?.name ?? '?')
          .toList(growable: false);

      Widget slotButton;
      if (isActivePlacement) {
        slotButton = FilledButton.tonal(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          ),
          onPressed: null,
          child: Text(tr(context, 'Placed here')),
        );
      } else if (canChallengeHere) {
        slotButton = FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
            foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          onPressed: () => _placeChallengeToken(i),
          child: Text(tr(context, 'Challenge here')),
        );
      } else {
        slotButton = FilledButton.tonal(
          onPressed: canPlace ? () => _placeActiveCard(i) : null,
          child: const Text('+'),
        );
      }

      final Widget slotColumn = Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          slotButton,
          for (final String name in challengerNames)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Chip(
                label: Text(name, style: const TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
        ],
      );
      tape.add(
        Padding(
          key: ValueKey<String>('slot-$i'),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: roomy ? Center(child: slotColumn) : slotColumn,
        ),
      );

      if (i < active.timeline.length) {
        final TrackCard card = active.timeline[i];
        tape.add(
          Container(
            width: roomy ? 200 : 170,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: roomy
                    ? SzlagierColors.purple
                    : Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: roomy
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${card.year}',
                  style: roomy
                      ? Theme.of(context).textTheme.headlineMedium
                      : Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(card.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr(
            context,
            'Active timeline: {name}',
            args: <String, Object?>{'name': active.name},
          ),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (_isMyTurn && room.goldenDecadeSplitIndex != null)
          Text(
            tr(
              context,
              room.goldenDecadeIsBeforeSplit
                  ? 'Hint: at or before {year}'
                  : 'Hint: after {year}',
              args: <String, Object?>{
                'year': active.timeline[room.goldenDecadeSplitIndex!].year,
              },
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: height ?? 160,
          child: ListView(scrollDirection: Axis.horizontal, children: tape),
        ),
      ],
    );
  }
}

class _GuessPanel extends StatelessWidget {
  const _GuessPanel({
    required this.artistController,
    required this.titleController,
    required this.enabled,
    required this.allowSingleGuess,
    required this.onSubmit,
    required this.onSkip,
  });

  final TextEditingController artistController;
  final TextEditingController titleController;
  final bool enabled;
  final bool allowSingleGuess;
  final VoidCallback onSubmit;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final double availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).top -
        kToolbarHeight;
    return Material(
      color: SzlagierColors.panel,
      elevation: 16,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: max(80, availableHeight)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  tr(
                    context,
                    allowSingleGuess
                        ? 'Guess the title or artist (+1 token)'
                        : 'Guess the title (+1 token)',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: artistController,
                  enabled: enabled,
                  decoration: InputDecoration(labelText: tr(context, 'Artist')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: titleController,
                  enabled: enabled,
                  decoration: InputDecoration(labelText: tr(context, 'Title')),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: SzlagierColors.acceptance,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: enabled ? onSubmit : null,
                        child: FittedBox(
                          child: Text(tr(context, 'Submit guess')),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFF4B5563),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: enabled ? onSkip : null,
                        child: FittedBox(
                          child: Text(tr(context, 'Skip guess')),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WaitingForPlayersPanel extends StatelessWidget {
  const _WaitingForPlayersPanel({
    required this.playerCount,
    required this.readyPlayersCount,
  });

  final int playerCount;
  final int readyPlayersCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr(context, 'Waiting for players'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              context,
              'Players joined: {count}',
              args: <String, Object?>{'count': playerCount},
            ),
          ),
          Text(
            tr(
              context,
              'Players ready: {count} / 2 needed',
              args: <String, Object?>{'count': readyPlayersCount},
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              context,
              'The table unlocks once at least two players are ready.',
            ),
          ),
        ],
      ),
    );
  }
}

class _MatchActivityFeed extends StatelessWidget {
  const _MatchActivityFeed({required this.entries});

  final List<String> entries;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr(context, 'Match activity'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Text(tr(context, 'No match activity yet.'))
          else
            for (final String entry in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(entry),
              ),
        ],
      ),
    );
  }
}

class _NowPlayingPanel extends StatelessWidget {
  const _NowPlayingPanel({
    required this.status,
    required this.turnPlayerName,
    required this.currentTrack,
    required this.syncInfo,
    required this.roomCode,
    required this.waiting,
    required this.actionInFlight,
  });

  final GameStatus status;
  final String turnPlayerName;
  final TrackCard? currentTrack;
  final String syncInfo;
  final String roomCode;
  final bool waiting;
  final bool actionInFlight;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isYourTurn = !waiting;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: isYourTurn ? SzlagierTheme.glow() : SzlagierTheme.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr(context, waiting ? 'Waiting for turn' : 'Your turn'),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: isYourTurn ? colors.primary : colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            waiting
                ? tr(
                    context,
                    '{name} is playing now',
                    args: <String, Object?>{'name': turnPlayerName},
                  )
                : tr(context, 'You control this round'),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            currentTrack == null
                ? tr(context, 'No hidden track loaded yet.')
                : tr(
                    context,
                    'Hidden track is loaded and ready for this round.',
                  ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Chip(
                label: Text(
                  tr(
                    context,
                    'Turn: {name}',
                    args: <String, Object?>{'name': turnPlayerName},
                  ),
                ),
              ),
              Chip(
                label: Text(
                  tr(
                    context,
                    'Phase: {status}',
                    args: <String, Object?>{'status': tr(context, status.name)},
                  ),
                ),
              ),
              Chip(
                label: Text(
                  tr(
                    context,
                    'Room: {code}',
                    args: <String, Object?>{'code': roomCode},
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(syncInfo, style: TextStyle(color: colors.onSurfaceVariant)),
          if (waiting) ...<Widget>[
            const SizedBox(height: 6),
            Text(tr(context, 'Observer mode: waiting for your turn.')),
          ],
          if (actionInFlight) ...<Widget>[
            const SizedBox(height: 6),
            Text(tr(context, 'Syncing action with server...')),
          ],
        ],
      ),
    );
  }
}

class _PhaseGuidePanel extends StatelessWidget {
  const _PhaseGuidePanel({
    required this.status,
    required this.isMyTurn,
    required this.currentTrackLoaded,
    required this.trackPlayed,
    required this.challengeCount,
    required this.readyPlayersCount,
    required this.trackPlaybackPending,
    this.compact = false,
  });

  final GameStatus status;
  final bool isMyTurn;
  final bool currentTrackLoaded;
  final bool trackPlayed;
  final int challengeCount;
  final int readyPlayersCount;
  final bool trackPlaybackPending;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ({String title, String body}) copy = switch (status) {
      GameStatus.guessing => (
        title: isMyTurn ? 'Name the track' : 'Waiting for a guess',
        body: isMyTurn
            ? 'The card is placed. Enter the title and artist for a bonus token, or skip to move on to challenges.'
            : 'The active player placed the card and can now guess its title and artist.',
      ),
      GameStatus.guessReview => (
        title: isMyTurn ? 'Guess under review' : 'Review the revealed card',
        body: isMyTurn
            ? 'The card has been revealed. Other players must accept your guess before you receive a bonus token.'
            : 'Compare the guess with the revealed card before you vote.',
      ),
      GameStatus.playing when !currentTrackLoaded => (
        title: 'Start the round',
        body: readyPlayersCount >= 2
            ? 'Load the next hidden track or buy a bonus card before the round starts.'
            : 'Wait until at least two players are ready before starting the round.',
      ),
      GameStatus.playing when trackPlaybackPending => (
        title: 'Listen to the track first',
        body:
            'The player has opened for this round. Close it before placing the card on the timeline.',
      ),
      GameStatus.playing when currentTrackLoaded && !trackPlayed => (
        title: 'Listen to the track first',
        body: isMyTurn
            ? 'Open the player and start the track before placing it on your timeline.'
            : 'Wait for the active player to listen to the hidden track.',
      ),
      GameStatus.playing => (
        title: isMyTurn ? 'Place the hidden track' : 'Track is in play',
        body: isMyTurn
            ? 'Choose where the current song belongs on your timeline. Guessing the title and artist comes next.'
            : 'Wait for the active player to place the hidden song on their timeline.',
      ),
      GameStatus.challenging => (
        title: isMyTurn ? 'Hold for challenges' : 'Challenge window open',
        body: isMyTurn
            ? 'Other players can spend tokens to challenge your placement before reveal.'
            : 'Spend a token to mark an alternative slot if you think the placement is wrong.',
      ),
      GameStatus.roundSummary => (
        title: 'Round resolved',
        body: 'Review the result and prepare for the next player turn.',
      ),
      GameStatus.gameOver => (
        title: 'Game over',
        body: 'The winner has been decided. Review the final ranking below.',
      ),
    };

    if (compact) {
      return Text(
        tr(context, copy.title),
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: SzlagierColors.purple),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr(context, copy.title),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(tr(context, copy.body)),
          if (status == GameStatus.challenging) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              tr(
                context,
                'Challenges placed: {count}',
                args: <String, Object?>{'count': challengeCount},
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundOutcome {
  const _RoundOutcome({
    required this.track,
    required this.guessedIndex,
    required this.correctIndex,
    required this.activePlayerName,
    required this.challengerName,
    required this.guessedTitle,
    required this.guessedArtist,
    required this.timeline,
  });

  final TrackCard track;
  final int guessedIndex;
  final int correctIndex;
  final String activePlayerName;
  final String? challengerName;
  final String? guessedTitle;
  final String? guessedArtist;
  final List<TrackCard> timeline;
}

class _RoundOutcomeCard extends StatelessWidget {
  const _RoundOutcomeCard({
    required this.summary,
    required this.outcome,
    this.horizontal = false,
  });

  final String summary;
  final _RoundOutcome? outcome;
  final bool horizontal;

  Widget _vinyl(BuildContext context, _RoundOutcome result, double maxSize) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxSize),
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: SzlagierTheme.glow(color: SzlagierColors.purple),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(14),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[
                        SzlagierColors.purple,
                        Color(0xFF26233A),
                        Color(0xFF080B13),
                      ],
                      stops: <double>[0.1, 0.13, 1],
                    ),
                    border: Border.all(color: SzlagierColors.border, width: 3),
                  ),
                ),
              ),
              Text(
                '${result.track.year}',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  shadows: const <Shadow>[
                    Shadow(color: Colors.black, blurRadius: 10),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _RoundOutcome? result = outcome;
    if (result == null) {
      return Text(summary, textAlign: TextAlign.center);
    }

    final List<TrackCard> displayedTimeline = List<TrackCard>.of(
      result.timeline,
    )..insert(result.correctIndex, result.track);
    final bool placementCorrect = GameRoom.isValidTrackPlacement(
      result.timeline,
      result.guessedIndex,
      result.track.year,
    );
    final Color resultColor = placementCorrect
        ? SzlagierColors.acceptance
        : SzlagierColors.rejection;
    final TextAlign align = horizontal ? TextAlign.start : TextAlign.center;
    final CrossAxisAlignment cross = horizontal
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center;

    final Widget badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: resultColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: resultColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            placementCorrect
                ? Icons.check_circle_rounded
                : Icons.cancel_rounded,
            color: resultColor,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              tr(
                context,
                placementCorrect
                    ? 'Placed correctly'
                    : 'Placement was incorrect',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: resultColor, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    final List<Widget> details = <Widget>[
      Text(
        result.track.title,
        textAlign: align,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 2),
      Text(
        result.track.artist,
        textAlign: align,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (result.guessedTitle != null ||
          result.guessedArtist != null) ...<Widget>[
        const SizedBox(height: 12),
        Text(
          tr(context, 'Player guess'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            context,
            'Title: {value}',
            args: <String, Object?>{'value': result.guessedTitle ?? '-'},
          ),
          textAlign: align,
        ),
        Text(
          tr(
            context,
            'Artist: {value}',
            args: <String, Object?>{'value': result.guessedArtist ?? '-'},
          ),
          textAlign: align,
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            context,
            'Correct title: {value}',
            args: <String, Object?>{'value': result.track.title},
          ),
          textAlign: align,
        ),
        Text(
          tr(
            context,
            'Correct artist: {value}',
            args: <String, Object?>{'value': result.track.artist},
          ),
          textAlign: align,
        ),
      ],
      const SizedBox(height: 10),
      Text(summary, textAlign: align),
      Text(
        tr(
          context,
          'Placed by {name} at slot {slot}.',
          args: <String, Object?>{
            'name': result.activePlayerName,
            'slot': result.guessedIndex,
          },
        ),
        textAlign: align,
      ),
      Text(
        tr(
          context,
          'Correct slot: {slot}.',
          args: <String, Object?>{'slot': result.correctIndex},
        ),
        textAlign: align,
      ),
      if (result.challengerName != null)
        Text(
          tr(
            context,
            'Winning challenge: {name}',
            args: <String, Object?>{'name': result.challengerName},
          ),
          textAlign: align,
        ),
      const SizedBox(height: 10),
      Wrap(
        alignment: horizontal ? WrapAlignment.start : WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: <Widget>[
          for (int index = 0; index < displayedTimeline.length; index++)
            Chip(
              backgroundColor: index == result.correctIndex
                  ? placementCorrect
                        ? Colors.green.shade900
                        : Colors.red.shade900
                  : null,
              label: Text(
                '${displayedTimeline[index].title} '
                '(${displayedTimeline[index].year})\n'
                '${displayedTimeline[index].artist}',
              ),
            ),
        ],
      ),
    ];

    if (horizontal) {
      return SingleChildScrollView(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 190,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[_vinyl(context, result, 190)],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: cross,
                children: <Widget>[
                  Text(
                    tr(context, 'Round result'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  badge,
                  const SizedBox(height: 12),
                  ...details,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: cross,
      children: <Widget>[
        badge,
        const SizedBox(height: 18),
        _vinyl(context, result, 200),
        const SizedBox(height: 18),
        ...details,
      ],
    );
  }
}

class _ChallengeHint extends StatelessWidget {
  const _ChallengeHint({
    required this.tokens,
    required this.hasResponded,
    required this.allowWithoutTokens,
  });

  final int tokens;
  final bool hasResponded;
  final bool allowWithoutTokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        tr(
          context,
          hasResponded
              ? 'You passed on this challenge. Other players may still challenge the placement.'
              : allowWithoutTokens
              ? 'Challenge costs one token if available.'
              : 'The highlighted "Placed here" slot above is their guess. Tap "Challenge here" on any other open slot in the timeline to bet 1 token that the card belongs there instead. Tokens: {count}',
          args: <String, Object?>{'count': tokens},
        ),
      ),
    );
  }
}

class _PlayersPanel extends StatelessWidget {
  const _PlayersPanel({
    required this.players,
    required this.viewerId,
    required this.onToggleReady,
    required this.toggleEnabled,
  });

  final List<PlayerState> players;
  final String viewerId;
  final ValueChanged<bool> onToggleReady;
  final bool toggleEnabled;

  @override
  Widget build(BuildContext context) {
    PlayerState? viewer;
    for (final PlayerState player in players) {
      if (player.id == viewerId) {
        viewer = player;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr(context, 'Players'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final PlayerState player in players)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(player.name),
            subtitle: Text(
              tr(
                context,
                'Tokens: {count}',
                args: <String, Object?>{'count': player.tokensCount},
              ),
            ),
            trailing: Chip(
              label: Text(tr(context, player.isReady ? 'Ready' : 'Not ready')),
            ),
          ),
        if (viewer != null)
          Row(
            children: <Widget>[
              Switch(
                value: viewer.isReady,
                onChanged: toggleEnabled ? onToggleReady : null,
              ),
              Text(
                tr(context, viewer.isReady ? 'You are ready' : 'Mark as ready'),
              ),
            ],
          ),
      ],
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({required this.players, required this.cardsToWin});

  final List<PlayerState> players;
  final int cardsToWin;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr(
            context,
            'Race to {count} cards',
            args: <String, Object?>{'count': cardsToWin},
          ),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final PlayerState player in players) ...<Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: Text(
                  '${player.name} (${player.timeline.length}/$cardsToWin)',
                ),
              ),
              Expanded(
                child: LinearProgressIndicator(
                  value: (player.timeline.length / cardsToWin).clamp(0, 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}

class GameSummaryScreen extends StatelessWidget {
  const GameSummaryScreen({super.key, required this.room});

  final GameRoom room;

  @override
  Widget build(BuildContext context) {
    final List<PlayerState> ranking =
        room.players.values.toList(growable: false)..sort(
          (PlayerState a, PlayerState b) =>
              b.timeline.length.compareTo(a.timeline.length),
        );
    final PlayerState winner = ranking.first;

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Game Summary'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                tr(
                  context,
                  'Winner: {name}',
                  args: <String, Object?>{'name': winner.name},
                ),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  context,
                  'Cards on timeline: {count}',
                  args: <String, Object?>{'count': winner.timeline.length},
                ),
              ),
              const SizedBox(height: 16),
              Text(tr(context, 'All timelines')),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: ranking.length,
                  itemBuilder: (BuildContext context, int index) {
                    final PlayerState player = ranking[index];
                    final String timeline = player.timeline
                        .map((TrackCard card) => '${card.year} ${card.title}')
                        .join('  |  ');

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${player.name} (${player.timeline.length})'),
                            const SizedBox(height: 6),
                            Text(timeline.isEmpty ? '-' : timeline),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr(context, 'Back to board')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
