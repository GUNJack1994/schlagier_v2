import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/presentation/game_board_screen.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';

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
      _showInfo('Could not update ready status.');
    } finally {
      if (mounted) {
        setState(() {
          _actionInFlight = false;
        });
      }
    }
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
      _showInfo('Choose a track pack before starting.');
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
      _showInfo('Could not start game.');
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
    try {
      final CatalogServiceFactory catalog = AppServices.of(
        context,
      ).catalogServiceFactory;
      final List<TrackPack> packs = await catalog().loadPacks();
      if (!mounted || packs.isEmpty) return;
      final TrackPack? selected = await showDialog<TrackPack>(
        context: context,
        builder: (BuildContext context) => SimpleDialog(
          title: const Text('Choose track pack'),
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
      _goBackToJoin();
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
      _goBackToJoin();
    } on RoomActionException catch (error) {
      _showInfo(error.message);
    } catch (_) {
      _showInfo('Could not leave room.');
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
          title: const Text('Leave room?'),
          content: const Text(
            'You will return to the join screen. The room stays active for the remaining players.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Leave room'),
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
  }

  Future<void> _copyRoomCode() async {
    await Clipboard.setData(ClipboardData(text: widget.roomCode));
    _recordActivity('Room code copied.');
  }

  void _goBackToJoin() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LobbyScreen(firebaseReady: widget.firebaseReady),
      ),
    );
  }

  void _showInfo(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
        appBar: AppBar(title: const Text('Schlagier - Room Lobby')),
        body: Center(child: Text(_syncInfo)),
      );
    }

    final String hostId = room.hostPlayerId;
    final bool isHost = _viewerId == hostId;
    final PlayerState? viewer = _viewerId == null
        ? null
        : room.players[_viewerId!];
    final String hostName = room.players[hostId]?.name ?? hostId;
    final int waitingPlayers = room.players.length - room.readyPlayersCount;
    final bool canToggle = !_actionInFlight && !_connecting;
    final bool canSelectPack =
        isHost &&
        room.readyPlayersCount >= 2 &&
      room.currentTrack == null &&
        !_actionInFlight &&
        !_connecting;
    final bool canStart =
        isHost && room.canStartRound && !_actionInFlight && !_connecting;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schlagier - Room Lobby'),
        actions: <Widget>[
          IconButton(
            onPressed: _copyRoomCode,
            tooltip: 'Copy room code',
            icon: const Icon(Icons.copy_rounded),
          ),
          TextButton(
            onPressed: _actionInFlight ? null : _leaveRoom,
            child: const Text('Leave room'),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Room: ${widget.roomCode}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _copyRoomCode,
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(_syncInfo),
              if (widget.firebaseReady && _service == null && !_connecting) ...<Widget>[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _reconnectRealtime,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reconnect to room'),
                ),
              ],
              const SizedBox(height: 12),
              _RoomStatusPanel(
                hostName: hostName,
                waitingPlayers: waitingPlayers,
                readyPlayersCount: room.readyPlayersCount,
                isHost: isHost,
                latestEvent: _activityFeed.isEmpty ? null : _activityFeed.first,
              ),
              const SizedBox(height: 12),
              for (final PlayerState player in room.players.values)
                _PlayerLobbyTile(player: player, isHost: player.id == hostId),
              if (viewer != null)
                Row(
                  children: <Widget>[
                    Switch(
                      value: viewer.isReady,
                      onChanged: canToggle ? _toggleReady : null,
                    ),
                    Text(viewer.isReady ? 'You are ready' : 'Mark as ready'),
                  ],
                ),
              const SizedBox(height: 8),
              Text('Ready players: ${room.readyPlayersCount}/2 required'),
              const SizedBox(height: 10),
              if (room.selectedPackName != null)
                Text('Track pack: ${room.selectedPackName}'),
              if (canSelectPack)
                FilledButton.tonal(
                  onPressed: _selectTrackPack,
                  child: Text(
                    room.selectedPackId == null
                        ? 'Choose track pack'
                        : 'Change track pack',
                  ),
                ),
              FilledButton(
                onPressed: canStart ? _startGame : null,
                child: Text(isHost ? 'Start game' : 'Only host can start'),
              ),
              const SizedBox(height: 12),
              _ActivityFeed(entries: _activityFeed),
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
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        child: Text(
          player.name.isEmpty ? '?' : player.name.substring(0, 1).toUpperCase(),
        ),
      ),
      title: Row(
        children: <Widget>[
          Flexible(child: Text(player.name)),
          if (isHost) ...<Widget>[
            const SizedBox(width: 8),
            Chip(
              label: const Text('Host'),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
      subtitle: Text(
        '${player.timeline.length} cards • ${player.tokensCount} tokens',
      ),
      trailing: Chip(label: Text(player.isReady ? 'Ready' : 'Not ready')),
    );
  }
}

class _RoomStatusPanel extends StatelessWidget {
  const _RoomStatusPanel({
    required this.hostName,
    required this.waitingPlayers,
    required this.readyPlayersCount,
    required this.isHost,
    required this.latestEvent,
  });

  final String hostName;
  final int waitingPlayers;
  final int readyPlayersCount;
  final bool isHost;
  final String? latestEvent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Host: $hostName'),
          const SizedBox(height: 4),
          Text('Ready players: $readyPlayersCount'),
          const SizedBox(height: 4),
          Text('Waiting players: $waitingPlayers'),
          const SizedBox(height: 4),
          Text(
            isHost ? 'You can start the game.' : 'Waiting for host to start.',
          ),
          if (latestEvent != null) ...<Widget>[
            const SizedBox(height: 8),
            Text('Latest room event: $latestEvent'),
          ],
        ],
      ),
    );
  }
}

class _ActivityFeed extends StatelessWidget {
  const _ActivityFeed({required this.entries});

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
          Text('Room activity', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const Text('No activity yet.')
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
