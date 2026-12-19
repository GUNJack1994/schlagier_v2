import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';

void main() {
  group('Power-ups', () {
    const TrackCard track = TrackCard(
      id: 'power-track',
      year: 2010,
      title: 'Track',
      artist: 'Artist',
    );
    GameRoom started({bool clip = false}) {
      final GameRoom room = GameRoom.demo();
      room.updateRules(
        GameRulesConfig(
          enablePowerUps: true,
          startingPowerUps: 0,
          useMidTrack40sClip: clip,
          enableTitleArtistGuess: false,
        ),
      );
      room.startRound(track);
      return room;
    }

    test(
      'initial inventory, fifth-card bonus and shop survive serialization',
      () {
        final GameRoom room = GameRoom.demo();
        room.updateRules(
          const GameRulesConfig(
            enablePowerUps: true,
            startingPowerUps: 2,
            enableTitleArtistGuess: false,
          ),
        );
        room.players['alice']!.timeline.addAll(<TrackCard>[
          const TrackCard(id: 'p2', year: 1996, title: 't', artist: 'a'),
          const TrackCard(id: 'p3', year: 1997, title: 't', artist: 'a'),
          const TrackCard(id: 'p4', year: 1998, title: 't', artist: 'a'),
        ]);
        room.startRound(track);
        expect(
          room.players.values.every((p) => p.powerUps.length == 2),
          isTrue,
        );
        room.choosePlacementForActivePlayer(4);
        room.passChallenge(playerId: 'bob');
        room.revealRound();
        expect(room.players['alice']!.powerUps.length, 3);
        expect(room.players['alice']!.fifthCardBonusAwarded, isTrue);
        final GameRoom restored = GameRoom.fromMap(room.roomCode, room.toMap());
        expect(
          restored.players['alice']!.powerUps,
          room.players['alice']!.powerUps,
        );
        restored.buyPowerUp('bob');
        expect(restored.players['bob']!.tokensCount, 0);
        expect(restored.players['bob']!.powerUps.length, 3);
        expect(() => restored.buyPowerUp('bob'), throwsStateError);
      },
    );

    test(
      'encore and forced swap validate turn and retain unused power-ups on failure',
      () {
        final GameRoom room = started(clip: true);
        room.players['alice']!.powerUps.add(PowerUpType.bis);
        room.players['bob']!.powerUps.add(PowerUpType.forcedTrackSwap);
        room.usePowerUp(playerId: 'alice', type: PowerUpType.bis);
        expect(room.clipExtraSeconds, 20);
        expect(
          () => room.usePowerUp(
            playerId: 'bob',
            type: PowerUpType.forcedTrackSwap,
          ),
          throwsStateError,
        );
        expect(
          room.players['bob']!.powerUps,
          contains(PowerUpType.forcedTrackSwap),
        );
        const TrackCard next = TrackCard(
          id: 'replacement',
          year: 2000,
          title: 't',
          artist: 'a',
        );
        room.usePowerUp(
          playerId: 'bob',
          type: PowerUpType.forcedTrackSwap,
          replacement: next,
        );
        expect(room.currentTrack!.id, 'replacement');
        expect(room.clipExtraSeconds, 0);
      },
    );

    test('shield blocks challenges and duet rewards the selected partner', () {
      final GameRoom room = started();
      room.players['alice']!.powerUps.addAll(<PowerUpType>[
        PowerUpType.vinylShield,
        PowerUpType.duet,
      ]);
      room.usePowerUp(playerId: 'alice', type: PowerUpType.vinylShield);
      room.usePowerUp(
        playerId: 'alice',
        type: PowerUpType.duet,
        partnerId: 'bob',
      );
      room.choosePlacementForActivePlayer(1);
      expect(
        () => room.placeChallengeToken(playerId: 'bob', targetIndex: 0),
        throwsStateError,
      );
      expect(room.canReveal, isTrue);
      room.revealRound();
      expect(room.players['bob']!.tokensCount, 3);
    });

    test(
      'golden decade penalizes a wrong placement and amnesty returns an unclaimed card',
      () {
        final GameRoom room = started();
        room.players['alice']!.powerUps.addAll(<PowerUpType>[
          PowerUpType.goldenDecade,
          PowerUpType.amnesty,
        ]);
        room.usePowerUp(playerId: 'alice', type: PowerUpType.goldenDecade);
        expect(room.goldenDecadeIsBeforeSplit, isFalse);
        room.usePowerUp(playerId: 'alice', type: PowerUpType.amnesty);
        room.choosePlacementForActivePlayer(0);
        room.passChallenge(playerId: 'bob');
        room.revealRound();
        expect(room.players['alice']!.tokensCount, 1);
        expect(room.usedTrackIds, isNot(contains(track.id)));
      },
    );

    test('successful mic steal beats amnesty and yields a token', () {
      final GameRoom room = started();
      room.players['alice']!.powerUps.add(PowerUpType.amnesty);
      room.players['bob']!.powerUps.add(PowerUpType.micSteal);
      room.usePowerUp(playerId: 'alice', type: PowerUpType.amnesty);
      room.choosePlacementForActivePlayer(0);
      room.usePowerUp(playerId: 'bob', type: PowerUpType.micSteal);
      room.placeChallengeToken(playerId: 'bob', targetIndex: 1);
      room.revealRound();
      expect(room.players['bob']!.timeline.last.id, track.id);
      expect(room.players['bob']!.tokensCount, 2);
      expect(room.usedTrackIds, contains(track.id));
    });

    test('a challenger earns the fifth-card bonus only once', () {
      final GameRoom room = GameRoom.demo();
      room.updateRules(
        const GameRulesConfig(
          enablePowerUps: true,
          startingPowerUps: 0,
          enableTitleArtistGuess: false,
        ),
      );
      room.players['bob']!.timeline.addAll(<TrackCard>[
        const TrackCard(id: 'b2', year: 1996, title: 't', artist: 'a'),
        const TrackCard(id: 'b3', year: 1997, title: 't', artist: 'a'),
        const TrackCard(id: 'b4', year: 1998, title: 't', artist: 'a'),
      ]);
      room.players['bob']!.tokensCount = 5;
      room.startRound(track);
      room.choosePlacementForActivePlayer(0);
      room.placeChallengeToken(playerId: 'bob', targetIndex: 1);
      room.revealRound();
      expect(room.players['bob']!.timeline.length, 5);
      expect(room.players['bob']!.powerUps.length, 1);
      final GameRoom restored = GameRoom.fromMap(room.roomCode, room.toMap());
      restored.players['bob']!.timeline.removeLast();
      restored.buyCardWithoutGuess(
        boughtCard: const TrackCard(
          id: 'later',
          year: 2011,
          title: 't',
          artist: 'a',
        ),
      );
      expect(restored.players['bob']!.timeline.length, 5);
      expect(restored.players['bob']!.powerUps.length, 1);
    });

    test(
      'amnesty accepts a title-only guess and returns an unclaimed card',
      () {
        final GameRoom room = GameRoom.demo();
        room.updateRules(
          const GameRulesConfig(enablePowerUps: true, startingPowerUps: 0),
        );
        room.startRound(track);
        room.players['alice']!.powerUps.add(PowerUpType.amnesty);
        room.usePowerUp(playerId: 'alice', type: PowerUpType.amnesty);
        room.choosePlacementForActivePlayer(0);
        room.submitGuess(title: 'Track', artist: '');
        room.passChallenge(playerId: 'bob');
        room.revealRound();
        expect(room.status, GameStatus.guessReview);
        expect(room.usedTrackIds, contains(track.id));
        room.reviewGuess(playerId: 'bob', accepted: true);
        expect(room.usedTrackIds, isNot(contains(track.id)));
        expect(room.players['alice']!.tokensCount, 3);
      },
    );

    test('antique sale discounts a card bought between rounds', () {
      final GameRoom room = started();
      room.choosePlacementForActivePlayer(1);
      room.passChallenge(playerId: 'bob');
      room.revealRound();
      room.players['bob']!.powerUps.add(PowerUpType.antiqueSale);
      room.usePowerUp(playerId: 'bob', type: PowerUpType.antiqueSale);
      room.buyCardWithoutGuess(
        boughtCard: const TrackCard(
          id: 'sale',
          year: 2008,
          title: 't',
          artist: 'a',
        ),
      );
      expect(room.players['bob']!.tokensCount, 0);
      expect(room.players['bob']!.timeline.any((c) => c.id == 'sale'), isTrue);
    });
  });

  group('Match settings', () {
    const TrackCard track = TrackCard(
      id: 'rules-track',
      year: 2010,
      title: 'Track',
      artist: 'Artist',
    );

    test('settings round-trip and initialize tokens for all players', () {
      final GameRoom room = GameRoom.demo();
      const GameRulesConfig rules = GameRulesConfig(
        cardsToWin: 5,
        startingTokens: 0,
        useMidTrack40sClip: true,
        enableTitleArtistGuess: false,
        allowChallengeWithoutTokens: true,
      );
      room.updateRules(rules);
      final GameRoom restored = GameRoom.fromMap(room.roomCode, room.toMap());
      expect(restored.rules.toMap(), rules.toMap());
      expect(restored.players.values.every((p) => p.tokensCount == 0), isTrue);
      restored.startRound(track);
      expect(restored.matchStarted, isTrue);
      expect(() => restored.updateRules(rules), throwsStateError);
    });

    test('disabled guessing and free challenges use configured win target', () {
      final GameRoom room = GameRoom.demo();
      room.updateRules(
        const GameRulesConfig(
          cardsToWin: 5,
          startingTokens: 0,
          enableTitleArtistGuess: false,
          allowChallengeWithoutTokens: true,
        ),
      );
      room.players['alice']!.timeline.addAll(<TrackCard>[
        const TrackCard(id: 'a2', year: 1996, title: 'a', artist: 'a'),
        const TrackCard(id: 'a3', year: 1997, title: 'b', artist: 'b'),
        const TrackCard(id: 'a4', year: 1998, title: 'c', artist: 'c'),
      ]);
      room.startRound(track);
      room.choosePlacementForActivePlayer(4);
      expect(room.status, GameStatus.challenging);
      room.placeChallengeToken(playerId: 'bob', targetIndex: 0);
      expect(room.players['bob']!.tokensCount, 0);
      room.revealRound();
      expect(room.status, GameStatus.gameOver);
      expect(room.players['alice']!.timeline.length, 5);
    });

    test(
      'challenge spends an available token even when free challenge enabled',
      () {
        final GameRoom room = GameRoom.demo();
        room.updateRules(
          const GameRulesConfig(
            allowChallengeWithoutTokens: true,
            enableTitleArtistGuess: false,
          ),
        );
        room.startRound(track);
        room.choosePlacementForActivePlayer(1);
        room.placeChallengeToken(playerId: 'bob', targetIndex: 0);
        expect(room.players['bob']!.tokensCount, 1);
      },
    );

    test('legacy timer fields are ignored', () {
      final Map<String, dynamic> data = GameRoom.demo().toMap();
      data['rules'] = <String, dynamic>{
        ...const GameRulesConfig().toMap(),
        'turnTimeLimitSeconds': 30,
      }..remove('useMidTrack40sClip');
      data['turnStartedAt'] = 'obsolete';
      final GameRoom room = GameRoom.fromMap('DEMO42', data);
      expect(room.rules.useMidTrack40sClip, isFalse);
      room.startRound(track);
      room.choosePlacementForActivePlayer(1);
      expect(room.status, GameStatus.guessing);
      expect(room.toMap().containsKey('turnStartedAt'), isFalse);
    });
  });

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
