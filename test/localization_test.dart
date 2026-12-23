import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/l10n/app_locale_controller.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('beta release strings are localized in all supported languages', () {
    for (final Locale locale in AppLocalizations.supportedLocales) {
      final AppLocalizations strings = AppLocalizations(locale);
      expect(strings.text('Beta badge'), 'BETA');
      final String comingSoon = strings.text(
        'Coming soon in the full version of the game.',
      );
      final String betaDescription = strings.text(
        'Some features are still in testing or reserved for the full release.',
      );
      expect(comingSoon, isNotEmpty);
      expect(betaDescription, isNotEmpty);
      if (locale.languageCode != 'en') {
        expect(
          comingSoon,
          isNot('Coming soon in the full version of the game.'),
        );
        expect(
          betaDescription,
          isNot(
            'Some features are still in testing or reserved for the full release.',
          ),
        );
      }
    }
  });

  testWidgets('loads the supported system locale and falls back to English', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.platformDispatcher.localeTestValue = const Locale('fr', 'FR');
    final AppLocaleController french = await AppLocaleController.load();
    expect(french.locale, const Locale('fr'));
    french.dispose();

    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.platformDispatcher.localeTestValue = const Locale('it', 'IT');
    final AppLocaleController english = await AppLocaleController.load();
    expect(english.locale, const Locale('en'));
    english.dispose();
    tester.platformDispatcher.clearLocaleTestValue();
  });

  testWidgets('language setting applies and persists a new locale', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AppLocaleController controller = AppLocaleController(
      initialLocale: const Locale('pl'),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MyApp(firebaseReady: false, localeController: controller),
    );

    await tester.tap(find.text('USTAWIENIA'));
    await tester.pumpAndSettle();
    expect(find.text('Język'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('language-setting-tile')),
    );
    await tester.pumpAndSettle();
    for (final String language in <String>[
      'English',
      'Polski',
      'Deutsch',
      'Español',
      'Français',
    ]) {
      expect(find.text(language), findsWidgets);
    }

    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(controller.locale, const Locale('fr'));
    expect(find.text('Paramètres'), findsOneWidget);
    expect(find.text('Langue'), findsOneWidget);
    expect(find.text('Français'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getString('languageCode'),
      'fr',
    );
  });
}
