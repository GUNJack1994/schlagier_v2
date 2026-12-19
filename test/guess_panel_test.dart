import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

GameRoom _guessingRoom() {
  final GameRoom room = GameRoom.demo();
  room.startRound(
    const TrackCard(
      id: 'guess-track',
      year: 1985,
      title: 'A song',
      artist: 'An artist',
    ),
  );
  room.choosePlacementForActivePlayer(0);
  return room;
}

void main() {
  testWidgets('guess panel submits both fields and closes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: GameBoardScreen(
          firebaseReady: false,
          initialRoom: _guessingRoom(),
        ),
      ),
    );

    expect(find.text('Guess the title (+1 token)'), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('Title'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'An artist');
    await tester.enterText(find.byType(TextField).at(1), 'A song');
    await tester.tap(find.text('Submit guess'));
    await tester.pumpAndSettle();

    expect(find.text('Guess the title (+1 token)'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Hold for challenges'), findsOneWidget);
  });

  testWidgets('guess panel stays above the keyboard and can skip', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: GameBoardScreen(
          firebaseReady: false,
          initialRoom: _guessingRoom(),
        ),
      ),
    );

    await tester.tap(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final Finder skip = find.text('Skip guess');
    await tester.ensureVisible(skip);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(skip).dy, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
    await tester.tap(skip);
    await tester.pumpAndSettle();

    expect(find.text('Guess the title (+1 token)'), findsNothing);
    expect(find.text('Hold for challenges'), findsOneWidget);
  });
}
