import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:schlagier/screens/qr_scanner_screen.dart';
import 'package:schlagier/src/features/music/domain/music_parser.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';

class _ScannerController extends MobileScannerController {
  int stops = 0;
  int starts = 0;
  int torchToggles = 0;

  @override
  Future<void> toggleTorch() async {
    torchToggles++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    starts++;
  }
}

void main() {
  group('extractValidYouTubeId', () {
    test('accepts supported hosts and URL formats', () {
      for (final String url in <String>[
        'https://youtube.com/watch?v=abcdefghI_1',
        'http://www.youtube.com/watch?x=1&v=abcdefghI_1',
        'https://m.youtube.com/shorts/abcdefghI_1',
        'https://music.youtube.com/embed/abcdefghI_1',
        'https://youtu.be/abcdefghI_1?t=42',
        'https://youtube.com/?v=abcdefghI_1',
        'https://youtube.com/other?v=abcdefghI_1',
        'HTTPS://YOUTUBE.COM/watch?v=abcdefghI_1',
      ]) {
        expect(extractValidYouTubeId(url), 'abcdefghI_1', reason: url);
      }
    });

    test('rejects invalid URLs, spoofed hosts and malformed IDs', () {
      for (final String url in <String>[
        '',
        'abcdefghI_1',
        'youtube.com/watch?v=abcdefghI_1',
        'javascript://youtube.com/watch?v=abcdefghI_1',
        'https://youtube.com.evil.example/watch?v=abcdefghI_1',
        'https://evil.example/youtube.com/watch?v=abcdefghI_1',
        'https://youtube.com@evil.example/watch?v=abcdefghI_1',
        'https://evil.example@youtube.com/watch?v=abcdefghI_1',
        'https://youtube.com:444/watch?v=abcdefghI_1',
        'https://youtu.be/abcdefghI_1/extra',
        'https://youtube.com/watch?v=abcdefghI_1&v=abcdefghI_1',
        'https://youtube.com/watch?v=short',
        'https://youtube.com/shorts/abcdefghI_!',
        'https://youtube.com/embed/abcdefghI_12',
        'https://youtube.com/watch?v=abcdefghI_1\n',
        'https://youtube.com/watch?v=%ZZ',
      ]) {
        expect(extractValidYouTubeId(url), isNull, reason: url);
      }
    });
  });

  testWidgets('debounces invalid scans and resumes after one player route', (
    tester,
  ) async {
    final controller = _ScannerController();
    late void Function(BarcodeCapture) detect;
    ParsedTrack? openedTrack;
    int playerBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: QrScannerScreen(
          scannerController: controller,
          scannerViewBuilder: (context, controller, onDetect) {
            detect = onDetect;
            return const ColoredBox(color: Colors.black);
          },
          playerBuilder: (track) {
            openedTrack = track;
            playerBuilds++;
            return Scaffold(
              body: TextButton(
                onPressed: () =>
                    Navigator.of(tester.element(find.text('back'))).pop(),
                child: const Text('back'),
              ),
            );
          },
        ),
      ),
    );

    const invalid = BarcodeCapture(
      barcodes: <Barcode>[Barcode(rawValue: 'bad')],
    );
    const valid = BarcodeCapture(
      barcodes: <Barcode>[Barcode(rawValue: 'https://youtu.be/abcdefghI_1')],
    );
    detect(invalid);
    detect(valid);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(find.textContaining('Invalid QR code!'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
      const Color(0xFFEF4444),
    );
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(controller.stops, 0);
    detect(valid);
    await tester.pump(const Duration(milliseconds: 1));
    detect(valid);
    detect(valid);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.stops, 1);
    expect(playerBuilds, 1);
    expect(openedTrack?.id, 'abcdefghI_1');
    expect(openedTrack?.provider, MusicProvider.youtube);
    await tester.tap(find.text('back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.starts, 1);
    expect(find.text('SCAN A CARD 🎵'), findsOneWidget);
    detect(valid);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.stops, 2);
    expect(playerBuilds, 2);
  });

  testWidgets('camera lifecycle and torch are managed around the player', (
    tester,
  ) async {
    final controller = _ScannerController();
    controller.value = controller.value.copyWith(
      isInitialized: true,
      isRunning: true,
      torchState: TorchState.off,
    );
    late void Function(BarcodeCapture) detect;
    await tester.pumpWidget(
      MaterialApp(
        home: QrScannerScreen(
          scannerController: controller,
          scannerViewBuilder: (context, controller, onDetect) {
            detect = onDetect;
            return const SizedBox();
          },
          playerBuilder: (_) => const Scaffold(body: Text('player')),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Toggle flashlight'));
    expect(controller.torchToggles, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(controller.stops, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(controller.starts, 1);
    detect(
      const BarcodeCapture(
        barcodes: <Barcode>[Barcode(rawValue: 'https://youtu.be/abcdefghI_1')],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('player'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(controller.starts, 1);
  });

  testWidgets('camera errors remain visible and can be retried', (
    tester,
  ) async {
    final controller = _ScannerController();
    controller.value = controller.value.copyWith(
      isInitialized: true,
      error: const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: QrScannerScreen(
          scannerController: controller,
          scannerViewBuilder: (_, _, _) => const SizedBox(),
        ),
      ),
    );
    expect(find.textContaining('Check camera permissions'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(controller.starts, 1);
  });

  testWidgets('player view supports a local back label', (tester) async {
    int backs = 0;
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
          onBack: () => backs++,
          backLabel: 'SKANUJ NASTĘPNĄ KARTĘ',
        ),
      ),
    );
    await tester.tap(find.text('SKANUJ NASTĘPNĄ KARTĘ'));
    expect(backs, 1);
  });
}
