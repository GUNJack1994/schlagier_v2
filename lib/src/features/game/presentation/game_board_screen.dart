import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';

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
          return AlertDialog(
            title: Row(
              children: <Widget>[
                Icon(
                  outcome != null &&
                          GameRoom.isValidTrackPlacement(
                            outcome!.timeline,
                            outcome!.guessedIndex,
                            outcome!.track.year,
                          )
                      ? Icons.check_circle_rounded
                      : Icons.info_rounded,
                  color:
                      outcome != null &&
                          GameRoom.isValidTrackPlacement(
                            outcome!.timeline,
                            outcome!.guessedIndex,
                            outcome!.track.year,
                          )
                      ? Colors.greenAccent
                      : Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('Round result')),
              ],
            ),
            content: _RoundOutcomeCard(summary: summary, outcome: outcome),
            actions: <Widget>[
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Continue'),
              ),
            ],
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
      ..showSnackBar(SnackBar(content: Text(message)));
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
      _goBackToJoin();
      return;
    }

    final FirestoreRoomService? service = _roomService;
    final String? uid = _myPlayerId;
    if (service == null || uid == null) {
      _goBackToJoin();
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
      _goBackToJoin();
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      _showInfo('Could not leave table.');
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
          title: const Text('Leave table?'),
          content: const Text(
            'You will leave the current match and return to the join screen.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Leave table'),
            ),
          ],
        );
      },
    );

    return shouldLeave ?? false;
  }

  void _goBackToJoin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => LobbyScreen(firebaseReady: widget.firebaseReady),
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
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => playerBuilder(card)));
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
        viewer.tokensCount >= 3 &&
        !controlsLocked;
    final bool canReveal =
        room.canReveal && _isMyTurn && !trackLocked && !controlsLocked;
    final bool canGuess =
        room.status == GameStatus.guessing && _isMyTurn && !controlsLocked;
    final bool waitingForPlayers =
        room.currentTrack == null &&
        (room.players.length < 2 || room.readyPlayersCount < 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schlagier - Virtual Table'),
        actions: <Widget>[
          TextButton(
            onPressed: _actionInFlight ? null : _leaveTable,
            child: const Text('Leave table'),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Column(
                key: ValueKey<String>(
                  '${room.status.name}-${room.currentTrack?.id ?? 'idle'}-${room.readyPlayersCount}',
                ),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _NowPlayingPanel(
                    status: room.status,
                    turnPlayerName: active.name,
                    currentTrack: room.currentTrack,
                    syncInfo: _syncInfo,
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
                        child: const Text('Reconnect realtime'),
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
                  const SizedBox(height: 12),
                  _buildTimelineArea(active),
                  const SizedBox(height: 16),
                  Text(
                    'Round actions',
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
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton(
                          onPressed: canStartRound
                              ? _startRound
                              : canOpenCurrentTrack
                              ? () => _openTrackPlayer(room.currentTrack!)
                              : null,
                          child: Text(
                            canOpenCurrentTrack && !canStartRound
                                ? 'Play track'
                                : 'Play track',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: canSkip ? _skipTrack : null,
                          child: const Text('Skip (-1 token)'),
                        ),
                        OutlinedButton(
                          onPressed: canBuy ? _buyCard : null,
                          child: const Text('Buy card (-3 tokens)'),
                        ),
                        FilledButton.tonal(
                          onPressed: canReveal ? _revealRound : null,
                          child: const Text('Reveal card'),
                        ),
                        if (canGuess) ...<Widget>[
                          FilledButton.tonal(
                            onPressed: _submitGuess,
                            child: const Text('Submit guess'),
                          ),
                          OutlinedButton(
                            onPressed: _skipGuess,
                            child: const Text('Skip guess'),
                          ),
                        ],
                        if (room.status == GameStatus.guessReview &&
                            !_isMyTurn &&
                            !room.guessApprovals.containsKey(
                              _viewerPlayerId,
                            )) ...<Widget>[
                          FilledButton.tonal(
                            onPressed: () => _reviewGuess(true),
                            child: const Text('Accept guess'),
                          ),
                          OutlinedButton(
                            onPressed: () => _reviewGuess(false),
                            child: const Text('Reject guess'),
                          ),
                        ],
                        if (room.status == GameStatus.challenging &&
                            !_isMyTurn &&
                            !room.hasRespondedToChallenge(_viewerPlayerId))
                          OutlinedButton(
                            onPressed: _challengeActionsBlocked
                                ? null
                                : _passChallenge,
                            child: const Text('Pass'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _ProgressPanel(players: players),
                  const SizedBox(height: 16),
                  _PlayersPanel(
                    players: players,
                    viewerId: _viewerPlayerId,
                    onToggleReady: _toggleReady,
                    toggleEnabled: !controlsLocked,
                  ),
                  const SizedBox(height: 16),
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
                        Text('Your tokens: ${viewer.tokensCount}'),
                        Text('Ready players: ${room.readyPlayersCount}/2'),
                        Text('Status: ${room.status.name}'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!_isMyTurn)
                    Text(
                      'Waiting for ${room.activePlayer.name} to finish turn...',
                    ),
                  if (!_isMyTurn && room.status == GameStatus.challenging)
                    _ChallengeHint(
                      tokens: viewer.tokensCount,
                      hasResponded: room.hasRespondedToChallenge(
                        _viewerPlayerId,
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (canGuess) ...<Widget>[
                    const Text(
                      'Guess the artist and title for +1 token, or skip to move to challenges.',
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _artistGuessController,
                      decoration: const InputDecoration(
                        labelText: 'Artist',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _titleGuessController,
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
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
                            '${active.name} submitted this guess:',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text('Title: ${room.guessedTitle ?? '-'}'),
                          Text('Artist: ${room.guessedArtist ?? '-'}'),
                          const SizedBox(height: 8),
                          const Text(
                            'Vote whether the guess matches the revealed card.',
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Correct title: ${room.currentTrack?.title ?? '-'}',
                          ),
                          Text(
                            'Correct artist: ${room.currentTrack?.artist ?? '-'}',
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
                  const SizedBox(height: 12),
                  _MatchActivityFeed(entries: _activityFeed),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineArea(PlayerState active) {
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
          !room.hasRespondedToChallenge(_viewerPlayerId) &&
          !_challengeActionsBlocked &&
          _viewer.tokensCount >= 1 &&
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
          child: const Text('Placed here'),
        );
      } else if (canChallengeHere) {
        slotButton = FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
            foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          onPressed: () => _placeChallengeToken(i),
          child: const Text('Challenge here'),
        );
      } else {
        slotButton = FilledButton.tonal(
          onPressed: canPlace ? () => _placeActiveCard(i) : null,
          child: const Text('+'),
        );
      }

      tape.add(
        Padding(
          key: ValueKey<String>('slot-$i'),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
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
          ),
        ),
      );

      if (i < active.timeline.length) {
        final TrackCard card = active.timeline[i];
        tape.add(
          Container(
            width: 170,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${card.year}',
                  style: Theme.of(context).textTheme.titleMedium,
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
          'Active timeline: ${active.name}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 160,
          child: ListView(scrollDirection: Axis.horizontal, children: tape),
        ),
      ],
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
            'Waiting for players',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text('Players joined: $playerCount'),
          Text('Players ready: $readyPlayersCount / 2 needed'),
          const SizedBox(height: 6),
          const Text('The table unlocks once at least two players are ready.'),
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
            'Match activity',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const Text('No match activity yet.')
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
      decoration: BoxDecoration(
        color: isYourTurn
            ? const Color(0xFF3A1D16)
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isYourTurn ? colors.primary : colors.outlineVariant,
          width: isYourTurn ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            waiting ? 'Waiting for turn' : 'Your turn',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: isYourTurn ? colors.primary : colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            waiting
                ? '$turnPlayerName is playing now'
                : 'You control this round',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            currentTrack == null
                ? 'No hidden track loaded yet.'
                : 'Hidden track is loaded and ready for this round.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Chip(label: Text('Turn: $turnPlayerName')),
              Chip(label: Text('Phase: ${status.name}')),
              Chip(label: Text('Room: $roomCode')),
            ],
          ),
          const SizedBox(height: 8),
          Text(syncInfo, style: TextStyle(color: colors.onSurfaceVariant)),
          if (waiting) ...<Widget>[
            const SizedBox(height: 6),
            const Text('Observer mode: waiting for your turn.'),
          ],
          if (actionInFlight) ...<Widget>[
            const SizedBox(height: 6),
            const Text('Syncing action with server...'),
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
  });

  final GameStatus status;
  final bool isMyTurn;
  final bool currentTrackLoaded;
  final bool trackPlayed;
  final int challengeCount;
  final int readyPlayersCount;
  final bool trackPlaybackPending;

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
          Text(copy.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(copy.body),
          if (status == GameStatus.challenging) ...<Widget>[
            const SizedBox(height: 8),
            Text('Challenges placed: $challengeCount'),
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
  const _RoundOutcomeCard({required this.summary, required this.outcome});

  final String summary;
  final _RoundOutcome? outcome;

  @override
  Widget build(BuildContext context) {
    if (outcome == null) {
      return Text(summary);
    }

    final List<TrackCard> displayedTimeline = List<TrackCard>.of(
      outcome!.timeline,
    )..insert(outcome!.correctIndex, outcome!.track);
    final bool placementCorrect = GameRoom.isValidTrackPlacement(
      outcome!.timeline,
      outcome!.guessedIndex,
      outcome!.track.year,
    );
    final Color resultColor = placementCorrect
        ? Colors.greenAccent
        : Colors.redAccent;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(summary),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: resultColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: resultColor.withValues(alpha: 0.65)),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                placementCorrect
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                color: resultColor,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  placementCorrect
                      ? 'Placed correctly'
                      : 'Placement was incorrect',
                  style: TextStyle(
                    color: resultColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          outcome!.track.title,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          outcome!.track.artist,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text('Year: ${outcome!.track.year}'),
        if (outcome!.guessedTitle != null ||
            outcome!.guessedArtist != null) ...<Widget>[
          const SizedBox(height: 12),
          Text('Player guess', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Title: ${outcome!.guessedTitle ?? '-'}'),
          Text('Artist: ${outcome!.guessedArtist ?? '-'}'),
        ],
        const SizedBox(height: 10),
        Text(
          'Placed by ${outcome!.activePlayerName} at slot ${outcome!.guessedIndex}.',
        ),
        Text('Correct slot: ${outcome!.correctIndex}.'),
        if (outcome!.challengerName != null)
          Text('Winning challenge: ${outcome!.challengerName}'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (int index = 0; index < displayedTimeline.length; index++)
              Chip(
                backgroundColor: index == outcome!.correctIndex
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
      ],
    );
  }
}

class _ChallengeHint extends StatelessWidget {
  const _ChallengeHint({required this.tokens, required this.hasResponded});

  final int tokens;
  final bool hasResponded;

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
        hasResponded
            ? 'You passed on this challenge. Other players may still challenge '
                  'the placement.'
            : 'The highlighted "Placed here" slot above is their guess. '
                  'Tap "Challenge here" on any other open slot in the timeline '
                  'to bet 1 token that the card belongs there instead. Tokens: $tokens',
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
        Text('Players', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final PlayerState player in players)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(player.name),
            subtitle: Text('Tokens: ${player.tokensCount}'),
            trailing: Chip(label: Text(player.isReady ? 'Ready' : 'Not ready')),
          ),
        if (viewer != null)
          Row(
            children: <Widget>[
              Switch(
                value: viewer.isReady,
                onChanged: toggleEnabled ? onToggleReady : null,
              ),
              Text(viewer.isReady ? 'You are ready' : 'Mark as ready'),
            ],
          ),
      ],
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({required this.players});

  final List<PlayerState> players;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Race to 10 cards',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final PlayerState player in players) ...<Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: Text('${player.name} (${player.timeline.length}/10)'),
              ),
              Expanded(
                child: LinearProgressIndicator(
                  value: (player.timeline.length / 10).clamp(0, 1),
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
      appBar: AppBar(title: const Text('Game Summary')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Winner: ${winner.name}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text('Cards on timeline: ${winner.timeline.length}'),
            const SizedBox(height: 16),
            const Text('All timelines'),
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
              child: const Text('Back to board'),
            ),
          ],
        ),
      ),
    );
  }
}
