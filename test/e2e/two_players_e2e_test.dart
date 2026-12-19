import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';

const String _roomCode = 'ROOM42';
const String _packId = 'pack-e2e';

TrackCard _card(String id, int year) =>
    TrackCard(id: id, year: year, title: 'Title $id', artist: 'Artist $id');

List<TrackCard> _years(String prefix, List<int> years) => <TrackCard>[
  for (int i = 0; i < years.length; i++) _card('$prefix${i + 1}', years[i]),
];

class _FakePlayer extends StatelessWidget {
  const _FakePlayer();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close player'),
      ),
    ),
  );
}

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// One simulated phone: its own MaterialApp/Navigator and its own signed-in
/// user, all talking to the shared in-memory Firestore.
class _Phone {
  _Phone(this.tester, this.uid, this.name, this.db, {this.landscape = false})
    : key = GlobalKey(debugLabel: uid);

  final WidgetTester tester;
  final String uid;
  final String name;
  final FakeFirebaseFirestore db;
  final GlobalKey key;
  final bool landscape;
  bool? lastPlaybackUsesClip;
  int? lastClipExtraSeconds;

  Widget build() {
    final MockFirebaseAuth auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: uid),
    );
    return SizedBox(
      width: landscape ? 800 : 450,
      height: landscape ? 360 : 1800,
      child: AppServices(
        roomServiceFactory: () =>
            FirestoreRoomService(firestore: db, auth: auth),
        catalogServiceFactory: () => MusicCatalogService(firestore: db),
        trackPlayerBuilder: (_, bool useClip, int extraSeconds) {
          lastPlaybackUsesClip = useClip;
          lastClipExtraSeconds = extraSeconds;
          return const _FakePlayer();
        },
        child: KeyedSubtree(key: key, child: const MyApp(firebaseReady: true)),
      ),
    );
  }

  Finder within(Finder matching) =>
      find.descendant(of: find.byKey(key), matching: matching);

  Finder text(String value) => within(find.text(value));

  Finder button(String label) =>
      within(find.widgetWithText(FilledButton, label));

  Finder outlined(String label) =>
      within(find.widgetWithText(OutlinedButton, label));

  /// The timeline is a lazy horizontal ListView, so a slot button only exists
  /// once it is scrolled near the viewport.
  Future<Finder> slot(int index) async {
    final Finder scrollable = within(
      find.byWidgetPredicate(
        (Widget w) => w is Scrollable && w.axis == Axis.horizontal,
      ),
    );
    await tester.drag(scrollable.first, const Offset(20000, 0));
    await tester.pump();
    final Finder button = find.descendant(
      of: within(find.byKey(ValueKey<String>('slot-$index'))),
      matching: find.byType(FilledButton),
    );
    await tester.scrollUntilVisible(button, 200, scrollable: scrollable.first);
    return button;
  }

  Future<void> tapSlot(int index) async => tap(await slot(index));

  Future<String> slotLabel(int index) async {
    final FilledButton button = tester.widget(await slot(index));
    return (button.child as Text).data!;
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsAtLeastNWidgets(1), reason: '$name: nothing to tap');
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle(tester);
  }

  bool isEnabled(Finder finder) {
    final Widget widget = tester.widget(finder.first);
    return widget is ButtonStyleButton && widget.onPressed != null;
  }

  Future<void> enterTable(String nickname, String roomCode) async {
    await tap(text('PLAY ONLINE (VIRTUAL TABLE)'));
    await tap(text('Join game'));
    final Finder fields = within(find.byType(TextField));
    await tester.enterText(fields.at(0), roomCode);
    await tester.enterText(fields.at(1), nickname);
    await tap(button('Join room'));
  }

  Future<void> dismissRoundResult() async {
    if (text('Round result').evaluate().isNotEmpty) {
      await tap(button('Continue'));
    }
  }
}

