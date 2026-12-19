import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/music/domain/music_parser.dart';
import 'package:schlagier/src/features/music/presentation/music_player_screen.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    super.key,
    required this.track,
    this.useMidTrack40sClip = false,
    this.clipExtraSeconds = 0,
  });

  final TrackCard track;
  final bool useMidTrack40sClip;
  final int clipExtraSeconds;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  bool isProcessing = false;

  void _showErrorSnackbar(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: const Color(0xFFD32F2F),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openPlayerFromInternalScan() async {
    if (isProcessing) {
      return;
    }

    setState(() {
      isProcessing = true;
    });

    try {
      final String payload = widget.track.effectiveQrCodeData ?? '';
      final ParsedTrack parsed = MusicParser.parse(payload);

      if (parsed.provider != MusicProvider.youtube || parsed.id.isEmpty) {
        _showErrorSnackbar(tr(context, 'Invalid track QR payload.'));
        return;
      }

      if (!mounted) {
        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (BuildContext context) => MusicPlayerScreen(
            track: parsed,
            useMidTrack40sClip: widget.useMidTrack40sClip,
            clipExtraSeconds: widget.clipExtraSeconds,
          ),
        ),
      );
    } catch (error) {
      debugPrint('Internal scan error: $error');
      if (!mounted) return;
      _showErrorSnackbar(tr(context, 'Could not open player.'));
    } finally {
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final String qrPayload = widget.track.effectiveQrCodeData ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 22,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  tr(context, 'Internal QR scan'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(context, 'Tap the QR code to open player'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 24),
                GestureDetector(
                  onTap: isProcessing ? null : _openPlayerFromInternalScan,
                  child: AnimatedOpacity(
                    opacity: isProcessing ? 0.65 : 1,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 14,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: qrPayload.isEmpty
                          ? SizedBox(
                              width: 210,
                              height: 210,
                              child: Center(
                                child: Text(
                                  tr(context, 'No QR data'),
                                  style: TextStyle(color: Colors.black54),
                                ),
                              ),
                            )
                          : QrImageView(
                              data: qrPayload,
                              version: QrVersions.auto,
                              size: 210,
                              gapless: false,
                              backgroundColor: Colors.white,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (isProcessing)
                  const CircularProgressIndicator(color: Color(0xFFFF0000)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
