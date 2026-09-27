import 'package:flutter/material.dart';
import 'package:schlagier/src/game_models.dart';
import 'package:schlagier/src/qr_scanner_screen.dart';

class TrackPlayerScreen extends StatelessWidget {
  const TrackPlayerScreen({super.key, required this.track});

  final TrackCard track;

  @override
  Widget build(BuildContext context) {
    return QrScannerScreen(track: track);
  }
}
