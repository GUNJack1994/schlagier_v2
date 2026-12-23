import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/l10n/app_locale_controller.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/screens/qr_scanner_screen.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/game/presentation/power_up_presentation.dart';

class _RetryCatalog extends MusicCatalogService {
  _RetryCatalog({required super.firestore});

  int attempts = 0;

  @override
  Future<List<TrackPack>> loadPacks() async {
    attempts++;
    if (attempts == 1) throw StateError('Test catalog error');
    return <TrackPack>[];
  }
}

void main() {
  testWidgets('single-player mode is marked as coming soon', (tester) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));
    await tester.tap(find.text('LOCAL GAME (ONE PHONE)'));
    await tester.pumpAndSettle();
    expect(find.byType(QrScannerScreen), findsNothing);
    expect(
      find.text('Coming soon in the full version of the game.'),
      findsOneWidget,
    );
    expect(find.text('BETA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final Size size in <Size>[
    const Size(320, 480),
    const Size(360, 640),
    const Size(800, 1200),
  ]) {
    testWidgets('menu fits without scrolling at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MyApp(firebaseReady: false));
      expect(find.byType(Scrollable), findsNothing);
      for (final String label in <String>[
        'PLAY ONLINE (VIRTUAL TABLE)',
        'LOCAL GAME (ONE PHONE)',
        'TRACK PACKS',
        'GAME RULES',
        'SETTINGS',
      ]) {
        expect(find.text(label), findsOneWidget);
        final Rect rect = tester.getRect(find.text(label));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(size.height));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('rules and unavailable actions provide feedback', (tester) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));
    await tester.tap(find.text('GAME RULES'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Listen to a song'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SETTINGS'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(
      find.text(
        'Some features are still in testing or reserved for the full release.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TRACK PACKS'));
    await tester.pumpAndSettle();
    expect(
      find.text('Connect to Firebase to view track packs.'),
      findsOneWidget,
    );
  });

  for (final Locale locale in AppLocalizations.supportedLocales) {
    testWidgets(
      'rules show all localized power-ups in ${locale.languageCode} in landscape',
      (tester) async {
        tester.view.physicalSize = const Size(480, 320);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final AppLocaleController controller = AppLocaleController(
          initialLocale: locale,
        );
        addTearDown(controller.dispose);
        final AppLocalizations strings = AppLocalizations(locale);
        await tester.pumpWidget(
          MyApp(firebaseReady: false, localeController: controller),
        );
        await tester.tap(find.text(strings.text('ZASADY GRY')));
        await tester.pumpAndSettle();

        expect(
          find.text(strings.text('Power-up rules introduction')),
          findsOneWidget,
        );
        const Map<PowerUpType, IconData> icons = <PowerUpType, IconData>{
          PowerUpType.bis: Icons.replay_circle_filled,
          PowerUpType.forcedTrackSwap: Icons.swap_horiz,
          PowerUpType.vinylShield: Icons.shield,
          PowerUpType.goldenDecade: Icons.filter_center_focus,
          PowerUpType.amnesty: Icons.health_and_safety,
          PowerUpType.micSteal: Icons.mic,
          PowerUpType.antiqueSale: Icons.local_offer,
          PowerUpType.duet: Icons.group,
        };
        for (final MapEntry<PowerUpType, IconData> entry in icons.entries) {
          final PowerUpType type = entry.key;
          final Finder row = find.byKey(ValueKey<String>('rules-${type.name}'));
          expect(row, findsOneWidget);
          expect(
            find.descendant(of: row, matching: find.byIcon(entry.value)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: row,
              matching: find.text(strings.text(type.nameKey)),
            ),
            findsOneWidget,
          );
          final String description = strings.text(type.rulesKey);
          expect(description, isNot(type.rulesKey));
          if (locale.languageCode != 'en') {
            expect(
              description,
              isNot(const AppLocalizations(Locale('en')).text(type.rulesKey)),
            );
          }
          expect(
            find.descendant(of: row, matching: find.text(description)),
            findsOneWidget,
          );
        }
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('rules-duet')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('catalog signs in and displays available packs', (tester) async {
    final db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth();
    await db.collection('trackPacks').doc('pack').set(<String, dynamic>{
      'name': 'Polskie przeboje',
      'description': 'Znane piosenki',
    });
    await tester.pumpWidget(
      AppServices(
        roomServiceFactory: () =>
            FirestoreRoomService(firestore: db, auth: auth),
        catalogServiceFactory: () => MusicCatalogService(firestore: db),
        child: const MyApp(firebaseReady: true),
      ),
    );
    await tester.tap(find.text('TRACK PACKS'));
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNotNull);
    expect(find.text('Polskie przeboje'), findsOneWidget);
    expect(find.text('Znane piosenki'), findsOneWidget);
  });

  testWidgets('catalog reports failure and retries to an empty state', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth();
    final catalog = _RetryCatalog(firestore: db);
    await tester.pumpWidget(
      AppServices(
        roomServiceFactory: () =>
            FirestoreRoomService(firestore: db, auth: auth),
        catalogServiceFactory: () => catalog,
        child: const MyApp(firebaseReady: true),
      ),
    );
    await tester.tap(find.text('TRACK PACKS'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Test catalog error'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No track packs available.'), findsOneWidget);
    expect(catalog.attempts, 2);
  });
}
