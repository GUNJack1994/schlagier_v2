import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:schlagier/src/features/feedback/data/formspree_feedback_service.dart';
import 'package:schlagier/src/features/feedback/domain/feedback_service.dart';

void main() {
  test('uses the configured default Formspree endpoint', () {
    expect(defaultFeedbackEndpoint, 'https://formspree.io/f/mpprjnen');
  });

  test('posts the report to Formspree as JSON and accepts 2xx', () async {
    http.Request? request;
    final FormspreeFeedbackService service = FormspreeFeedbackService(
      client: MockClient((http.Request incoming) async {
        request = incoming;
        return http.Response('{"ok":true}', 200);
      }),
    );

    expect(await service.submit(_report()), FeedbackDeliveryStatus.sent);
    expect(request!.method, 'POST');
    expect(request!.url.toString(), defaultFeedbackEndpoint);
    expect(request!.headers['accept'], 'application/json');
    expect(request!.headers['content-type'], 'application/json');
    final Map<String, Object?> payload =
        jsonDecode(request!.body) as Map<String, Object?>;
    expect(payload['_subject'], '[BETA][BUG] Song + sound');
    expect(payload['message'], contains('Audio failed to start.'));
    expect(payload['message'], contains('`appVersion`: 1.2.3+42'));
    expect(payload['message'], contains('player@example.test'));
  });

  test(
    'uses cooldown between successful and failed submission attempts',
    () async {
      DateTime now = DateTime(2026, 12, 19, 12);
      int requests = 0;
      final FormspreeFeedbackService service = FormspreeFeedbackService(
        client: MockClient((_) async {
          requests += 1;
          return http.Response('rejected', 503);
        }),
        cooldown: const Duration(seconds: 45),
        clock: () => now,
      );

      expect(
        await service.submit(_report()),
        FeedbackDeliveryStatus.unavailable,
      );
      expect(await service.submit(_report()), FeedbackDeliveryStatus.cooldown);
      expect(requests, 1);
      now = now.add(const Duration(seconds: 46));
      expect(
        await service.submit(_report()),
        FeedbackDeliveryStatus.unavailable,
      );
      expect(requests, 2);
    },
  );

  test(
    'returns unavailable for network and endpoint configuration errors',
    () async {
      final FormspreeFeedbackService networkError = FormspreeFeedbackService(
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(
        await networkError.submit(_report()),
        FeedbackDeliveryStatus.unavailable,
      );

      final FormspreeFeedbackService insecureEndpoint =
          FormspreeFeedbackService(
            endpoint: 'http://formspree.io/f/mpprjnen',
            client: MockClient((_) async => fail('unexpected request')),
          );
      expect(
        await insecureEndpoint.submit(_report()),
        FeedbackDeliveryStatus.unavailable,
      );
    },
  );

  test('rejects overlong reports and unapproved metadata', () async {
    final FormspreeFeedbackService service = FormspreeFeedbackService(
      client: MockClient((_) async => fail('unexpected request')),
    );
    expect(
      await service.submit(_report(description: 'x' * 2001)),
      FeedbackDeliveryStatus.unavailable,
    );

    final FeedbackReport report = _report();
    final FeedbackReport unsafeMetadata = FeedbackReport(
      type: report.type,
      title: report.title,
      description: report.description,
      contact: report.contact,
      metadata: <String, Object?>{
        ...report.metadata,
        'accessToken': 'not allowed',
      },
    );
    expect(
      await service.submit(unsafeMetadata),
      FeedbackDeliveryStatus.unavailable,
    );
  });
}

FeedbackReport _report({
  FeedbackType type = FeedbackType.bug,
  String description = 'Audio failed to start.',
}) => FeedbackReport(
  type: type,
  title: 'Song + sound',
  description: description,
  contact: 'player@example.test',
  metadata: <String, Object?>{
    'isBeta': true,
    'appVersion': '1.2.3+42',
    'locale': 'en',
    'screen': 'main_menu',
    'enablePowerUps': false,
    'enableSinglePlayerMode': false,
    'platform': 'android',
  },
);
