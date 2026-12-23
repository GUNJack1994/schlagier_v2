import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';

class RoomActionException implements Exception {
  RoomActionException({required this.message, this.retryable = false});

  final String message;
  final bool retryable;
}

class MusicCatalogService {
  MusicCatalogService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<List<TrackCard>> loadTracks(String packId) async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _firestore
        .collection('trackPacks')
        .doc(packId)
        .collection('tracks')
        .orderBy('id')
        .get();
    final List<TrackCard> tracks = snapshot.docs
        .map((QueryDocumentSnapshot<Map<String, dynamic>> document) {
          return TrackCard.fromMap(document.data());
        })
        .toList(growable: false);
    if (tracks.isEmpty) {
      throw RoomActionException(message: 'Music catalog is empty.');
    }
    return tracks;
  }

  Future<List<TrackPack>> loadPacks() async {
    final QuerySnapshot<Map<String, dynamic>> snapshot = await _firestore
        .collection('trackPacks')
        .orderBy('name')
        .get();
    return snapshot.docs
        .map(
          (QueryDocumentSnapshot<Map<String, dynamic>> document) =>
              TrackPack.fromMap(document.id, document.data()),
        )
        .toList(growable: false);
  }
}

class TrackPack {
  const TrackPack({
    required this.id,
    required this.name,
    required this.description,
  });

  final String id;
  final String name;
  final String description;

  factory TrackPack.fromMap(String id, Map<String, dynamic> map) => TrackPack(
    id: id,
    name: map['name'] as String,
    description: map['description'] as String? ?? '',
  );
}

class FirestoreRoomService {
  FirestoreRoomService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  static const String _collection = 'rooms';
  final Random _random = Random.secure();

  Future<String> ensureSignedIn() async {
    final User? current = _auth.currentUser;
    if (current != null) {
      return current.uid;
    }

    try {
      final UserCredential credential = await _auth.signInAnonymously();
      final User? user = credential.user;
      if (user == null) {
        throw RoomActionException(message: 'Anonymous sign-in failed.');
      }
      return user.uid;
    } on FirebaseAuthException catch (error) {
      throw RoomActionException(
        message: 'Could not sign in anonymously.',
        retryable: _isRetryable(error),
      );
    }
  }

  Stream<GameRoom> watchRoom(String roomCode) {
    return _firestore
        .collection(_collection)
        .doc(roomCode)
        .snapshots()
        .where(
          (DocumentSnapshot<Map<String, dynamic>> snapshot) => snapshot.exists,
        )
        .map((DocumentSnapshot<Map<String, dynamic>> snapshot) {
          final Map<String, dynamic>? data = snapshot.data();
          if (data == null) {
            throw RoomActionException(message: 'Room payload is empty.');
          }
          return GameRoom.fromMap(roomCode, data);
        });
  }

