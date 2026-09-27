import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:schlagier/firebase_options.dart';

/// Run with `--dart-define=USE_FIREBASE_EMULATOR=true` to connect to a local
/// Firebase Emulator Suite (`firebase emulators:start`) instead of production.
const bool useFirebaseEmulator = bool.fromEnvironment(
  'USE_FIREBASE_EMULATOR',
);

class FirebaseBootstrap {
  static Future<bool> tryInitialize() async {
    try {
      // Hot restart keeps the native FirebaseApp alive; re-initializing (and
      // re-initializing would throw duplicate-app/already-used. Emulator
      // configuration still needs to be applied after a Dart hot restart.
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      if (useFirebaseEmulator) {
        _connectToEmulators();
        await _discardStaleAuthSession();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _discardStaleAuthSession() async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    try {
      await user.getIdToken(true);
    } on FirebaseException {
      await FirebaseAuth.instance.signOut();
    }
  }

  static void _connectToEmulators() {
    // Android emulators reach the host machine's loopback via 10.0.2.2.
    final String host = !kIsWeb && Platform.isAndroid
        ? '10.0.2.2'
        : 'localhost';
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseAuth.instance.useAuthEmulator(host, 9099);
  }
}
