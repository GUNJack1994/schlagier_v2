import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:schlagier/src/features/feedback/domain/feedback_service.dart';

const String defaultFeedbackEndpoint = String.fromEnvironment(
  'FEEDBACK_ENDPOINT_URL',
  defaultValue: 'https://formspree.io/f/mpprjnen',
);

final FeedbackService defaultFeedbackService = FormspreeFeedbackService();

class FormspreeFeedbackService implements FeedbackService {
  static const Set<String> _metadataKeys = <String>{
    'isBeta',
    'appVersion',
    'locale',
    'screen',
    'enablePowerUps',
    'enableSinglePlayerMode',
    'platform',
  };
  static final http.Client _sharedClient = http.Client();

  FormspreeFeedbackService({
    this.endpoint = defaultFeedbackEndpoint,
    this.client,
    DateTime Function()? clock,
    this.cooldown = const Duration(seconds: 45),
    this.requestTimeout = const Duration(seconds: 15),
  }) : _clock = clock ?? DateTime.now;

  final String endpoint;
  final http.Client? client;
  final DateTime Function() _clock;
  final Duration cooldown;
  final Duration requestTimeout;
  DateTime? _lastAttemptAt;

  http.Client get _httpClient => client ?? _sharedClient;

  @override
  Future<FeedbackDeliveryStatus> submit(FeedbackReport report) async {
    final Uri? uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !_isValidReport(report)) {
      return FeedbackDeliveryStatus.unavailable;
    }

    final DateTime now = _clock();
    final DateTime? lastAttemptAt = _lastAttemptAt;
    if (lastAttemptAt != null && now.difference(lastAttemptAt) < cooldown) {
      return FeedbackDeliveryStatus.cooldown;
    }
    _lastAttemptAt = now;

    try {
      final http.Response response = await _httpClient
          .post(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, String>{
              '_subject': report.subject,
              'message': report.messageBody,
            }),
          )
          .timeout(requestTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return FeedbackDeliveryStatus.sent;
      }
      return FeedbackDeliveryStatus.unavailable;
    } on http.ClientException {
      return FeedbackDeliveryStatus.unavailable;
    } on TimeoutException {
      return FeedbackDeliveryStatus.unavailable;
    }
  }

  bool _isValidReport(FeedbackReport report) {
    if (report.title.trim().isEmpty ||
        report.title.runes.length > 60 ||
        report.description.trim().isEmpty ||
        report.description.length > 2000 ||
        (report.contact?.length ?? 0) > 120 ||
        report.metadata.length != _metadataKeys.length ||
        !report.metadata.keys.every(_metadataKeys.contains)) {
      return false;
    }
    return report.metadata['isBeta'] is bool &&
        report.metadata['appVersion'] is String &&
        report.metadata['locale'] is String &&
        report.metadata['screen'] is String &&
        report.metadata['enablePowerUps'] is bool &&
        report.metadata['enableSinglePlayerMode'] is bool &&
        report.metadata['platform'] is String;
  }
}