  Future<void> ensureRoomForPlayer({
    required String roomCode,
    required String playerId,
    required String playerName,
  }) async {
    try {
      final DocumentReference<Map<String, dynamic>> ref = _firestore
          .collection(_collection)
          .doc(roomCode);

      await _firestore.runTransaction((Transaction tx) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot = await tx.get(
          ref,
        );

        if (!snapshot.exists || snapshot.data() == null) {
          final PlayerState player = PlayerState(
            id: playerId,
            name: playerName,
            timeline: <TrackCard>[],
            tokensCount: 2,
            isReady: false,
          );
          final GameRoom created = GameRoom(
            roomCode: roomCode,
            players: <String, PlayerState>{player.id: player},
            hostPlayerId: player.id,
            turnPlayerId: player.id,
          );

          tx.set(ref, created.toMap());
          return;
        }

        final GameRoom room = GameRoom.fromMap(roomCode, snapshot.data()!);
        if (!room.players.containsKey(playerId)) {
          final PlayerState joined = PlayerState(
            id: playerId,
            name: playerName,
            timeline: <TrackCard>[],
            tokensCount: room.rules.startingTokens,
            isReady: false,
          );
          room.initializeJoiningPlayer(joined);
          room.players[playerId] = joined;
        }
        if (room.players.length == 1) {
          room.hostPlayerId = playerId;
          room.turnPlayerId = playerId;
        }

        tx.set(ref, _roomDataForWrite(room, snapshot.data()!));
      });
    } on FirebaseException catch (error) {
      throw RoomActionException(
        message: 'Could not join room.',
        retryable: _isRetryable(error),
      );
    }
  }

  Future<void> selectTrackPack({
    required String roomCode,
    required String actorId,
    required TrackPack pack,
    required List<TrackCard> tracks,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: true,
    mutate: (GameRoom room) {
      final List<TrackCard> availableTracks = tracks
          .where((TrackCard track) => !room.usedTrackIds.contains(track.id))
          .toList(growable: true);
      availableTracks.shuffle(_random);
      final List<TrackCard> startingTracks = availableTracks
          .take(room.players.length)
          .toList(growable: true);
      room.selectTrackPack(
        packId: pack.id,
        packName: pack.name,
        startingTracks: startingTracks,
      );
    },
  );

  Future<void> startRound({
    required String roomCode,
    required String actorId,
    required TrackCard track,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: true,
      mutate: (GameRoom room) {
        if (!BetaFeatureFlags.enablePowerUps && room.rules.enablePowerUps) {
          room.rules = BetaFeatureFlags.applyToRules(room.rules);
        }
        room.startRound(track);
      },
      startingMatch: true,
      changingRules: true,
    );
  }

  Future<void> updateRules({
    required String roomCode,
    required String actorId,
    required GameRulesConfig rules,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: false,
    changingRules: true,
    mutate: (GameRoom room) {
      if (room.hostPlayerId != actorId) {
        throw RoomActionException(message: 'Only the host can change rules.');
      }
      room.updateRules(rules);
    },
  );

  Future<void> buyPowerUp({
    required String roomCode,
    required String actorId,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: false,
    mutate: (GameRoom room) => room.buyPowerUp(actorId),
  );

  Future<void> usePowerUp({
    required String roomCode,
    required String actorId,
    required PowerUpType type,
    required String? expectedTrackId,
    TrackCard? replacement,
    String? partnerId,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: false,
    mutate: (GameRoom room) {
      if (room.currentTrack?.id != expectedTrackId) {
        throw RoomActionException(message: 'The current track has changed.');
      }
      room.usePowerUp(
        playerId: actorId,
        type: type,
        replacement: replacement,
        partnerId: partnerId,
      );
    },
  );

  Future<void> submitGuess({
    required String roomCode,
    required String actorId,
    required String title,
    required String artist,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: true,
    mutate: (GameRoom room) => room.submitGuess(title: title, artist: artist),
  );

  Future<void> skipGuess({required String roomCode, required String actorId}) =>
      _mutateRoom(
        roomCode: roomCode,
        actorId: actorId,
        requiresTurnOwner: true,
        mutate: (GameRoom room) => room.skipGuess(),
      );

  Future<void> reviewGuess({
    required String roomCode,
    required String actorId,
    required bool accepted,
  }) => _mutateRoom(
    roomCode: roomCode,
    actorId: actorId,
    requiresTurnOwner: false,
    mutate: (GameRoom room) =>
        room.reviewGuess(playerId: actorId, accepted: accepted),
  );

  Future<void> skipTrack({
    required String roomCode,
    required String actorId,
    required TrackCard replacement,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: true,
      mutate: (GameRoom room) =>
          room.skipCurrentTrack(replacement: replacement),
    );
  }

  Future<void> buyCard({
    required String roomCode,
    required String actorId,
    required TrackCard boughtCard,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: true,
      mutate: (GameRoom room) =>
          room.buyCardWithoutGuess(boughtCard: boughtCard),
    );
  }

  Future<void> choosePlacement({
    required String roomCode,
    required String actorId,
    required int index,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: true,
      mutate: (GameRoom room) => room.choosePlacementForActivePlayer(index),
    );
  }

  Future<void> placeChallengeToken({
    required String roomCode,
    required String actorId,
    required int targetIndex,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: false,
      mutate: (GameRoom room) {
        if (room.turnPlayerId == actorId) {
          throw RoomActionException(
            message: 'Active player cannot place challenge token.',
          );
        }
        room.placeChallengeToken(playerId: actorId, targetIndex: targetIndex);
      },
    );
  }

  Future<void> passChallenge({
    required String roomCode,
    required String actorId,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: false,
      mutate: (GameRoom room) => room.passChallenge(playerId: actorId),
    );
  }

  Future<void> revealRound({
    required String roomCode,
    required String actorId,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: true,
      mutate: (GameRoom room) => room.revealRound(),
    );
  }

  Future<void> toggleReady({
    required String roomCode,
    required String actorId,
    required bool isReady,
  }) {
    return _mutateRoom(
      roomCode: roomCode,
      actorId: actorId,
      requiresTurnOwner: false,
      mutate: (GameRoom room) {
        final PlayerState? player = room.players[actorId];
        if (player == null) {
          throw RoomActionException(message: 'Player is not in the room.');
        }
        player.isReady = isReady;
      },
    );
  }

  Future<void> leaveRoom({required String roomCode, required String actorId}) {
    final DocumentReference<Map<String, dynamic>> ref = _firestore
        .collection(_collection)
        .doc(roomCode);

    return _runTransaction(() async {
      await _firestore.runTransaction((Transaction tx) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot = await tx.get(
          ref,
        );
        if (!snapshot.exists || snapshot.data() == null) {
          throw RoomActionException(message: 'Room does not exist.');
        }

        final GameRoom room = GameRoom.fromMap(roomCode, snapshot.data()!);
        if (!room.players.containsKey(actorId)) {
          throw RoomActionException(message: 'Player is not in the room.');
        }

        room.leavePlayer(actorId);
        tx.set(ref, _roomDataForWrite(room, snapshot.data()!));
      });
    });
  }

  Future<void> _mutateRoom({
    required String roomCode,
    required String actorId,
    required bool requiresTurnOwner,
    required void Function(GameRoom room) mutate,
    bool startingMatch = false,
    bool changingRules = false,
  }) async {
    final DocumentReference<Map<String, dynamic>> ref = _firestore
        .collection(_collection)
        .doc(roomCode);

    await _runTransaction(() async {
      await _firestore.runTransaction((Transaction tx) async {
        final DocumentSnapshot<Map<String, dynamic>> snapshot = await tx.get(
          ref,
        );
        if (!snapshot.exists || snapshot.data() == null) {
          throw RoomActionException(message: 'Room does not exist.');
        }

        final GameRoom room = GameRoom.fromMap(roomCode, snapshot.data()!);
        if (!room.players.containsKey(actorId)) {
          throw RoomActionException(message: 'Player is not in the room.');
        }
        if (requiresTurnOwner && room.turnPlayerId != actorId) {
          throw RoomActionException(
            message: 'This action is only available for active player.',
          );
        }

        mutate(room);
        final Map<String, dynamic> data = _roomDataForWrite(
          room,
          snapshot.data()!,
          changingRules: changingRules,
        );
        if (startingMatch) {
          data['matchStarted'] = true;
        }
        tx.set(ref, data);
      });
    });
  }

  Map<String, dynamic> _roomDataForWrite(
    GameRoom room,
    Map<String, dynamic> previous, {
    bool changingRules = false,
  }) {
    final Map<String, dynamic> data = room.toMap();
    if (!changingRules) {
      if (previous.containsKey('rules')) {
        data['rules'] = previous['rules'];
      } else {
        data.remove('rules');
      }
    }
    if (!previous.containsKey('matchStarted')) {
      data.remove('matchStarted');
    }
    if (previous.containsKey('turnStartedAt')) {
      data['turnStartedAt'] = previous['turnStartedAt'];
    }
    return data;
  }

  Future<void> _runTransaction(Future<void> Function() action) async {
    try {
      await action();
    } on RoomActionException {
      rethrow;
    } on FirebaseException catch (error) {
      throw RoomActionException(
        message: 'Network conflict. Please retry.',
        retryable: _isRetryable(error),
      );
    }
  }

  static bool _isRetryable(FirebaseException error) {
    const Set<String> retryableCodes = <String>{
      'aborted',
      'cancelled',
      'deadline-exceeded',
      'internal',
      'resource-exhausted',
      'unavailable',
      'unknown',
    };
    return retryableCodes.contains(error.code);
  }
}
