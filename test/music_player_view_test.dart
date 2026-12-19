import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

void main() {
  test('clip starts at 40 seconds and clamps to track duration', () {
    expect(TrackClip.forDuration(Duration.zero), isNull);
    final TrackClip clip = TrackClip.forDuration(const Duration(seconds: 201))!;
    expect(clip.start, const Duration(seconds: 40));
    expect(clip.end, const Duration(seconds: 70));
    expect(clip.clamp(Duration.zero), clip.start);
    expect(
      clip.clamp(const Duration(seconds: 55)),
      const Duration(seconds: 55),
    );
    expect(clip.clamp(const Duration(seconds: 200)), clip.end);
    final TrackClip short = TrackClip.forDuration(const Duration(seconds: 17))!;
    expect(short.start, const Duration(seconds: 16));
    expect(short.end, const Duration(seconds: 17));
    final TrackClip extended = TrackClip.forDuration(
      const Duration(seconds: 85),
      extraSeconds: 20,
    )!;
    expect(extended.end, const Duration(seconds: 85));
  });

  testWidgets('player displays position, progress and handles controls', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int play = 0;
    int rewind = 0;
    int forward = 0;
    int back = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: MusicPlayerView(
          player: const ColoredBox(
            key: ValueKey<String>('youtube-player'),
            color: Colors.black,
          ),
          rotation: const AlwaysStoppedAnimation<double>(0),
          isPlaying: true,
          position: const Duration(seconds: 18),
          duration: const Duration(seconds: 120),
          onTogglePlayPause: () => play++,
          onRewind: () => rewind++,
          onForward: () => forward++,
          onBack: () => back++,
        ),
      ),
    );
    expect(find.text('0:18'), findsOneWidget);
    expect(find.text('MYSTERY TRACK'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0.15,
    );
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.text('Hold to reveal video'), findsOneWidget);
    await tester.longPress(find.text('Hold to reveal video'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('youtube-player')),
      findsOneWidget,
    );
    await tester.longPress(
      find.byKey(const ValueKey<String>('youtube-player')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hold to reveal video'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Rewind 10s'));
    await tester.tap(find.byTooltip('Rewind 10s'));
    await tester.tap(find.byTooltip('Pause'));
    await tester.tap(find.byTooltip('Forward 10s'));
    await tester.tap(find.text('Return to timeline (choose year)'));
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    expect(<int>[play, rewind, forward, back], <int>[1, 1, 1, 2]);
  });

  testWidgets('paused player shows play and unknown duration starts at zero', (
    WidgetTester tester,
  ) async {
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
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0,
    );
  });

  testWidgets('landscape player uses two columns without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int back = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: SzlagierTheme.dark,
        home: MusicPlayerView(
          player: const ColoredBox(
            key: ValueKey<String>('youtube-player'),
            color: Colors.black,
          ),
          rotation: const AlwaysStoppedAnimation<double>(0),
          isPlaying: true,
          position: const Duration(seconds: 18),
          duration: const Duration(seconds: 120),
          onTogglePlayPause: () {},
          onRewind: () {},
          onForward: () {},
          onBack: () => back++,
        ),
      ),
    );
    final Rect video = tester.getRect(find.text('Hold to reveal video'));
    expect(
      find.byKey(const ValueKey<String>('youtube-player')),
      findsOneWidget,
    );
    final Rect title = tester.getRect(find.text('MYSTERY TRACK'));
    expect(video.right, lessThan(title.left));
    expect(video.center.dx, lessThan(800 * 0.4));
    final Rect cta = tester.getRect(
      find.text('Return to timeline (choose year)'),
    );
    expect(cta.bottom, lessThanOrEqualTo(360));
    expect(tester.getRect(find.byTooltip('Pause')).bottom, lessThan(cta.top));
    await tester.tap(find.text('Return to timeline (choose year)'));
    expect(back, 1);
    expect(tester.takeException(), isNull);
  });
}