class _Table {
  _Table(this.tester, this.db, {bool landscape = false})
    : alice = _Phone(tester, 'alice', 'Alice', db, landscape: landscape),
      bob = _Phone(tester, 'bob', 'Bob', db, landscape: landscape);

  final WidgetTester tester;
  final FakeFirebaseFirestore db;
  final _Phone alice;
  final _Phone bob;

  Future<void> show() async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: <Widget>[alice.build(), bob.build()]),
      ),
    );
    await settle(tester);
  }

  Future<GameRoom> room() async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot = await db
        .collection('rooms')
        .doc(_roomCode)
        .get();
    return GameRoom.fromMap(_roomCode, snapshot.data()!);
  }

  Future<void> writeRoom(void Function(GameRoom room) edit) async {
    final GameRoom current = await room();
    edit(current);
    await db.collection('rooms').doc(_roomCode).set(current.toMap());
    await settle(tester);
  }

  Future<void> seedCatalog(List<TrackCard> tracks) async {
    await db.collection('trackPacks').doc(_packId).set(<String, dynamic>{
      'name': 'E2E Pack',
      'description': 'Deterministic pack',
    });
    for (final TrackCard track in tracks) {
      await db
          .collection('trackPacks')
          .doc(_packId)
          .collection('tracks')
          .doc(track.id)
          .set(track.toMap());
    }
  }

  /// Both phones join the room through the lobby UI and mark themselves ready.
  Future<void> joinAndReady() async {
    await alice.enterTable('Alice', _roomCode);
    await bob.enterTable('Bob', _roomCode);
    await alice.tap(alice.button('Mark as ready'));
    await bob.tap(bob.button('Mark as ready'));
  }

  /// Seeds timelines, makes [roundTrack] the only unused card in the pack and
  /// starts the game from Alice's lobby, which opens the board on both phones.
  Future<void> startWith({
    required List<TrackCard> aliceTimeline,
    required List<TrackCard> bobTimeline,
    required TrackCard roundTrack,
    int aliceTokens = 2,
    int bobTokens = 2,
    GameRulesConfig? rules,
    List<TrackCard> extraTracks = const <TrackCard>[],
  }) async {
    await seedCatalog(<TrackCard>[
      ...aliceTimeline,
      ...bobTimeline,
      roundTrack,
      ...extraTracks,
    ]);
    await joinAndReady();
    await writeRoom((GameRoom room) {
      if (rules != null) room.updateRules(rules);
      room.selectedPackId = _packId;
      room.selectedPackName = 'E2E Pack';
      room.players['alice']!
        ..timeline.clear()
        ..timeline.addAll(aliceTimeline)
        ..tokensCount = aliceTokens;
      room.players['bob']!
        ..timeline.clear()
        ..timeline.addAll(bobTimeline)
        ..tokensCount = bobTokens;
      room.usedTrackIds
        ..clear()
        ..addAll(
          <TrackCard>[...aliceTimeline, ...bobTimeline].map((t) => t.id),
        );
    });
    await alice.tap(alice.button('Start game'));
    expect(alice.text('Schlagier - Virtual Table'), findsOneWidget);
    expect(bob.text('Schlagier - Virtual Table'), findsOneWidget);
  }

  Future<void> aliceListens() async {
    await alice.tap(alice.button('Play track'));
    await alice.tap(alice.button('Close player'));
  }

  /// Alice listens to the hidden track, places it and skips the guess.
  Future<void> alicePlaces(int index) async {
    await aliceListens();
    await alice.tapSlot(index);
    await alice.tap(alice.outlined('Skip guess'));
  }

  Future<void> bobPasses() => bob.tap(bob.outlined('Pass'));

  Future<void> aliceReveals() async {
    await alice.tap(alice.button('Reveal card'));
    await alice.dismissRoundResult();
    await bob.dismissRoundResult();
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late _Table table;

  Future<void> setUpTable(WidgetTester tester, {bool landscape = false}) async {
    // The test font (Ahem) is much wider than real fonts and causes harmless
    // RenderFlex overflows; every other framework error must still fail.
    final void Function(FlutterErrorDetails)? original = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) {
        return;
      }
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
    tester.view.physicalSize = landscape
        ? const Size(1600, 360)
        : const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = FakeFirebaseFirestore();
    table = _Table(tester, db, landscape: landscape);
    await table.show();
  }

  final List<TrackCard> aliceBase = _years('a', <int>[1980, 1990, 2000]);
  final List<TrackCard> bobBase = _years('b', <int>[1995]);
  final List<int> nineYears = <int>[
    1971,
    1972,
    1973,
    1974,
    1975,
    1976,
    1977,
    1978,
    1979,
  ];

  group('Game setup on two phones', () {
    testWidgets('power-up preview tracks live inventory changes', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester, landscape: true);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('preview-power', 2010),
        rules: const GameRulesConfig(
          enablePowerUps: true,
          startingPowerUps: 0,
          useMidTrack40sClip: true,
        ),
      );
      await table.writeRoom((GameRoom room) {
        room.players['alice']!.powerUps.add(PowerUpType.bis);
      });
      await table.alice.tap(table.alice.button('Play track'));
      await table.alice.tap(table.alice.within(find.byTooltip('Power-ups')));
      final Finder owned = table.alice.within(
        find.byKey(const ValueKey<String>('owned-power-up-0')),
      );
      await table.alice.tap(
        find.descendant(of: owned, matching: find.byIcon(Icons.info_outline)),
      );
      final Finder info = table.alice.within(
        find.byKey(const ValueKey<String>('power-up-info')),
      );
      final Finder use = find.descendant(
        of: info,
        matching: find.widgetWithText(FilledButton, 'Use'),
      );
      expect(table.alice.isEnabled(use), isTrue);
      await table.writeRoom((GameRoom room) {
        room.players['alice']!.powerUps.clear();
      });
      expect(table.alice.isEnabled(use), isFalse);
      await table.writeRoom((GameRoom room) {
        room.players['alice']!.powerUps.add(PowerUpType.bis);
      });
      expect(table.alice.isEnabled(use), isTrue);
      await table.alice.tap(use);
      expect((await table.room()).clipExtraSeconds, 20);
      expect((await table.room()).players['alice']!.powerUps, isEmpty);
    });

    testWidgets(
      'power-ups synchronize, swap a playing track and extend the clip',
      (WidgetTester tester) async {
        await setUpTable(tester);
        await table.startWith(
          aliceTimeline: aliceBase,
          bobTimeline: bobBase,
          roundTrack: _card('old-power', 2010),
          extraTracks: <TrackCard>[_card('new-power', 2011)],
          rules: const GameRulesConfig(
            enablePowerUps: true,
            startingPowerUps: 0,
            useMidTrack40sClip: true,
          ),
        );
        await table.writeRoom((GameRoom room) {
          room.players['alice']!.powerUps.add(PowerUpType.bis);
          room.players['bob']!.powerUps.add(PowerUpType.forcedTrackSwap);
        });
        await table.alice.tap(table.alice.button('Play track'));
        expect(table.alice.text('Close player'), findsOneWidget);
        final String oldTrackId = (await table.room()).currentTrack!.id;
        await table.bob.tap(table.bob.outlined('Power-ups (1)'));
        await table.bob.tap(table.bob.button('Use'));
        expect(
          (await table.room()).currentTrack!.id,
          oldTrackId == 'old-power' ? 'new-power' : 'old-power',
        );
        expect((await table.room()).players['bob']!.powerUps, isEmpty);
        expect(table.alice.text('Close player'), findsNothing);
        await table.alice.tap(table.alice.button('Play track'));
        await table.alice.tap(table.alice.within(find.byTooltip('Power-ups')));
        await table.alice.tap(table.alice.button('Use'));
        expect((await table.room()).clipExtraSeconds, 20);
        expect(table.alice.lastClipExtraSeconds, 20);
        await table.alice.tap(table.alice.button('Close player'));
        await table.bob.tap(table.bob.outlined('Power-ups (0)'));
        await table.bob.tap(
          table.bob.text('Shop: random power-up (-2 tokens)'),
        );
        expect((await table.room()).players['bob']!.tokensCount, 0);
        expect((await table.room()).players['bob']!.powerUps.length, 1);
      },
    );

    testWidgets('inactive player previews their live timeline in landscape', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester, landscape: true);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: _years('b', <int>[
          2005,
          1985,
          1995,
          1975,
          2015,
          1965,
          2020,
        ]),
        roundTrack: _card('preview-round', 2010),
        bobTokens: 3,
      );
      expect(table.alice.text('My timeline (3)'), findsNothing);
      expect(table.bob.text('My timeline (7)'), findsOneWidget);
      final List<FlutterErrorDetails> layoutErrors = <FlutterErrorDetails>[];
      final void Function(FlutterErrorDetails)? previousErrorHandler =
          FlutterError.onError;
      FlutterError.onError = layoutErrors.add;
      addTearDown(() => FlutterError.onError = previousErrorHandler);
      await table.bob.tap(table.bob.outlined('My timeline (7)'));
      final Finder dialog = table.bob.within(find.byType(Dialog));
      expect(dialog, findsOneWidget);
      Finder inside(Finder finder) =>
          find.descendant(of: dialog, matching: finder);
      expect(inside(find.text('Bob')), findsOneWidget);
      expect(inside(find.text('7 cards • 3 tokens')), findsOneWidget);
      expect(inside(find.text('Title b2')), findsOneWidget);
      expect(inside(find.text('Artist b2')), findsOneWidget);
      expect(inside(find.text('Title a1')), findsNothing);
      expect(
        tester.getTopLeft(inside(find.text('1985'))).dx,
        lessThan(tester.getTopLeft(inside(find.text('1995'))).dx),
      );
      final ListView list = tester.widget<ListView>(
        inside(find.byKey(const ValueKey<String>('my-timeline-list'))),
      );
      expect(list.scrollDirection, Axis.horizontal);
      expect(tester.getRect(dialog).bottom, lessThanOrEqualTo(360));
      await tester.drag(
        inside(find.byKey(const ValueKey<String>('my-timeline-list'))),
        const Offset(-1000, 0),
      );
      await tester.pumpAndSettle();
      expect(inside(find.text('Title b7')), findsOneWidget);
      await table.writeRoom((GameRoom room) {
        room.players['bob']!.tokensCount = 1;
        room.players['bob']!.timeline.clear();
      });
      expect(inside(find.text('0 cards • 1 tokens')), findsOneWidget);
      expect(inside(find.text('No cards on your timeline.')), findsOneWidget);
      await table.bob.tap(inside(find.text('Close')));
      expect(dialog, findsNothing);
      await table.writeRoom((GameRoom room) => room.turnPlayerId = 'bob');
      expect(table.bob.text('My timeline (0)'), findsNothing);
      expect(table.alice.text('My timeline (3)'), findsOneWidget);
      expect(layoutErrors, isEmpty);
    });

    testWidgets('host changes settings and guest sees them live', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.alice.enterTable('Alice', _roomCode);
      await table.bob.enterTable('Bob', _roomCode);
      await table.bob.tap(table.bob.outlined('Match settings'));
      expect(
        table.bob.text('Only the host can change settings.'),
        findsOneWidget,
      );
      final Finder guestCards = table.bob.within(
        find.byKey(const ValueKey<String>('cards-10')),
      );
      expect(
        tester.widget<DropdownButtonFormField<int>>(guestCards).onChanged,
        isNull,
      );

      await table.alice.tap(table.alice.outlined('Match settings'));
      await table.alice.tap(
        table.alice.within(find.byKey(const ValueKey<String>('cards-10'))),
      );
      await table.alice.tap(table.alice.text('5').last);
      await table.alice.tap(
        table.alice.within(find.byKey(const ValueKey<String>('tokens-2'))),
      );
      await table.alice.tap(table.alice.text('0').last);
      await table.alice.tap(
        table.alice.text('30-second clip starting at 40 seconds'),
      );
      await table.alice.tap(table.alice.text('Enable power-ups'));
      await table.alice.tap(
        table.alice.within(find.byKey(const ValueKey<String>('powerups-1'))),
      );
      await table.alice.tap(table.alice.text('2').last);
      await table.alice.tap(table.alice.button('Save'));
      expect((await table.room()).rules.cardsToWin, 5);
      expect((await table.room()).rules.useMidTrack40sClip, isTrue);
      expect((await table.room()).rules.enablePowerUps, isTrue);
      expect((await table.room()).rules.startingPowerUps, 2);
      expect((await table.room()).players['alice']!.tokensCount, 0);
      expect((await table.room()).players['bob']!.tokensCount, 0);
      expect(
        table.bob.within(find.byKey(const ValueKey<String>('cards-5'))),
        findsOneWidget,
      );
      expect(
        table.bob.within(find.byKey(const ValueKey<String>('tokens-0'))),
        findsOneWidget,
      );
      final SwitchListTile guestClip = tester.widget<SwitchListTile>(
        table.bob.within(
          find.widgetWithText(
            SwitchListTile,
            '30-second clip starting at 40 seconds',
          ),
        ),
      );
      expect(guestClip.value, isTrue);
      expect(guestClip.onChanged, isNull);
      expect(
        table.bob.within(find.byKey(const ValueKey<String>('powerups-2'))),
        findsOneWidget,
      );
    });

    testWidgets('clip setting reaches the track player', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('clip-track', 2010),
        rules: const GameRulesConfig(useMidTrack40sClip: true),
      );
      await table.alice.tap(table.alice.button('Play track'));
      expect(table.alice.lastPlaybackUsesClip, isTrue);
    });

    testWidgets('disabled guessing lets a player challenge with no tokens', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('no-guess', 2010),
        aliceTokens: 0,
        bobTokens: 0,
        rules: const GameRulesConfig(
          startingTokens: 0,
          enableTitleArtistGuess: false,
          allowChallengeWithoutTokens: true,
        ),
      );
      await table.aliceListens();
      await table.alice.tapSlot(3);
      expect((await table.room()).status, GameStatus.challenging);
      expect(table.alice.text('Skip guess'), findsNothing);
      await table.bob.tapSlot(0);
      expect((await table.room()).players['bob']!.tokensCount, 0);
      expect((await table.room()).placedTokens.single.playerId, 'bob');
    });

    testWidgets('players join, pick a pack and start an active game', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.seedCatalog(_years('p', <int>[1970, 1980, 1990, 2000, 2010]));

      await table.joinAndReady();
      expect(table.alice.text('Host'), findsOneWidget);
      expect(table.bob.text('Host'), findsOneWidget);
      expect(table.bob.text('Ready players: 2/2 required'), findsOneWidget);
      expect(table.bob.text('Start game'), findsNothing);
      expect(table.alice.text('Room activity'), findsNothing);
      expect(table.alice.text('Room code'), findsOneWidget);
      expect(table.alice.isEnabled(table.alice.button('Start game')), isFalse);

      await table.alice.tap(table.alice.button('Not ready'));
      expect((await table.room()).players['alice']!.isReady, isFalse);
      await table.alice.tap(table.alice.button('Mark as ready'));
      expect((await table.room()).players['alice']!.isReady, isTrue);
      await table.alice.tap(table.alice.button('Choose track pack'));
      await table.alice.tap(table.alice.text('E2E Pack'));
      expect(table.bob.text('E2E Pack'), findsOneWidget);
      expect(table.alice.text('Change track pack'), findsOneWidget);
      expect(table.alice.isEnabled(table.alice.button('Start game')), isTrue);

      await table.alice.tap(table.alice.button('Start game'));

      for (final _Phone phone in <_Phone>[table.alice, table.bob]) {
        expect(phone.text('Schlagier - Virtual Table'), findsOneWidget);
      }
      expect(table.alice.text('Your turn'), findsOneWidget);
      expect(table.bob.text('Waiting for turn'), findsOneWidget);
      expect(
        table.bob.text('Waiting for Alice to finish turn...'),
        findsOneWidget,
      );

      final GameRoom room = await table.room();
      expect(room.status, GameStatus.playing);
      expect(room.currentTrack, isNotNull);
      expect(room.players.keys, <String>['alice', 'bob']);
      expect(room.players.values.every((p) => p.timeline.length == 1), isTrue);
      expect(room.players.values.every((p) => p.tokensCount == 2), isTrue);
    });

    testWidgets('only the active player can play and place the card', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1985),
      );

      expect(table.alice.isEnabled(table.alice.button('Play track')), isTrue);
      expect(table.bob.isEnabled(table.bob.button('Play track')), isFalse);
      // The card cannot be placed before the track has been played.
      expect(await table.alice.slotLabel(0), '+');
      expect(table.alice.isEnabled(await table.alice.slot(0)), isFalse);

      await table.aliceListens();

      expect(table.alice.isEnabled(await table.alice.slot(3)), isTrue);
      expect(table.alice.isEnabled(await table.alice.slot(0)), isTrue);
      expect(table.bob.isEnabled(await table.bob.slot(0)), isFalse);
    });
  });

  group('Timeline placement', () {
    final List<({String name, int year, int slot, bool correct})> cases = [
      (name: 'before the first card', year: 1970, slot: 0, correct: true),
      (name: 'between two cards', year: 1985, slot: 1, correct: true),
      (name: 'between the last cards', year: 1995, slot: 2, correct: true),
      (name: 'after the last card', year: 2010, slot: 3, correct: true),
      (
        name: 'same year as a neighbour (a)',
        year: 1990,
        slot: 1,
        correct: true,
      ),
      (
        name: 'same year as a neighbour (b)',
        year: 1990,
        slot: 2,
        correct: true,
      ),
      (name: 'too early for the slot', year: 1970, slot: 3, correct: false),
      (name: 'too late for the slot', year: 2010, slot: 0, correct: false),
      (name: 'wrong middle slot', year: 1985, slot: 2, correct: false),
    ];

    for (final c in cases) {
      testWidgets('${c.year} at slot ${c.slot}: ${c.name}', (
        WidgetTester tester,
      ) async {
        await setUpTable(tester);
        await table.startWith(
          aliceTimeline: aliceBase,
          bobTimeline: bobBase,
          roundTrack: _card('r', c.year),
        );

        await table.alicePlaces(c.slot);
        expect(table.alice.text('Phase: challenging'), findsOneWidget);
        expect(table.bob.text('Phase: challenging'), findsOneWidget);
        // Alice waits for Bob's answer before she may reveal.
        expect(
          table.alice.isEnabled(table.alice.button('Reveal card')),
          isFalse,
        );

        await table.bobPasses();
        expect(
          table.alice.isEnabled(table.alice.button('Reveal card')),
          isTrue,
        );
        await table.aliceReveals();

        final GameRoom room = await table.room();
        final List<int> years = room.players['alice']!.timeline
            .map((TrackCard card) => card.year)
            .toList();
        expect(room.status, GameStatus.playing);
        expect(room.currentTrack, isNull);
        expect(room.turnPlayerId, 'bob');
        expect(room.players['bob']!.timeline.length, 1);
        if (c.correct) {
          expect(years, <int>[1980, 1990, 2000, c.year]..sort());
        } else {
          expect(years, <int>[1980, 1990, 2000]);
        }
        expect(table.bob.text('Your turn'), findsOneWidget);
        expect(table.alice.text('Waiting for turn'), findsOneWidget);
      });
    }

    testWidgets('empty timeline accepts a card at the only slot', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: <TrackCard>[],
        bobTimeline: bobBase,
        roundTrack: _card('r', 1999),
      );

      await table.aliceListens();
      expect(await table.alice.slotLabel(0), '+');
      expect(
        table.alice.within(find.byKey(const ValueKey('slot-1'))),
        findsNothing,
      );
      await table.alice.tapSlot(0);
      await table.alice.tap(table.alice.outlined('Skip guess'));
      await table.bobPasses();
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.players['alice']!.timeline.map((c) => c.year), <int>[1999]);
    });
  });

  group('Challenging a placement', () {
    testWidgets('challenge slots exclude the active placement', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1985),
      );
      await table.alicePlaces(1);

      expect(await table.bob.slotLabel(0), 'Challenge here');
      expect(await table.bob.slotLabel(1), 'Placed here');
      expect(await table.bob.slotLabel(2), 'Challenge here');
      expect(await table.bob.slotLabel(3), 'Challenge here');
      expect(table.alice.text('Challenge here'), findsNothing);
      expect(table.alice.outlined('Pass'), findsNothing);
      expect(table.bob.text('Challenges placed: 0'), findsOneWidget);
    });

    testWidgets('successful challenge steals the card for Bob', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1970),
      );

      await table.alicePlaces(3); // wrong: 1970 does not belong after 2000
      await table.bob.tapSlot(0); // correct slot
      expect(table.alice.text('Challenges placed: 1'), findsOneWidget);
      expect(table.bob.text('Your tokens: 1'), findsOneWidget);
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.players['alice']!.timeline.length, 3);
      expect(room.players['bob']!.timeline.map((c) => c.year), <int>[
        1970,
        1995,
      ]);
      expect(room.players['bob']!.tokensCount, 1);
      expect(room.turnPlayerId, 'bob');
    });

    testWidgets('failed challenge costs Bob a token, Alice keeps the card', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1985),
      );

      await table.alicePlaces(1); // correct
      await table.bob.tapSlot(3); // wrong slot
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.players['alice']!.timeline.map((c) => c.year), <int>[
        1980,
        1985,
        1990,
        2000,
      ]);
      expect(room.players['bob']!.timeline.length, 1);
      expect(room.players['bob']!.tokensCount, 1);
    });

    testWidgets('challenging a wrong slot after a misplacement gains nothing', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1970),
      );

      await table.alicePlaces(3);
      await table.bob.tapSlot(2); // also wrong
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.players['alice']!.timeline.length, 3);
      expect(room.players['bob']!.timeline.length, 1);
      expect(room.players['bob']!.tokensCount, 1);
    });

    testWidgets('passing keeps tokens and cannot be repeated', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1985),
      );
      await table.alicePlaces(1);
      await table.bobPasses();

      expect(table.bob.outlined('Pass'), findsNothing);
      expect(table.bob.text('Challenge here'), findsNothing);
      await table.aliceReveals();

      expect((await table.room()).players['bob']!.tokensCount, 2);
    });

    testWidgets('a player without tokens cannot challenge', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1970),
        bobTokens: 0,
      );
      await table.alicePlaces(3);

      expect(table.bob.text('Challenge here'), findsNothing);
      expect(table.bob.text('Your tokens: 0'), findsOneWidget);
      await table.bobPasses();
      await table.aliceReveals();
      expect((await table.room()).players['alice']!.timeline.length, 3);
    });
  });

  group('Guessing the track', () {
    testWidgets('accepted guess gives the active player a bonus token', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: aliceBase,
        bobTimeline: bobBase,
        roundTrack: _card('r', 1985),
      );

      await table.aliceListens();
      await table.alice.tapSlot(1);
      final Finder fields = table.alice.within(find.byType(TextField));
      await tester.enterText(fields.at(0), 'Artist r');
      await tester.enterText(fields.at(1), 'Title r');
      await table.alice.tap(table.alice.button('Submit guess'));
      await table.bobPasses();
      await table.aliceReveals();

      expect(table.bob.text('Accept guess'), findsOneWidget);
      await table.bob.tap(table.bob.button('Accept guess'));

      final GameRoom room = await table.room();
      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.tokensCount, 3);
      expect(room.players['alice']!.timeline.length, 4);
    });
  });

  group('Win conditions', () {
    testWidgets('ninth card does not end the game', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: _years('a', nineYears.take(8).toList()),
        bobTimeline: bobBase,
        roundTrack: _card('r', 1990),
      );
      await table.alicePlaces(8);
      await table.bobPasses();
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.players['alice']!.timeline.length, 9);
      expect(room.status, GameStatus.playing);
      expect(table.alice.text('Game Summary'), findsNothing);
      expect(table.bob.text('Your turn'), findsOneWidget);
    });

    testWidgets('active player wins with the tenth card', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: _years('a', nineYears),
        bobTimeline: bobBase,
        roundTrack: _card('r', 1990),
      );
      await table.alicePlaces(9);
      await table.bobPasses();
      await table.alice.tap(table.alice.button('Reveal card'));

      final GameRoom room = await table.room();
      expect(room.status, GameStatus.gameOver);
      expect(room.expiresAt, isNotNull);
      for (final _Phone phone in <_Phone>[table.alice, table.bob]) {
        expect(phone.text('Game Summary'), findsOneWidget);
        expect(phone.text('Winner: Alice'), findsOneWidget);
        expect(phone.text('Cards on timeline: 10'), findsOneWidget);
      }
    });

    testWidgets('successful challenger wins with the tenth card', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: _years('a', <int>[1980, 1981, 1982, 1983, 1984]),
        bobTimeline: _years('b', <int>[
          1960,
          1961,
          1962,
          1963,
          1964,
          1965,
          1966,
          1967,
          1968,
        ]),
        roundTrack: _card('r', 1970),
      );
      await table.alicePlaces(5); // wrong
      await table.bob.tapSlot(0); // correct for Alice's line
      await table.alice.tap(table.alice.button('Reveal card'));

      final GameRoom room = await table.room();
      expect(room.status, GameStatus.gameOver);
      expect(room.players['bob']!.timeline.length, 10);
      expect(room.players['alice']!.timeline.length, 5);
      for (final _Phone phone in <_Phone>[table.alice, table.bob]) {
        expect(phone.text('Winner: Bob'), findsOneWidget);
      }
    });

    testWidgets('a misplaced tenth card does not win', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: _years('a', nineYears),
        bobTimeline: bobBase,
        roundTrack: _card('r', 1960),
      );
      await table.alicePlaces(9); // wrong: 1960 belongs at the start
      await table.bobPasses();
      await table.aliceReveals();

      final GameRoom room = await table.room();
      expect(room.status, GameStatus.playing);
      expect(room.players['alice']!.timeline.length, 9);
      expect(table.alice.text('Game Summary'), findsNothing);
    });

    testWidgets('summary can be closed and shows the finished board', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.startWith(
        aliceTimeline: _years('a', nineYears),
        bobTimeline: bobBase,
        roundTrack: _card('r', 1990),
      );
      await table.alicePlaces(9);
      await table.bobPasses();
      await table.alice.tap(table.alice.button('Reveal card'));
      await table.alice.tap(table.alice.button('Back to board'));

      expect(table.alice.text('Game Summary'), findsNothing);
      expect(table.alice.text('Phase: game over'), findsOneWidget);
    });
  });
}
