import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/presentation/game_board_screen.dart';
import 'package:schlagier/src/features/game/presentation/match_settings_dialog.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class RoomLobbyScreen extends StatefulWidget {
  const RoomLobbyScreen({
    super.key,
    required this.firebaseReady,
    required this.roomCode,
    required this.playerName,
  });

  final bool firebaseReady;
  final String roomCode;
  final String playerName;

  @override
  State<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends State<RoomLobbyScreen> {
  FirestoreRoomService? _service;
  StreamSubscription<GameRoom>? _subscription;
  GameRoom? _room;
  String? _viewerId;
  String _syncInfo = 'Preparing room...';
  bool _connecting = false;
  bool _actionInFlight = false;
  bool _openedBoard = false;
  String? _lastPresenceNotice;
  final List<String> _activityFeed = <String>[];

  final List<TrackCard> _drawPile = <TrackCard>[];
  final Random _random = Random.secure();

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

  @override
  void initState() {
    super.initState();
    if (widget.firebaseReady) {
      unawaited(_connectRealtime());
    } else {
      _initLocalRoom();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  TrackCard _drawNextCard() {
    return _drawPile[_random.nextInt(_drawPile.length)];
  }

  void _initLocalRoom() {
    final PlayerState viewer = PlayerState(
      id: 'local-viewer',
      name: widget.playerName,
      timeline: <TrackCard>[
        const TrackCard(
          id: 'local-seed-1',
          year: 1998,
          title: 'Believe',
          artist: 'Cher',
        ),
      ],
      tokensCount: 2,
      isReady: false,
    );
    final PlayerState guest = PlayerState(
      id: 'local-guest',
      name: 'Local Guest',
      timeline: <TrackCard>[
        const TrackCard(
          id: 'local-seed-2',
          year: 1983,
          title: 'Billie Jean',
          artist: 'Michael Jackson',
        ),
      ],
      tokensCount: 2,
      isReady: true,
    );

    _viewerId = viewer.id;
    _room = GameRoom(
      roomCode: widget.roomCode,
      players: <String, PlayerState>{viewer.id: viewer, guest.id: guest},
      hostPlayerId: viewer.id,
      turnPlayerId: viewer.id,
      challengeResponses: <String, bool>{guest.id: false},
    );
    _drawPile.addAll(<TrackCard>[...viewer.timeline, ...guest.timeline]);
    _syncInfo = 'Local mode';
    _seedActivity('Room created in local mode. Waiting for players.');
  }

  Future<void> _connectRealtime() async {
    setState(() {
      _connecting = true;
      _syncInfo = 'Connecting to room...';
    });

    try {
      final FirestoreRoomService service = AppServices.of(
        context,
      ).roomServiceFactory();
      final String uid = await service.ensureSignedIn();
      await service.ensureRoomForPlayer(
        roomCode: widget.roomCode,
        playerId: uid,
        playerName: widget.playerName,
      );

      final StreamSubscription<GameRoom> sub = service
          .watchRoom(widget.roomCode)
          .listen(
            (GameRoom room) {
              if (!mounted) {
                return;
              }
              final GameRoom? previousRoom = _room;
              setState(() {
                _room = room;
              });
              _showPresenceNoticeIfNeeded(previousRoom, room);
              _maybeOpenBoard(room);
            },
            onError: (_) {
              if (!mounted) {
                return;
              }
              _subscription = null;
              _service = null;
              setState(() {
                _syncInfo = 'Connection lost. Reconnect to the room.';
              });
            },
          );

      if (!mounted) {
        await sub.cancel();
        return;
      }

      setState(() {
        _service = service;
        _viewerId = uid;
        _subscription = sub;
        _syncInfo = 'Realtime room: ${widget.roomCode}';
      });
      _recordActivity('Connected to room ${widget.roomCode}.');
    } catch (_) {
      if (!mounted) {
        return;
      }
      _initLocalRoom();
      setState(() {
        _syncInfo = 'Firebase unavailable. Local mode.';
      });
      _recordActivity('Realtime unavailable. Running in local mode.');
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  Future<void> _reconnectRealtime() async {
    await _subscription?.cancel();
    _subscription = null;
    if (!mounted) {
      return;
    }
    setState(() {
      _connecting = false;
      _syncInfo = 'Reconnecting to room...';
    });
    await _connectRealtime();
  }

  void _maybeOpenBoard(GameRoom room) {
    if (_openedBoard) {
      return;
    }
    // A status change can represent an old summary/game-over state. Only a
    // newly loaded track means that this lobby should open the table.
    if (room.currentTrack == null) {
      return;
    }

    _openedBoard = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => GameBoardScreen(
          firebaseReady: widget.firebaseReady,
          roomCode: widget.roomCode,
          playerName: widget.playerName,
          initialRoom: room,
        ),
      ),
    );
  }

  Future<void> _toggleReady(bool value) async {
    final GameRoom? room = _room;
    final String? viewerId = _viewerId;
    if (room == null || viewerId == null || _actionInFlight) {
      return;
    }

    if (_service == null) {
      setState(() {
        room.players[viewerId]?.isReady = value;
      });
      _recordActivity(value ? 'You are ready.' : 'You are not ready yet.');
      return;
    }

    setState(() {
      _actionInFlight = true;
    });

    try {
      await _service!.toggleReady(
        roomCode: widget.roomCode,
        actorId: viewerId,
        isReady: value,
      );
      _recordActivity(value ? 'You are ready.' : 'You are not ready yet.');
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      if (!mounted) return;
      _showInfo(tr(context, 'Could not update ready status.'));
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }
  }

  Future<void> _showMatchSettings(GameRoom room, bool isHost) async {
    final String? viewerId = _viewerId;
    if (viewerId == null) return;
    final FirestoreRoomService? service = _service;
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => MatchSettingsDialog(
        initialRules: room.rules,
        canEdit: isHost && !room.matchStarted,
        roomStream: service?.watchRoom(widget.roomCode),
        onSave: (GameRulesConfig rules) async {
          final GameRulesConfig buildRules = BetaFeatureFlags.applyToRules(
            rules,
          );
          if (service != null) {
            await service.updateRules(
              roomCode: widget.roomCode,
              actorId: viewerId,
              rules: buildRules,
            );
          } else {
            room.updateRules(buildRules);
            if (mounted) setState(() {});
          }
        },
      ),
    );
  }

  Future<void> _startGame() async {
    final GameRoom? room = _room;
    final String? viewerId = _viewerId;
    if (room == null || viewerId == null || _actionInFlight) {
      return;
    }

    if (_service == null) {
      final TrackCard nextTrack = _drawNextCard();
      try {
        if (!BetaFeatureFlags.enablePowerUps && room.rules.enablePowerUps) {
          room.rules = BetaFeatureFlags.applyToRules(room.rules);
        }
        room.startRound(nextTrack);
      } catch (error) {
        _showInfo(error.toString());
        return;
      }

      _recordActivity('Game started by host.');
      if (!mounted) {
        return;
      }

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => GameBoardScreen(
            firebaseReady: false,
            roomCode: widget.roomCode,
            playerName: widget.playerName,
            initialRoom: room,
          ),
        ),
      );
      return;
    }

    final String? packId = room.selectedPackId;
    if (packId == null) {
      _showInfo(tr(context, 'Choose track pack'));
      return;
    }

    setState(() {
      _actionInFlight = true;
    });

    try {
      final List<TrackCard> tracks = await AppServices.of(
        context,
      ).catalogServiceFactory().loadTracks(packId);
      final List<TrackCard> availableTracks = tracks
          .where((TrackCard track) => !room.usedTrackIds.contains(track.id))
          .toList(growable: false);
      if (availableTracks.isEmpty) {
        throw RoomActionException(
          message: 'No unused tracks remain in this pack.',
        );
      }
      final TrackCard nextTrack =
          availableTracks[_random.nextInt(availableTracks.length)];
      await _service!.startRound(
        roomCode: widget.roomCode,
        actorId: viewerId,
        track: nextTrack,
      );
      _recordActivity('Game started by host.');
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      if (!mounted) return;
      _showInfo(tr(context, 'Could not start game.'));
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }
  }

  Future<void> _selectTrackPack() async {
    final String? viewerId = _viewerId;
    if (viewerId == null || _actionInFlight) return;
    if (_service == null) {
      _showInfo(tr(context, 'Connect to Firebase to choose a track pack.'));
      return;
    }
    try {
      final CatalogServiceFactory catalog = AppServices.of(
        context,
      ).catalogServiceFactory;
      final List<TrackPack> packs = await catalog().loadPacks();
      if (!mounted || packs.isEmpty) return;
      final TrackPack? selected = await showDialog<TrackPack>(
        context: context,
        builder: (BuildContext context) => SimpleDialog(
          title: Text(tr(context, 'Choose track pack')),
          children: packs
              .map(
                (TrackPack pack) => SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(pack),
                  child: ListTile(
                    title: Text(pack.name),
                    subtitle: Text(pack.description),
                  ),
                ),
              )
              .toList(growable: false),
        ),
      );
      if (selected == null || !mounted) return;
      final List<TrackCard> tracks = await catalog().loadTracks(selected.id);
      await _service!.selectTrackPack(
        roomCode: widget.roomCode,
        actorId: viewerId,
        pack: selected,
        tracks: tracks,
      );
      _recordActivity('Selected ${selected.name}.');
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    }
  }

  Future<void> _leaveRoom() async {
    final String? viewerId = _viewerId;
    if (viewerId == null || _actionInFlight) {
      return;
    }

    final bool confirmed = await _confirmLeaveRoom();
    if (!confirmed) {
      return;
    }

    if (_service == null) {
      _goBackToMultiplayerMenu();
      return;
    }

    setState(() {
      _actionInFlight = true;
    });

    try {
      await _service!.leaveRoom(roomCode: widget.roomCode, actorId: viewerId);
      if (!mounted) {
        return;
      }
      _goBackToMultiplayerMenu();
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      if (!mounted) return;
      _showInfo(tr(context, 'Could not leave room.'));
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }
  }

  Future<bool> _confirmLeaveRoom() async {
    final bool? shouldLeave = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(tr(context, 'Leave room?')),
          content: Text(
            tr(
              context,
              'You will return to the multiplayer menu. The room stays active for the remaining players.',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr(context, 'Stay')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr(context, 'Leave room')),
            ),
          ],
        );
      },
    );

    return shouldLeave ?? false;
  }

  void _showPresenceNoticeIfNeeded(GameRoom? previousRoom, GameRoom nextRoom) {
    if (previousRoom == null || previousRoom.roomCode != nextRoom.roomCode) {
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
    _showInfo(notice);
  }

  Future<void> _copyRoomCode() async {
    await Clipboard.setData(ClipboardData(text: widget.roomCode));
    _recordActivity('Room code copied.');
    if (mounted) {
      _showInfo(tr(context, 'Room code copied.'));
    }
  }

  void _goBackToMultiplayerMenu() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            MultiplayerModeScreen(firebaseReady: widget.firebaseReady),
      ),
    );
  }

  void _showInfo(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(context, message))));
  }

  void _seedActivity(String message) {
    _activityFeed
      ..clear()
      ..add(message);
  }

  void _recordActivity(String message) {
    if (!mounted) {
      _seedActivity(message);
      return;
    }
    setState(() {
      _activityFeed.insert(0, message);
      if (_activityFeed.length > 6) {
        _activityFeed.removeLast();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final GameRoom? room = _room;
    if (room == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            '${tr(context, 'Schlagier')} - ${tr(context, 'Room lobby')}',
          ),
        ),
        body: SafeArea(child: Center(child: Text(_localizedSyncInfo()))),
      );
    }

    final String hostId = room.hostPlayerId;
    final bool isHost = _viewerId == hostId;
    final PlayerState? viewer = _viewerId == null
        ? null
        : room.players[_viewerId!];
    final bool canToggle = !_actionInFlight && !_connecting;
    final bool canSelectPack =
        isHost &&
        room.readyPlayersCount >= 2 &&
        room.currentTrack == null &&
        !_actionInFlight &&
        !_connecting;
    final bool canStart =
        isHost && room.canStartRound && !_actionInFlight && !_connecting;

    final bool wide =
        MediaQuery.sizeOf(context).width >= 600 &&
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final Widget? readyButton = viewer == null
        ? null
        : FilledButton.tonalIcon(
            onPressed: canToggle ? () => _toggleReady(!viewer.isReady) : null,
            icon: Icon(
              viewer.isReady
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
            ),
            label: Text(
              tr(context, viewer.isReady ? 'Not ready' : 'Mark as ready'),
            ),
            style: FilledButton.styleFrom(
              minimumSize: Size.fromHeight(wide ? 46 : 52),
            ),
          );
    final Widget? startButton = !isHost
        ? null
        : FilledButton.icon(
            onPressed: canStart ? _startGame : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(tr(context, 'Start game')),
            style: FilledButton.styleFrom(
              backgroundColor: SzlagierColors.acceptance,
              foregroundColor: Colors.white,
              minimumSize: Size.fromHeight(wide ? 46 : 52),
            ),
          );

    final Widget codeCard = Container(
      padding: const EdgeInsets.all(16),
      decoration: SzlagierTheme.glow(color: SzlagierColors.purple),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.confirmation_number_outlined,
            color: SzlagierColors.pink,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(tr(context, 'Room code')),
                Text(
                  widget.roomCode,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: _copyRoomCode,
            icon: const Icon(Icons.copy_rounded),
            label: Text(tr(context, 'Copy')),
          ),
        ],
      ),
    );
    final Widget reconnect =
        widget.firebaseReady && _service == null && !_connecting
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 8),
              Text(_localizedSyncInfo()),
              OutlinedButton.icon(
                onPressed: _reconnectRealtime,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr(context, 'Reconnect to room')),
              ),
            ],
          )
        : const SizedBox.shrink();
    final Widget packSection = Column(
      children: <Widget>[
        Text(
          tr(context, 'Track pack'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Container(
          width: 200,
          height: 150,
          padding: const EdgeInsets.all(16),
          decoration: SzlagierTheme.glow(),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(
                Icons.album_rounded,
                size: 48,
                color: SzlagierColors.purple,
              ),
              const SizedBox(height: 8),
              Flexible(
                child: Text(
                  room.selectedPackName ??
                      tr(context, 'No track pack selected'),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (isHost) ...<Widget>[
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: canSelectPack ? _selectTrackPack : null,
            child: Text(
              room.selectedPackId == null
                  ? tr(context, 'Choose track pack')
                  : tr(context, 'Change track pack'),
            ),
          ),
        ],
      ],
    );
    final Widget playersSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr(context, 'Players'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        for (final PlayerState player in room.players.values)
          _PlayerLobbyTile(player: player, isHost: player.id == hostId),
        Text(
          tr(
            context,
            'Ready players: {count}/2 required',
            args: <String, Object?>{'count': room.readyPlayersCount},
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${tr(context, 'Schlagier')} - ${tr(context, 'Room lobby')}',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _actionInFlight ? null : _leaveRoom,
            child: Text(tr(context, 'Leave room')),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, wide ? 8 : 16),
          child: wide
              ? Row(
                  children: <Widget>[
                    if (readyButton != null) Expanded(child: readyButton),
                    if (readyButton != null && startButton != null)
                      const SizedBox(width: 12),
                    if (startButton != null) Expanded(child: startButton),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    ?readyButton,
                    if (startButton != null) ...<Widget>[
                      const SizedBox(height: 8),
                      startButton,
                    ],
                  ],
                ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          codeCard,
                          reconnect,
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: canToggle
                                ? () => _showMatchSettings(room, isHost)
                                : null,
                            icon: const Icon(Icons.tune),
                            label: Text(tr(context, 'Match settings')),
                          ),
                          const SizedBox(height: 16),
                          Center(child: packSection),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(child: playersSection),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    codeCard,
                    reconnect,
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: canToggle
                          ? () => _showMatchSettings(room, isHost)
                          : null,
                      icon: const Icon(Icons.tune),
                      label: Text(tr(context, 'Match settings')),
                    ),
                    const SizedBox(height: 24),
                    Center(child: packSection),
                    const SizedBox(height: 24),
                    playersSection,
                  ],
                ),
        ),
      ),
    );
  }
}

class _PlayerLobbyTile extends StatelessWidget {
  const _PlayerLobbyTile({required this.player, required this.isHost});

  final PlayerState player;
  final bool isHost;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: CircleAvatar(
          child: Text(
            player.name.isEmpty
                ? '?'
                : player.name.substring(0, 1).toUpperCase(),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(player.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (isHost) ...<Widget>[
              Text(
                tr(context, 'Host'),
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: SzlagierColors.purple),
              ),
            ],
          ],
        ),
        subtitle: Text(
          tr(
            context,
            '{cards} cards • {tokens} tokens',
            args: <String, Object?>{
              'cards': player.timeline.length,
              'tokens': player.tokensCount,
            },
          ),
        ),
        trailing: Chip(
          label: Text(tr(context, player.isReady ? 'Ready' : 'Not ready')),
        ),
      ),
    );
  }
}
