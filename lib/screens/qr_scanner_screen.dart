import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/music/domain/music_parser.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';

final RegExp _videoIdPattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');
const Set<String> _youtubeHosts = <String>{
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
  'youtu.be',
};

String? extractValidYouTubeId(String rawValue) {
  if (rawValue.contains(RegExp(r'[\s\x00-\x1f\x7f]'))) return null;
  final Uri? uri = Uri.tryParse(rawValue);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !_youtubeHosts.contains(uri.host.toLowerCase()) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }

  try {
    final List<String> segments = uri.pathSegments;
    String? id;
    if (uri.host.toLowerCase() == 'youtu.be') {
      if (segments.length == 1) id = segments.single;
    } else if (segments.length == 2 &&
        (segments.first == 'shorts' || segments.first == 'embed')) {
      id = segments[1];
    } else {
      final List<String>? values = uri.queryParametersAll['v'];
      if (values?.length == 1) id = values!.single;
    }
    return id != null && _videoIdPattern.hasMatch(id) ? id : null;
  } on FormatException {
    return null;
  }
}

typedef ScannerViewBuilder =
    Widget Function(
      BuildContext context,
      MobileScannerController controller,
      void Function(BarcodeCapture capture) onDetect,
    );

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    super.key,
    this.scannerController,
    this.scannerViewBuilder,
    this.playerBuilder,
  });

  @visibleForTesting
  final MobileScannerController? scannerController;
  @visibleForTesting
  final ScannerViewBuilder? scannerViewBuilder;
  @visibleForTesting
  final Widget Function(ParsedTrack track)? playerBuilder;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final MobileScannerController _controller;
  late final AnimationController _scanAnimation;
  Timer? _debounce;
  bool _isProcessing = false;
  bool _openingPlayer = false;
  bool _appIsActive = true;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.scannerController ??
        MobileScannerController(
          formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
        );
    _scanAnimation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appIsActive = state == AppLifecycleState.resumed;
    if (!_controller.value.hasCameraPermission) return;
    if (state == AppLifecycleState.inactive) {
      unawaited(_stopCamera());
    } else if (_appIsActive && !_openingPlayer) {
      unawaited(_startCamera());
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
          content: Row(
            children: <Widget>[
              const Icon(Icons.warning_amber_rounded, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
  }

  Future<void> _startCamera() async {
    try {
      await _controller.start();
    } on Exception catch (error) {
      if (!mounted) return;
      _showError(
        tr(
          context,
          'Could not start camera: {error}',
          args: <String, Object?>{'error': error},
        ),
      );
    }
  }

  Future<bool> _stopCamera() async {
    try {
      await _controller.stop();
      return true;
    } on Exception catch (error) {
      if (!mounted) return false;
      _showError(
        tr(
          context,
          'Could not stop camera: {error}',
          args: <String, Object?>{'error': error},
        ),
      );
      return false;
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } on Exception catch (error) {
      if (!mounted) return;
      _showError(
        tr(
          context,
          'Could not toggle flashlight: {error}',
          args: <String, Object?>{'error': error},
        ),
      );
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing || capture.barcodes.isEmpty) return;
    _isProcessing = true;
    final String? id = extractValidYouTubeId(
      capture.barcodes.first.rawValue ?? '',
    );
    if (id == null) {
      _showError(
        tr(
          context,
          'Invalid QR code! Scan an original card with a YouTube track.',
        ),
      );
      _debounce = Timer(const Duration(seconds: 2), () {
        _isProcessing = false;
      });
      return;
    }
    _openingPlayer = true;
    unawaited(_openPlayer(id));
  }

  Future<void> _openPlayer(String id) async {
    if (!await _stopCamera()) {
      _isProcessing = false;
      _openingPlayer = false;
      return;
    }
    if (!mounted) return;
    final ParsedTrack track = ParsedTrack(
      id: id,
      title: 'QR track ($id)',
      provider: MusicProvider.youtube,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            widget.playerBuilder?.call(track) ??
            MusicPlayerScreen(track: track, isLocalGame: true),
      ),
    );
    if (!mounted) return;
    _isProcessing = false;
    _openingPlayer = false;
    if (_appIsActive) await _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _scanAnimation.dispose();
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0E17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E17),
        title: Text(tr(context, 'ZESKANUJ KARTĘ 🎵')),
        actions: <Widget>[
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (context, state, _) => IconButton(
              tooltip: tr(context, 'Toggle flashlight'),
              onPressed:
                  state.isRunning && state.torchState != TorchState.unavailable
                  ? _toggleTorch
                  : null,
              icon: Icon(
                state.torchState == TorchState.on
                    ? Icons.flash_on
                    : Icons.flash_off,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double size = math
                .min(
                  250.0,
                  math.min(
                    constraints.maxWidth - 32,
                    constraints.maxHeight - 100,
                  ),
                )
                .clamp(0.0, 250.0);
            final Widget scanner =
                widget.scannerViewBuilder?.call(
                  context,
                  _controller,
                  _onDetect,
                ) ??
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  onDetectError: (error, stackTrace) {
                    debugPrint('Błąd skanowania: $error\n$stackTrace');
                    _showError(
                      tr(
                        context,
                        'Could not read QR code: {error}',
                        args: <String, Object?>{'error': error},
                      ),
                    );
                  },
                );
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                scanner,
                IgnorePointer(
                  child: CustomPaint(painter: _ScannerMaskPainter(size)),
                ),
                Center(
                  child: IgnorePointer(
                    child: Container(
                      width: size,
                      height: size,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0xFFA855F7),
                          width: 3,
                        ),
                      ),
                      child: AnimatedBuilder(
                        animation: _scanAnimation,
                        builder: (context, _) => Align(
                          alignment: Alignment(0, _scanAnimation.value * 2 - 1),
                          child: Container(
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  Colors.transparent,
                                  Color(0xFFA855F7),
                                  Color(0xFFEC4899),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: (constraints.maxHeight + size) / 2 + 20,
                  left: 20,
                  right: 20,
                  child: Text(
                    tr(context, 'Point the camera at the QR code on a card'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
                ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _controller,
                  builder: (context, state, _) {
                    if (state.error == null) return const SizedBox.shrink();
                    return ColoredBox(
                      color: const Color(0xFF0B0E17),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                tr(
                                  context,
                                  'Could not start camera. Check camera permissions.\n{error}',
                                  args: <String, Object?>{
                                    'error': state.error!,
                                  },
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: _startCamera,
                                child: Text(tr(context, 'Try again')),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ScannerMaskPainter extends CustomPainter {
  const _ScannerMaskPainter(this.size);

  final double size;

  @override
  void paint(Canvas canvas, Size canvasSize) {
    final Rect hole = Rect.fromCenter(
      center: canvasSize.center(Offset.zero),
      width: size,
      height: size,
    );
    final Path mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & canvasSize)
      ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(24)));
    canvas.drawPath(mask, Paint()..color = const Color(0xB30B0E17));
    canvas.drawRRect(
      RRect.fromRectAndRadius(hole.deflate(1.5), const Radius.circular(24)),
      Paint()
        ..color = const Color(0xFFA855F7).withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  @override
  bool shouldRepaint(_ScannerMaskPainter oldDelegate) =>
      oldDelegate.size != size;
}
