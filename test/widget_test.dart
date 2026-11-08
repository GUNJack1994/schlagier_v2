import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:schlagier/main.dart';

void main() {
  testWidgets('Lobby opens room lobby and starts board flow', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));

    expect(find.text('Schlagier - Join Table'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'Jan');
    await tester.tap(find.text('Enter table'));
    await tester.pumpAndSettle();

    expect(find.text('Schlagier - Room Lobby'), findsOneWidget);
    expect(find.textContaining('Waiting players:'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Host'), findsOneWidget);
    expect(find.text('Room activity'), findsOneWidget);
    expect(find.textContaining('Latest room event:'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start game'));
    await tester.pumpAndSettle();

    expect(find.text('Schlagier - Virtual Table'), findsOneWidget);
    expect(find.text('Reveal card'), findsOneWidget);
    expect(find.textContaining('Active timeline:'), findsOneWidget);
    expect(find.textContaining('Your tokens:'), findsOneWidget);
    expect(find.text('Match activity'), findsOneWidget);
    expect(find.text('Listen to the track first'), findsOneWidget);
    expect(
      find.text('Hidden track is loaded and ready for this round.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Play track'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('+').first);
    await tester.tap(find.text('+').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reveal card'));
    await tester.tap(find.text('Reveal card'));
    await tester.pumpAndSettle();

    expect(find.text('Round result'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Leave table'));
    await tester.tap(find.text('Leave table'));
    await tester.pumpAndSettle();
    expect(find.text('Leave table?'), findsOneWidget);
    await tester.tap(find.text('Leave table').last);
    await tester.pumpAndSettle();

    expect(find.text('Schlagier - Join Table'), findsOneWidget);
  });

  testWidgets('Board shows waiting panel until enough players are ready', (
    WidgetTester tester,
  ) async {
    final GameRoom waitingRoom = GameRoom(
      roomCode: 'WAIT42',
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

    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen(
          firebaseReady: false,
          roomCode: 'WAIT42',
          playerName: 'Alice',
          initialRoom: waitingRoom,
        ),
      ),
    );

    expect(find.text('Waiting for players'), findsOneWidget);
    expect(find.textContaining('Players joined: 1'), findsOneWidget);
    expect(find.text('Match activity'), findsOneWidget);
  });

  testWidgets('Guess review shows the proposal after the card is revealed', (
    WidgetTester tester,
  ) async {
    final GameRoom reviewRoom = GameRoom.demo();
    reviewRoom.startRound(
      const TrackCard(
        id: 'review-track',
        year: 1984,
        title: 'Hidden Original Title',
        artist: 'Hidden Original Artist',
      ),
    );
    reviewRoom.choosePlacementForActivePlayer(1);
    reviewRoom.submitGuess(title: 'Player Proposal', artist: 'Player Artist');
    reviewRoom.passChallenge(playerId: 'bob');
    reviewRoom.revealRound();

    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen(
          firebaseReady: false,
          roomCode: 'REVIEW42',
          playerName: 'Alice',
          initialRoom: reviewRoom,
        ),
      ),
    );

    expect(find.text('Alice submitted this guess:'), findsOneWidget);
    expect(find.text('Title: Player Proposal'), findsOneWidget);
    expect(find.text('Artist: Player Artist'), findsOneWidget);
    expect(find.text('Correct title: Hidden Original Title'), findsOneWidget);
    expect(find.text('Correct artist: Hidden Original Artist'), findsOneWidget);
  });
}
