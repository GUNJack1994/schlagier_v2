import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/src/features/game/presentation/room_lobby_screen.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

void main() {
  void landscape(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('join game form is two columns in landscape', (tester) async {
    landscape(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: const LobbyScreen(firebaseReady: false),
      ),
    );
    final Rect code = tester.getRect(find.text('Room code'));
    final Rect nick = tester.getRect(find.text('Nickname'));
    expect(nick.left, greaterThan(code.right));
    expect(tester.getRect(find.text('Join room')).bottom, lessThan(360));
    expect(tester.takeException(), isNull);
  });

  testWidgets('room lobby fits landscape with side-by-side sections', (
    tester,
  ) async {
    landscape(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: const RoomLobbyScreen(
          firebaseReady: false,
          roomCode: 'ABCD12',
          playerName: 'Alice',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Rect pack = tester.getRect(find.text('Track pack'));
    final Rect players = tester.getRect(find.text('Players'));
    expect(players.left, greaterThan(pack.right));
    expect(tester.getRect(find.text('Start game')).bottom, lessThan(360));
    expect(tester.takeException(), isNull);
  });

  testWidgets('host can open match settings in landscape', (tester) async {
    landscape(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: const RoomLobbyScreen(
          firebaseReady: false,
          roomCode: 'ABCD12',
          playerName: 'Alice',
        ),
      ),
    );
    await tester.tap(find.text('Match settings'));
    await tester.pumpAndSettle();
    expect(find.text('Cards to win'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
