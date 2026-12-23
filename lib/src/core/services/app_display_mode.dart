import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppDisplayMode {
  AppDisplayMode._();

  static Future<void> apply() async {
    await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await const MethodChannel(
        'schlagier/fullscreen',
      ).invokeMethod<void>('hideSystemBars');
    }
  }
}
