import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:schlagier/src/core/config/firebase_bootstrap.dart';
import 'package:schlagier/src/core/services/app_display_mode.dart';
import 'package:schlagier/l10n/app_locale_controller.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/screens/main_menu_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

export 'src/features/game/presentation/game_board_screen.dart';
export 'src/features/game/domain/game_models.dart';
export 'src/features/lobby/presentation/lobby_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDisplayMode.apply();
  final AppLocaleController localeController = await AppLocaleController.load();
  final bool firebaseReady = await FirebaseBootstrap.tryInitialize();
  runApp(
    MyApp(firebaseReady: firebaseReady, localeController: localeController),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.firebaseReady,
    this.localeController,
  });

  final bool firebaseReady;
  final AppLocaleController? localeController;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final AppLocaleController _localeController;
  late final bool _ownsLocaleController;

  @override
  void initState() {
    super.initState();
    _ownsLocaleController = widget.localeController == null;
    _localeController =
        widget.localeController ??
        AppLocaleController(initialLocale: const Locale('en'));
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(AppDisplayMode.apply());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsLocaleController) _localeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: _localeController.localeListenable,
      builder: (BuildContext context, Locale locale, Widget? child) {
        return MaterialApp(
          title: 'Schlagier',
          debugShowCheckedModeBanner: false,
          theme: SzlagierTheme.dark,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (BuildContext context, Widget? child) => AppLocaleScope(
            controller: _localeController,
            child: child!,
          ),
          home: MainMenuScreen(firebaseReady: widget.firebaseReady),
        );
      },
    );
  }
}
