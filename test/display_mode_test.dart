import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart' as app;
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/game/presentation/game_board_screen.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('startup and resume apply landscape and immersive mode', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final List<MethodCall> calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations' ||
          call.method == 'SystemChrome.setEnabledSystemUIMode') {
        calls.add(call);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('schlagier/fullscreen'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(
        const MethodChannel('schlagier/fullscreen'),
        null,
      );
    });

    void expectDisplayMode() {
      expect(calls.map((call) => call.method), <String>[
        'SystemChrome.setPreferredOrientations',
        'SystemChrome.setEnabledSystemUIMode',
        'hideSystemBars',
      ]);
      expect(calls[0].arguments, <String>[
        'DeviceOrientation.landscapeLeft',
        'DeviceOrientation.landscapeRight',
      ]);
      expect(calls[1].arguments, 'SystemUiMode.immersiveSticky');
    }

    await tester.runAsync(app.main);
    await tester.pump();
    expectDisplayMode();
    calls.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(calls, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expectDisplayMode();

    await tester.pumpWidget(const SizedBox());
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('opening and closing game board does not change orientation', (
    WidgetTester tester,
  ) async {
    final List<MethodCall> calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      const MaterialApp(home: GameBoardScreen(firebaseReady: false)),
    );
    await tester.pumpWidget(const SizedBox());
    expect(
      calls.where(
        (call) => call.method == 'SystemChrome.setPreferredOrientations',
      ),
      isEmpty,
    );
  });

  testWidgets('summary and player respect landscape side cutouts', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 60, right: 60);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    await tester.pumpWidget(
      MaterialApp(home: GameSummaryScreen(room: GameRoom.demo())),
    );
    expect(tester.getTopLeft(find.text('All timelines')).dx, greaterThan(60));
    expect(tester.getTopRight(find.text('Back to board')).dx, lessThan(740));

    await tester.pumpWidget(
      MaterialApp(
        home: MusicPlayerView(
          player: const SizedBox(),
          rotation: const AlwaysStoppedAnimation<double>(0),
          isPlaying: false,
          position: Duration.zero,
          duration: Duration.zero,
          onTogglePlayPause: () {},
          onRewind: () {},
          onForward: () {},
          onBack: () {},
        ),
      ),
    );
    final Rect back = tester.getRect(
      find.text('Return to timeline (choose year)'),
    );
    expect(back.left, greaterThanOrEqualTo(60));
    expect(back.right, lessThanOrEqualTo(740));
    expect(tester.takeException(), isNull);
  });
}
