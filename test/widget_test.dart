import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/src/features/game/presentation/power_up_presentation.dart';
import 'package:schlagier/src/features/game/presentation/room_lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

void main() {
  for (final Locale locale in AppLocalizations.supportedLocales) {
    testWidgets(
      'landscape details list localizes power-ups in ${locale.languageCode}',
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
        await tester.tap(
          find.byKey(const ValueKey<String>('details-power-ups-tab')),
        );
        await tester.pumpAndSettle();
        for (final PowerUpType type in PowerUpType.values) {
          final Finder row = find.byKey(
            ValueKey<String>('details-${type.name}'),
          );
          expect(row, findsOneWidget);
          expect(
            find.descendant(of: row, matching: find.byIcon(type.icon)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: row,
              matching: find.text(strings.text(type.nameKey)),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: row,
              matching: find.text(strings.text(type.rulesKey)),
            ),
            findsOneWidget,
          );
        }
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('details-duet')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('details-overview-tab')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('details-duet')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final Locale locale in AppLocalizations.supportedLocales) {
    testWidgets('shop previews fit in landscape in ${locale.languageCode}', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(480, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final GameRoom room = GameRoom.demo();
      room.rules = const GameRulesConfig(
        enablePowerUps: true,
        startingPowerUps: 0,
      );
      room.startRound(
        const TrackCard(id: 'test', year: 2000, title: 'T', artist: 'A'),
      );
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
          home: GameBoardScreen(firebaseReady: false, initialRoom: room),
        ),
      );
      final Finder panelButton = find.text(
        strings.text(
          'Power-ups ({count})',
          args: <String, Object?>{'count': 0},
        ),
      );
      await tester.ensureVisible(panelButton);
      await tester.tap(panelButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.text('Possible power-ups')));
      await tester.pumpAndSettle();
      for (final PowerUpType type in PowerUpType.values) {
        final Finder row = find.byKey(ValueKey<String>('shop-${type.name}'));
        await tester.ensureVisible(row);
        await tester.tap(
          find.descendant(of: row, matching: find.byIcon(Icons.info_outline)),
        );
        await tester.pumpAndSettle();
        final Finder info = find.byKey(const ValueKey<String>('power-up-info'));
        expect(
          find.descendant(
            of: info,
            matching: find.text(strings.text(type.rulesKey)),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(of: info, matching: find.text(strings.text('Close'))),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('inventory previews support info, long press and eligible use', (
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
    room.players['alice']!.powerUps.addAll(<PowerUpType>[
      PowerUpType.bis,
      PowerUpType.micSteal,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen(firebaseReady: false, initialRoom: room),
      ),
    );
    await tester.ensureVisible(find.text('Power-ups (2)'));
    await tester.tap(find.text('Power-ups (2)'));
    await tester.pumpAndSettle();
    final Finder first = find.byKey(const ValueKey<String>('owned-power-up-0'));
    await tester.ensureVisible(first);
    await tester.tap(
      find.descendant(of: first, matching: find.byIcon(Icons.info_outline)),
    );
    await tester.pumpAndSettle();
    Finder info = find.byKey(const ValueKey<String>('power-up-info'));
    expect(
      find.descendant(
        of: info,
        matching: find.byIcon(Icons.replay_circle_filled),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: info,
        matching: find.text(
          const AppLocalizations(Locale('en')).text(PowerUpType.bis.rulesKey),
        ),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: info,
              matching: find.widgetWithText(FilledButton, 'Use'),
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.descendant(of: info, matching: find.text('Close')));
    await tester.pumpAndSettle();

    final Finder second = find.byKey(
      const ValueKey<String>('owned-power-up-1'),
    );
    await tester.ensureVisible(second);
    await tester.longPress(second);
    await tester.pumpAndSettle();
    info = find.byKey(const ValueKey<String>('power-up-info'));
    expect(
      find.descendant(of: info, matching: find.byIcon(Icons.mic)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: info,
              matching: find.widgetWithText(FilledButton, 'Use'),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.descendant(of: info, matching: find.text('Close')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(first);
    await tester.longPress(first);
    await tester.pumpAndSettle();
    info = find.byKey(const ValueKey<String>('power-up-info'));
    await tester.tap(
      find.descendant(
        of: info,
        matching: find.widgetWithText(FilledButton, 'Use'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('power-up-info')), findsNothing);
    expect(find.text('Power-ups (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shop catalog previews every possible random power-up', (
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
    );
    room.startRound(
      const TrackCard(id: 'test', year: 2000, title: 'T', artist: 'A'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen(firebaseReady: false, initialRoom: room),
      ),
    );
    await tester.ensureVisible(find.text('Power-ups (0)'));
    await tester.tap(find.text('Power-ups (0)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Possible power-ups'));
    await tester.pumpAndSettle();
    for (final PowerUpType type in PowerUpType.values) {
      final Finder row = find.byKey(ValueKey<String>('shop-${type.name}'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byIcon(type.icon)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byIcon(Icons.info_outline)),
        findsOneWidget,
      );
    }
    final Finder row = find.byKey(const ValueKey<String>('shop-duet'));
    await tester.ensureVisible(row);
    await tester.longPress(row);
    await tester.pumpAndSettle();
    final Finder info = find.byKey(const ValueKey<String>('power-up-info'));
    expect(
      find.descendant(of: info, matching: find.byIcon(Icons.group)),
      findsOneWidget,
    );
    expect(find.descendant(of: info, matching: find.text('Use')), findsNothing);
    await tester.tap(find.descendant(of: info, matching: find.text('Close')));
    await tester.pumpAndSettle();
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
