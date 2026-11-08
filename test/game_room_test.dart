import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';

void main() {
  group('GameRoom round flow', () {
    test('active player placement and challenge resolve correctly', () {
      final room = GameRoom.demo();

      room.startRound(
        TrackCard(
          id: 'track-2',
          year: 2005,
          title: 'Test Track',
          artist: 'Test Artist',
        ),
      );

      room.choosePlacementForActivePlayer(1);
      room.skipGuess();
      room.placeChallengeToken(playerId: 'bob', targetIndex: 0);
      room.revealRound();

      expect(room.status, GameStatus.playing);
      expect(room.activePlayer.id, 'bob');
      expect(room.players['alice']!.timeline.length, 2);
      expect(room.players['bob']!.tokensCount, 1);
    });

    test('round start requires at least two ready players', () {
      final room = GameRoom.demo();
      room.players['bob']!.isReady = false;

      expect(room.canStartRound, isFalse);

      room.players['bob']!.isReady = true;
      expect(room.canStartRound, isTrue);
    });

    test('starting a round loads one hidden card onto the table', () {
      final room = GameRoom.demo();

      room.startRound(
        const TrackCard(
          id: 'round-1',
          year: 1984,
          title: 'Time After Time',
          artist: 'Cyndi Lauper',
        ),
      );

      expect(room.currentTrack?.id, 'round-1');
      expect(room.timeLocation, isNull);
      expect(room.placedTokens, isEmpty);
      expect(room.status, GameStatus.playing);
    });

    test('a close guess is reviewed after the card is revealed', () {
      final room = GameRoom.demo();
      room.startRound(
        const TrackCard(
          id: 'guess-1',
          year: 1984,
          title: 'Time After Time',
          artist: 'Cyndi Lauper',
        ),
      );

      room.choosePlacementForActivePlayer(1);
      room.submitGuess(title: 'Time After Tim', artist: 'Cyndi Lauper');
      expect(room.status, GameStatus.challenging);
      room.passChallenge(playerId: 'bob');
      room.revealRound();
      expect(room.status, GameStatus.guessReview);
      room.reviewGuess(playerId: 'bob', accepted: true);

      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.tokensCount, 3);
    });

    test('an exact guess requires peer approval after the reveal', () {
      final room = GameRoom.demo();
      room.startRound(
        const TrackCard(
          id: 'exact-guess',
          year: 1984,
          title: 'Time After Time',
          artist: 'Cyndi Lauper',
        ),
      );

      room.choosePlacementForActivePlayer(1);
      room.submitGuess(title: 'Time After Time', artist: 'Cyndi Lauper');
      room.passChallenge(playerId: 'bob');
      room.revealRound();
      expect(room.status, GameStatus.guessReview);
      room.reviewGuess(playerId: 'bob', accepted: true);

      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.tokensCount, 3);
    });

    test('other players can reject a guess to deny the token', () {
      final room = GameRoom.demo();
      room.startRound(
        const TrackCard(
          id: 'rejected-guess',
          year: 1984,
          title: 'Time After Time',
          artist: 'Cyndi Lauper',
        ),
      );

      room.choosePlacementForActivePlayer(1);
      room.submitGuess(title: 'Made Up Title', artist: 'Made Up Artist');
      room.passChallenge(playerId: 'bob');
      room.revealRound();
      expect(room.status, GameStatus.guessReview);
      room.reviewGuess(playerId: 'bob', accepted: false);

      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.tokensCount, 2);
    });

    test('a guess with unusual spelling still goes to a peer vote', () {
      final room = GameRoom.demo();
      room.startRound(
        const TrackCard(
          id: 'polish-guess',
          year: 2010,
          title: 'Za zdrowie pań!',
          artist: 'Czesław Śpiewa',
        ),
      );

      room.choosePlacementForActivePlayer(1);
      room.submitGuess(title: 'Za zdrowie pan', artist: 'Czeslaw Spiewa');
      room.passChallenge(playerId: 'bob');
      room.revealRound();
      expect(room.status, GameStatus.guessReview);
      room.reviewGuess(playerId: 'bob', accepted: true);

      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.tokensCount, 3);
    });

    test('tracks cannot be reused after being dealt or played', () {
      final room = GameRoom.demo();
      const TrackCard newTrack = TrackCard(
        id: 'unique-track',
        year: 1984,
        title: 'Time After Time',
        artist: 'Cyndi Lauper',
      );

      expect(
        room.usedTrackIds,
        containsAll(<String>['seed-alice', 'seed-bob']),
      );
      room.startRound(newTrack);

      expect(room.usedTrackIds, contains('unique-track'));
      expect(
        () => room.skipCurrentTrack(replacement: newTrack),
        throwsStateError,
      );
    });

    test(
      'selecting a pack deals a different starting card to every player',
      () {
        final room = GameRoom(
          roomCode: 'PACK1',
          hostPlayerId: 'alice',
          turnPlayerId: 'alice',
          players: <String, PlayerState>{
            'alice': PlayerState(
              id: 'alice',
              name: 'Alice',
              timeline: <TrackCard>[],
              isReady: true,
            ),
            'bob': PlayerState(
              id: 'bob',
              name: 'Bob',
              timeline: <TrackCard>[],
              isReady: true,
            ),
          },
        );
        final List<TrackCard> tracks = <TrackCard>[
          const TrackCard(
            id: 'pack-1',
            year: 1981,
            title: 'One',
            artist: 'Artist',
          ),
          const TrackCard(
            id: 'pack-2',
            year: 1982,
            title: 'Two',
            artist: 'Artist',
          ),
        ];

        room.selectTrackPack(
          packId: 'pop',
          packName: 'Pop',
          startingTracks: tracks,
        );

        expect(room.selectedPackId, 'pop');
        expect(
          room.players['alice']!.timeline.single.id,
          isNot(room.players['bob']!.timeline.single.id),
        );
        expect(room.usedTrackIds, containsAll(<String>['pack-1', 'pack-2']));
      },
    );

    test('changing a pack before the first round redeals starting cards', () {
      final room = GameRoom(
        roomCode: 'PACK2',
        hostPlayerId: 'alice',
        turnPlayerId: 'alice',
        players: <String, PlayerState>{
          'alice': PlayerState(
            id: 'alice',
            name: 'Alice',
            timeline: <TrackCard>[],
            isReady: true,
          ),
          'bob': PlayerState(
            id: 'bob',
            name: 'Bob',
            timeline: <TrackCard>[],
            isReady: true,
          ),
        },
      );
      final List<TrackCard> firstPack = <TrackCard>[
        const TrackCard(id: 'first-1', year: 1981, title: 'One', artist: 'A'),
        const TrackCard(id: 'first-2', year: 1982, title: 'Two', artist: 'A'),
      ];
      final List<TrackCard> secondPack = <TrackCard>[
        const TrackCard(
          id: 'second-1',
          year: 1991,
          title: 'Three',
          artist: 'B',
        ),
        const TrackCard(id: 'second-2', year: 1992, title: 'Four', artist: 'B'),
      ];

      room.selectTrackPack(
        packId: 'first',
        packName: 'First',
        startingTracks: firstPack,
      );
      room.selectTrackPack(
        packId: 'second',
        packName: 'Second',
        startingTracks: secondPack,
      );

      expect(room.selectedPackId, 'second');
      expect(room.players['alice']!.timeline.single.id, 'second-1');
      expect(room.players['bob']!.timeline.single.id, 'second-2');
      expect(room.usedTrackIds, containsAll(<String>['second-1', 'second-2']));
      expect(room.usedTrackIds, isNot(contains('first-1')));
      expect(room.usedTrackIds, isNot(contains('first-2')));
    });

    test(
      'equal-year track can be placed before or after an existing track',
      () {
        for (final int placement in <int>[0, 1]) {
          final room = GameRoom(
            roomCode: 'EQUAL$placement',
            hostPlayerId: 'alice',
            turnPlayerId: 'alice',
            selectedPackId: 'test-pack',
            selectedPackName: 'Test Pack',
            players: <String, PlayerState>{
              'alice': PlayerState(
                id: 'alice',
                name: 'Alice',
                timeline: <TrackCard>[
                  const TrackCard(
                    id: 'existing',
                    year: 1987,
                    title: 'Existing Track',
                    artist: 'Existing Artist',
                  ),
                ],
                isReady: true,
              ),
              'bob': PlayerState(
                id: 'bob',
                name: 'Bob',
                timeline: const <TrackCard>[],
                isReady: true,
              ),
            },
          );

          room.startRound(
            const TrackCard(
              id: 'equal-year',
              year: 1987,
              title: 'Equal Year Track',
              artist: 'Equal Year Artist',
            ),
          );
          room.choosePlacementForActivePlayer(placement);
          room.skipGuess();
          room.passChallenge(playerId: 'bob');
          room.revealRound();

          expect(room.players['alice']!.timeline, hasLength(2));
        }
      },
    );

    test('reveal waits for every non-active player response', () {
      final room = GameRoom.demo();

      room.startRound(
        const TrackCard(
          id: 'waiting-round',
          year: 2005,
          title: 'Test Track',
          artist: 'Test Artist',
        ),
      );
      room.choosePlacementForActivePlayer(1);

      expect(room.canReveal, isFalse);
      room.skipGuess();
      room.passChallenge(playerId: 'bob');
      expect(room.canReveal, isTrue);
    });

    test('a player cannot challenge after passing', () {
      final GameRoom room = GameRoom(
        roomCode: 'PASS42',
        turnPlayerId: 'alice',
        selectedPackId: 'pass-pack',
        players: <String, PlayerState>{
          'alice': PlayerState(
            id: 'alice',
            name: 'Alice',
            isReady: true,
            timeline: <TrackCard>[
              TrackCard(
                id: 'alice-track',
                year: 2000,
                title: 'Alice Track',
                artist: 'Alice Artist',
              ),
            ],
          ),
          'bob': PlayerState(
            id: 'bob',
            name: 'Bob',
            isReady: true,
            timeline: const <TrackCard>[],
          ),
        },
      );
      room.startRound(
        const TrackCard(
          id: 'pass-track',
          year: 2010,
          title: 'Pass Track',
          artist: 'Pass Artist',
        ),
      );
      room.choosePlacementForActivePlayer(1);
      room.skipGuess();
      room.passChallenge(playerId: 'bob');

      expect(
        () => room.placeChallengeToken(playerId: 'bob', targetIndex: 0),
        throwsStateError,
      );
    });

    test('host player id survives serialization', () {
      final room = GameRoom.demo();

      final restored = GameRoom.fromMap(room.roomCode, room.toMap());

      expect(restored.hostPlayerId, 'alice');
    });

    test('game over expires the room after 24 hours', () {
      final room = GameRoom.demo();
      room.players['alice']!.tokensCount = 3;
      room.players['alice']!.timeline.addAll(
        List<TrackCard>.generate(
          9,
          (int index) => TrackCard(
            id: 'winning-$index',
            year: 2002 + index,
            title: 'Winning $index',
            artist: 'Alice',
          ),
        ),
      );
      final DateTime beforeGameOver = DateTime.now();

      room.buyCardWithoutGuess(
        boughtCard: const TrackCard(
          id: 'winning-card',
          year: 2020,
          title: 'Winning Card',
          artist: 'Alice',
        ),
      );

      expect(room.status, GameStatus.gameOver);
      expect(room.expiresAt, isNotNull);
      expect(
        room.expiresAt!.toDate(),
        greaterThanOrEqualTo(beforeGameOver.add(const Duration(hours: 24))),
      );
      expect(
        GameRoom.fromMap(room.roomCode, room.toMap()).expiresAt,
        room.expiresAt,
      );
    });

    test('leaving host transfers host and turn to next player', () {
      final room = GameRoom.demo();
      room.players['charlie'] = PlayerState(
        id: 'charlie',
        name: 'Charlie',
        timeline: const <TrackCard>[],
        isReady: false,
      );

      room.leavePlayer('alice');

      expect(room.players.containsKey('alice'), isFalse);
      expect(room.hostPlayerId, 'bob');
      expect(room.turnPlayerId, 'bob');
    });

    test(
      'active player leaving during round clears round and advances turn',
      () {
        final room = GameRoom.demo();
        room.players['charlie'] = PlayerState(
          id: 'charlie',
          name: 'Charlie',
          timeline: const <TrackCard>[],
          isReady: false,
        );

        room.startRound(
          TrackCard(
            id: 'track-3',
            year: 2011,
            title: 'Rolling in the Deep',
            artist: 'Adele',
          ),
        );
        room.choosePlacementForActivePlayer(1);

        room.leavePlayer('alice');

        expect(room.status, GameStatus.playing);
        expect(room.currentTrack, isNull);
        expect(room.timeLocation, isNull);
        expect(room.turnPlayerId, 'bob');
      },
    );

    test('single player room is valid before others join', () {
      final room = GameRoom(
        roomCode: 'SOLO42',
        hostPlayerId: 'alice',
        turnPlayerId: 'alice',
        players: <String, PlayerState>{
          'alice': PlayerState(
            id: 'alice',
            name: 'Alice',
            timeline: const <TrackCard>[],
            isReady: false,
          ),
        },
      );

      expect(room.players.length, 1);
      expect(room.canStartRound, isFalse);
    });

    test('leaving the last player keeps an empty room', () {
      final room = GameRoom(
        roomCode: 'EMPTY1',
        hostPlayerId: 'alice',
        turnPlayerId: 'alice',
        players: <String, PlayerState>{
          'alice': PlayerState(
            id: 'alice',
            name: 'Alice',
            timeline: const <TrackCard>[],
          ),
        },
      );

      room.leavePlayer('alice');

      expect(room.players, isEmpty);
      expect(room.roomCode, 'EMPTY1');
      expect(room.currentTrack, isNull);
    });
  });
}
