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
  _Phone(this.tester, this.uid, this.name, this.db)
    : key = GlobalKey(debugLabel: uid);

  final WidgetTester tester;
  final String uid;
  final String name;
  final FakeFirebaseFirestore db;
  final GlobalKey key;

  Widget build() {
    final MockFirebaseAuth auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: uid),
    );
    return SizedBox(
      width: 450,
      height: 1800,
      child: AppServices(
        roomServiceFactory: () =>
            FirestoreRoomService(firestore: db, auth: auth),
        catalogServiceFactory: () => MusicCatalogService(firestore: db),
        trackPlayerBuilder: (_) => const _FakePlayer(),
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
    final Finder fields = within(find.byType(TextField));
    await tester.enterText(fields.at(0), roomCode);
    await tester.enterText(fields.at(1), nickname);
    await tap(button('Enter table'));
  }

  Future<void> dismissRoundResult() async {
    if (text('Round result').evaluate().isNotEmpty) {
      await tap(button('Continue'));
    }
  }
}

class _Table {
  _Table(this.tester, this.db)
    : alice = _Phone(tester, 'alice', 'Alice', db),
      bob = _Phone(tester, 'bob', 'Bob', db);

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
    await alice.tap(alice.within(find.byType(Switch)));
    await bob.tap(bob.within(find.byType(Switch)));
  }

  /// Seeds timelines, makes [roundTrack] the only unused card in the pack and
  /// starts the game from Alice's lobby, which opens the board on both phones.
  Future<void> startWith({
    required List<TrackCard> aliceTimeline,
    required List<TrackCard> bobTimeline,
    required TrackCard roundTrack,
    int aliceTokens = 2,
    int bobTokens = 2,
  }) async {
    await seedCatalog(<TrackCard>[
      ...aliceTimeline,
      ...bobTimeline,
      roundTrack,
    ]);
    await joinAndReady();
    await writeRoom((GameRoom room) {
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

  Future<void> setUpTable(WidgetTester tester) async {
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
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = FakeFirebaseFirestore();
    table = _Table(tester, db);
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
    testWidgets('players join, pick a pack and start an active game', (
      WidgetTester tester,
    ) async {
      await setUpTable(tester);
      await table.seedCatalog(_years('p', <int>[1970, 1980, 1990, 2000, 2010]));

      await table.joinAndReady();
      expect(table.alice.text('Host: Alice'), findsOneWidget);
      expect(table.bob.text('Host: Alice'), findsOneWidget);
      expect(table.bob.text('Ready players: 2'), findsOneWidget);
      expect(table.bob.text('Only host can start'), findsOneWidget);
      expect(table.alice.isEnabled(table.alice.button('Start game')), isFalse);

      await table.alice.tap(table.alice.button('Choose track pack'));
      await table.alice.tap(table.alice.text('E2E Pack'));
      expect(table.bob.text('Track pack: E2E Pack'), findsOneWidget);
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
      expect(table.alice.text('Phase: gameOver'), findsOneWidget);
    });
  });
}
