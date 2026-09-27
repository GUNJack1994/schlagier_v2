enum MusicProvider { youtube, unknown }

class ParsedTrack {
  ParsedTrack({
    required this.id,
    required this.title,
    this.provider = MusicProvider.unknown,
  });

  final String id;
  final String title;
  final MusicProvider provider;
}

class MusicParser {
  // Regex 1: Safely extracts ID from different YouTube URL formats.
  static final RegExp _ytUrlRegExp = RegExp(
    r'^(?:https?:\/\/)?(?:www\.)?(?:youtube\.com\/(?:[^\/\n\s]+\/\S+\/|(?:v|e(?:mbed)?)\/|\S*?[?&]v=)|youtu\.be\/)([a-zA-Z0-9_-]{11})',
    caseSensitive: false,
    multiLine: false,
  );

  // Regex 2: Strict validation for a plain 11-char YouTube video ID.
  static final RegExp _ytIdStrictRegExp = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  static ParsedTrack parse(String input) {
    final trimmedInput = input.trim();

    if (trimmedInput.length > 500) {
      return _unknownTrack();
    }

    String? extractedId;

    final match = _ytUrlRegExp.firstMatch(trimmedInput);
    if (match != null && match.groupCount >= 1) {
      extractedId = match.group(1);
    } else if (_ytIdStrictRegExp.hasMatch(trimmedInput)) {
      extractedId = trimmedInput;
    }

    if (extractedId != null && _isValidYouTubeId(extractedId)) {
      return ParsedTrack(
        id: extractedId,
        title: 'QR track ($extractedId)',
        provider: MusicProvider.youtube,
      );
    }

    return _unknownTrack();
  }

  static bool _isValidYouTubeId(String id) {
    return _ytIdStrictRegExp.hasMatch(id);
  }

  static ParsedTrack _unknownTrack() {
    return ParsedTrack(
      id: '',
      title: 'Unknown source',
      provider: MusicProvider.unknown,
    );
  }
}
