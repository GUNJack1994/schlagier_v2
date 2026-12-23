enum FeedbackType { bug, suggestion }

enum FeedbackDeliveryStatus { sent, unavailable, cooldown }

class FeedbackReport {
  FeedbackReport({
    required this.type,
    required this.title,
    required this.description,
    required this.contact,
    required Map<String, Object?> metadata,
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final FeedbackType type;
  final String title;
  final String description;
  final String? contact;
  final Map<String, Object?> metadata;

  String get subject {
    final String typeLabel = switch (type) {
      FeedbackType.bug => 'BUG',
      FeedbackType.suggestion => 'SUGGESTION',
    };
    return '[BETA][$typeLabel] $title';
  }

  String get messageBody {
    final StringBuffer body = StringBuffer(
      '## Description\n\n${description.trim()}',
    );
    if (contact != null && contact!.trim().isNotEmpty) {
      body
        ..write('\n\n## Contact\n\n')
        ..write(contact!.trim());
    }
    body.write('\n\n## Technical metadata\n');
    for (final MapEntry<String, Object?> entry in metadata.entries) {
      body.write('- `${entry.key}`: ${entry.value}\n');
    }
    return body.toString().trimRight();
  }

  String toClipboardText() => 'Subject: $subject\n\n$messageBody';
}

abstract interface class FeedbackService {
  Future<FeedbackDeliveryStatus> submit(FeedbackReport report);
}
