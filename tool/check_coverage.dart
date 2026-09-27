import 'dart:io';

void main(List<String> args) {
  final String filePath = args.isNotEmpty ? args[0] : 'coverage/lcov.info';
  final double threshold = args.length > 1 ? double.parse(args[1]) : 30.0;

  final File file = File(filePath);
  if (!file.existsSync()) {
    stderr.writeln('Coverage file not found: $filePath');
    exitCode = 2;
    return;
  }

  int linesFound = 0;
  int linesHit = 0;

  for (final String line in file.readAsLinesSync()) {
    if (line.startsWith('LF:')) {
      linesFound += int.tryParse(line.substring(3)) ?? 0;
    } else if (line.startsWith('LH:')) {
      linesHit += int.tryParse(line.substring(3)) ?? 0;
    }
  }

  final double coverage = linesFound == 0
      ? 0
      : (linesHit / linesFound) * 100;

  stdout.writeln(
    'Coverage: ${coverage.toStringAsFixed(2)}% '
    '(threshold: ${threshold.toStringAsFixed(2)}%)',
  );

  if (coverage < threshold) {
    stderr.writeln('Coverage is below threshold.');
    exitCode = 1;
    return;
  }

  stdout.writeln('Coverage threshold satisfied.');
}
