import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

GameRoom _challengingRoom({required int slot, bool guess = false}) {
  final GameRoom room = GameRoom.demo();
  room.startRound(
    const TrackCard(
      id: 'revealed-track',
      year: 1985,
      title: 'The real title',
      artist: 'The real artist',
    ),
  );
  room.choosePlacementForActivePlayer(slot);
  if (guess) {
    room.submitGuess(title: 'My title', artist: 'My artist');
  } else {
    room.skipGuess();
  }
  room.passChallenge(playerId: 'bob');
  return room;
}

void main() {
  for (final bool correct in <bool>[true, false]) {
    testWidgets(
      'round result shows ${correct ? 'correct' : 'incorrect'} placement',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: SzlagierTheme.dark,
            home: GameBoardScreen(
              firebaseReady: false,
              initialRoom: _challengingRoom(slot: correct ? 0 : 1, guess: true),
            ),
          ),
        );
        final Finder reveal = find.text('Reveal card');
        await tester.ensureVisible(reveal);
        await tester.tap(reveal);
        await tester.pumpAndSettle();

        final Finder dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        Finder inside(String text) =>
            find.descendant(of: dialog, matching: find.text(text));
        expect(
          inside(correct ? 'Placed correctly' : 'Placement was incorrect'),
          findsOneWidget,
        );
        expect(inside('1985'), findsOneWidget);
        expect(inside('The real title'), findsOneWidget);
        expect(inside('The real artist'), findsOneWidget);
        expect(inside('Title: My title'), findsOneWidget);
        expect(inside('Artist: My artist'), findsOneWidget);
        expect(inside('Correct title: The real title'), findsOneWidget);
        expect(inside('Correct artist: The real artist'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(inside('Continue'));
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.text('Alice submitted this guess:'), findsOneWidget);
      },
    );
  }

  testWidgets('round result dialog is horizontal in landscape', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: GameBoardScreen(
          firebaseReady: false,
          initialRoom: _challengingRoom(slot: 0, guess: true),
        ),
      ),
    );
    final Finder reveal = find.text('Reveal card');
    await tester.ensureVisible(reveal);
    await tester.tap(reveal);
    await tester.pumpAndSettle();

    final Finder dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    final Rect box = tester.getRect(dialog);
    expect(box.width, greaterThan(800 * 0.8));
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(800));
    expect(box.top, greaterThanOrEqualTo(0));
    expect(box.bottom, lessThanOrEqualTo(360));
    final Rect button = tester.getRect(find.text('Continue'));
    expect(button.right, greaterThan(box.center.dx + box.width / 4));
    expect(tester.takeException(), isNull);
  });
}
