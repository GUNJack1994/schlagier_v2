import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/src/features/game/presentation/match_settings_dialog.dart';
import 'package:schlagier/src/features/game/presentation/room_lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

void main() {
  for (final Locale locale in AppLocalizations.supportedLocales) {
    testWidgets(
      'landscape details hides beta power-ups in ${locale.languageCode}',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(480, 320);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final AppLocalizations strings = AppLocalizations(locale);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const GameBoardScreen(firebaseReady: false),
          ),
        );
        await tester.tap(find.text(strings.text('Details')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('details-power-ups-tab')),
          findsNothing,
        );
        expect(
          find.text(
            strings.text('Coming soon in the full version of the game.'),
          ),
          findsNWidgets(2),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('beta table hides power-up controls from existing inventories', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final GameRoom room = GameRoom.demo();
    room.rules = const GameRulesConfig(
      enablePowerUps: true,
      startingPowerUps: 0,
      useMidTrack40sClip: true,
    );
    room.startRound(
      const TrackCard(id: 'test', year: 2000, title: 'T', artist: 'A'),
    );
    room.players['alice']!.powerUps.add(PowerUpType.bis);
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen(firebaseReady: false, initialRoom: room),
      ),
    );
    expect(find.byTooltip('Power-ups'), findsNothing);
    expect(find.byIcon(Icons.bolt), findsNothing);
    expect(
      find.text('Coming soon in the full version of the game.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('details-power-ups-tab')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('beta match settings disable and clear power-ups on save', (
    WidgetTester tester,
  ) async {
    GameRulesConfig? savedRules;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => MatchSettingsDialog(
                  initialRules: const GameRulesConfig(
                    enablePowerUps: true,
                    startingPowerUps: 2,
                  ),
                  canEdit: true,
                  onSave: (GameRulesConfig rules) async {
                    savedRules = rules;
                  },
                ),
              ),
              child: const Text('Open settings'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    final Finder powerUpSwitch = find.widgetWithText(
      SwitchListTile,
      'Enable power-ups',
    );
    expect(tester.widget<SwitchListTile>(powerUpSwitch).value, isFalse);
    expect(tester.widget<SwitchListTile>(powerUpSwitch).onChanged, isNull);
    final Finder startingPowerUps = find.byKey(
      const ValueKey<String>('powerups-0'),
    );
    expect(
      tester.widget<DropdownButtonFormField<int>>(startingPowerUps).onChanged,
      isNull,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(savedRules?.enablePowerUps, isFalse);
    expect(savedRules?.startingPowerUps, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('room lobby keeps actions visible on a small phone', (
    WidgetTester tester,
  ) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: const RoomLobbyScreen(
          firebaseReady: false,
          roomCode: 'ROOM42',
          playerName: 'Alice',
        ),
      ),
    );
    expect(tester.getBottomLeft(find.text('Start game')).dy, lessThan(640));
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copied, 'ROOM42');
    expect(find.text('Room code copied.'), findsOneWidget);
  });

  testWidgets('Joining a game opens the room lobby and changes readiness', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));

    await tester.tap(find.text('PLAY ONLINE (VIRTUAL TABLE)'));
    await tester.pumpAndSettle();
    expect(find.text('Multiplayer game'), findsOneWidget);
    await tester.tap(find.text('Join game'));
    await tester.pumpAndSettle();
    expect(find.text('Join a game'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'room42');
    await tester.enterText(find.byType(TextField).at(1), 'Jan');
    expect(find.text('ROOM42'), findsOneWidget);
    await tester.tap(find.text('Join room'));
    await tester.pumpAndSettle();

    expect(find.text('Schlagier - Room lobby'), findsOneWidget);
    expect(find.text('Room code'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Host'), findsOneWidget);
    expect(find.text('Room activity'), findsNothing);
    expect(find.textContaining('Latest room event:'), findsNothing);
    expect(find.text('No track pack selected'), findsOneWidget);
    expect(find.text('Ready players: 1/2 required'), findsOneWidget);
    await tester.tap(find.text('Mark as ready'));
    await tester.pumpAndSettle();
    expect(find.text('Ready players: 2/2 required'), findsOneWidget);
    expect(find.text('Not ready'), findsOneWidget);
    await tester.tap(find.text('Not ready'));
    await tester.pumpAndSettle();
    expect(find.text('Ready players: 1/2 required'), findsOneWidget);
    expect(find.text('Start game'), findsOneWidget);
  });

  testWidgets('Hosting a game creates a room and opens its waiting lobby', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));

    await tester.tap(find.text('PLAY ONLINE (VIRTUAL TABLE)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Host game'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Alice');
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Alice',
    );
    final Finder createRoomButton = find.widgetWithText(
      FilledButton,
      'Create room',
    );
    expect(tester.widget<FilledButton>(createRoomButton).onPressed, isNotNull);
    await tester.tap(createRoomButton);
    await tester.pumpAndSettle();

    expect(find.text('Host game'), findsNothing);
    expect(find.text('Schlagier - Room lobby'), findsOneWidget);
    expect(find.text('Room code'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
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
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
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
