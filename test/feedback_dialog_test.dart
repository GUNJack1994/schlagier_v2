import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/feedback/data/formspree_feedback_service.dart';
import 'package:schlagier/src/features/feedback/domain/feedback_service.dart';
import 'package:schlagier/src/features/feedback/presentation/feedback_dialog.dart';

void main() {
  test('feedback strings are translated for every supported locale', () {
    const List<String> keys = <String>[
      'Report a bug / suggestion',
      'Bug',
      'Suggestion',
      'Description',
      'Contact details you enter will be included in the email.',
      'Please describe the issue or suggestion.',
      'Contact (optional)',
      'Technical context',
      'Beta build',
      'App version',
      'Screen',
      'Platform',
      'Power-ups enabled',
      'Single-player mode enabled',
      'Copy report',
      'Report copied to clipboard.',
      'Please wait before sending another report.',
      'Send report',
      'Sending...',
      'Report sent successfully.',
      'Could not send report; report copied to clipboard.',
      'Could not copy the report. Please try again or copy it manually.',
      'Loading app version...',
      'App version unavailable',
    ];

    for (final Locale locale in AppLocalizations.supportedLocales) {
      final AppLocalizations localizations = AppLocalizations(locale);
      for (final String key in keys) {
        expect(localizations.text(key), isNotEmpty);
      }
      if (locale.languageCode != 'en') {
        expect(
          localizations.text('Report a bug / suggestion'),
          isNot('Report a bug / suggestion'),
          reason: 'Feedback CTA is missing for ${locale.languageCode}',
        );
      }
    }
  });

  testWidgets('validates the description then copies unavailable submissions', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PackageInfo.setMockInitialValues(
      appName: 'Schlagier',
      packageName: 'com.example.schlagier',
      version: '1.2.3',
      buildNumber: '42',
      buildSignature: '',
    );
    final List<MethodCall> displayCalls = <MethodCall>[];
    final List<MethodCall> fullscreenCalls = <MethodCall>[];
    String? clipboardText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (
      MethodCall call,
    ) async {
      if (call.method == 'SystemChrome.setPreferredOrientations' ||
          call.method == 'SystemChrome.setEnabledSystemUIMode') {
        displayCalls.add(call);
      } else if (call.method == 'Clipboard.setData') {
        clipboardText =
            (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('schlagier/fullscreen'),
      (MethodCall call) async {
        fullscreenCalls.add(call);
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(
        const MethodChannel('schlagier/fullscreen'),
        null,
      );
    });

    final _RecordingFeedbackService service = _RecordingFeedbackService();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: FeedbackButton(screenName: 'main_menu', service: service),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Report a bug / suggestion'));
    await tester.pumpAndSettle();
    expect(find.text('Technical context'), findsOneWidget);

    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(
      find.text('Please describe the issue or suggestion.'),
      findsNWidgets(2),
    );
    expect(service.reports, isEmpty);

    await tester.enterText(
      find.byType(TextFormField).first,
      'The audio did not start.',
    );
    await tester.enterText(
      find.byType(TextFormField).last,
      'player@example.test',
    );
    final Finder suggestion = find.text('Suggestion');
    await tester.ensureVisible(suggestion);
    await tester.pumpAndSettle();
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(service.reports, hasLength(1));
    final FeedbackReport report = service.reports.single;
    expect(report.type, FeedbackType.suggestion);
    expect(report.title, 'The audio did not start.');
    expect(report.description, 'The audio did not start.');
    expect(report.contact, 'player@example.test');
    expect(report.metadata['isBeta'], true);
    expect(report.metadata['appVersion'], '1.2.3+42');
    expect(report.metadata['locale'], 'en');
    expect(report.metadata['screen'], 'main_menu');
    expect(report.metadata['enablePowerUps'], false);
    expect(report.metadata['enableSinglePlayerMode'], false);
    expect(report.metadata['platform'], isNotEmpty);
    expect(
      clipboardText,
      contains('Subject: [BETA][SUGGESTION] The audio did not start.'),
    );
    expect(clipboardText, contains('The audio did not start.'));
    expect(clipboardText, contains('- `screen`: main_menu'));
    expect(
      find.text('Could not send report; report copied to clipboard.'),
      findsOneWidget,
    );
    expect(displayCalls.map((MethodCall call) => call.method), <String>[
      'SystemChrome.setPreferredOrientations',
      'SystemChrome.setEnabledSystemUIMode',
    ]);
    expect(fullscreenCalls.map((MethodCall call) => call.method), <String>[
      'hideSystemBars',
    ]);
  });

  testWidgets('copies report when Formspree rejects the submission', (
    WidgetTester tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Schlagier',
      packageName: 'com.example.schlagier',
      version: '1.2.3',
      buildNumber: '42',
      buildSignature: '',
    );
    final List<MethodCall> calls = <MethodCall>[];
    String? clipboardText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (
      MethodCall call,
    ) async {
      calls.add(call);
      if (call.method == 'Clipboard.setData') {
        clipboardText =
            (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('schlagier/fullscreen'),
      (MethodCall call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(
        const MethodChannel('schlagier/fullscreen'),
        null,
      );
    });

    http.Request? attemptedRequest;
    final FormspreeFeedbackService service = FormspreeFeedbackService(
      endpoint: defaultFeedbackEndpoint,
      client: MockClient((http.Request request) async {
        attemptedRequest = request;
        return http.Response('submission rejected', 503);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: FeedbackButton(screenName: 'settings', service: service),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Report a bug / suggestion'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'A network error occurred.',
    );
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(attemptedRequest?.url.toString(), defaultFeedbackEndpoint);
    expect(attemptedRequest?.method, 'POST');
    expect(clipboardText, contains('A network error occurred.'));
    expect(
      clipboardText,
      contains('Subject: [BETA][BUG] A network error occurred.'),
    );
    expect(
      find.text('Could not send report; report copied to clipboard.'),
      findsOneWidget,
    );
  });
}

class _RecordingFeedbackService implements FeedbackService {
  final List<FeedbackReport> reports = <FeedbackReport>[];

  @override
  Future<FeedbackDeliveryStatus> submit(FeedbackReport report) async {
    reports.add(report);
    return FeedbackDeliveryStatus.unavailable;
  }
}
