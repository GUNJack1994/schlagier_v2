import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:schlagier/l10n/app_localizations.dart';

class AppLocaleController extends ChangeNotifier {
  AppLocaleController({required Locale initialLocale})
    : _locale = ValueNotifier<Locale>(initialLocale);

  AppLocaleController._({
    required Locale initialLocale,
    required this._preferences,
  }) : _locale = ValueNotifier<Locale>(initialLocale);

  static const String _preferenceKey = 'languageCode';

  final ValueNotifier<Locale> _locale;
  SharedPreferences? _preferences;

  ValueListenable<Locale> get localeListenable => _locale;
  Locale get locale => _locale.value;

  static Future<AppLocaleController> load() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final String? savedCode = preferences.getString(_preferenceKey);
    final List<String> supportedCodes = AppLocalizations.supportedLocales
        .map((Locale locale) => locale.languageCode)
        .toList(growable: false);
    final String systemCode =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final String selectedCode = supportedCodes.contains(savedCode)
        ? savedCode!
        : supportedCodes.contains(systemCode)
        ? systemCode
        : 'en';
    return AppLocaleController._(
      initialLocale: Locale(selectedCode),
      preferences: preferences,
    );
  }

  Future<void> setLocale(Locale locale) async {
    if (!AppLocalizations.supportedLocales.any(
      (Locale supported) => supported.languageCode == locale.languageCode,
    )) {
      throw ArgumentError.value(locale, 'locale', 'Unsupported language');
    }

    final SharedPreferences preferences =
        _preferences ?? await SharedPreferences.getInstance();
    _preferences = preferences;
    await preferences.setString(_preferenceKey, locale.languageCode);
    _locale.value = Locale(locale.languageCode);
    notifyListeners();
  }

  @override
  void dispose() {
    _locale.dispose();
    super.dispose();
  }
}

class AppLocaleScope extends InheritedWidget {
  const AppLocaleScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final AppLocaleController controller;

  static AppLocaleController of(BuildContext context) {
    final AppLocaleScope? scope = context
        .dependOnInheritedWidgetOfExactType<AppLocaleScope>();
    assert(scope != null, 'AppLocaleScope is missing from the widget tree.');
    return scope!.controller;
  }

  @override
  bool updateShouldNotify(AppLocaleScope oldWidget) =>
      controller != oldWidget.controller;
}
