import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/services/app_display_mode.dart';
import 'package:schlagier/src/features/feedback/data/formspree_feedback_service.dart';
import 'package:schlagier/src/features/feedback/domain/feedback_service.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

enum FeedbackDialogResult { sent, copiedToClipboard }

Future<void> showFeedbackDialog({
  required BuildContext context,
  required String screenName,
  FeedbackService? service,
}) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final FeedbackDialogResult? result = await showDialog<FeedbackDialogResult>(
    context: context,
    builder: (_) => FeedbackDialog(
      screenName: screenName,
      service: service ?? defaultFeedbackService,
    ),
  );
  if (!context.mounted) return;
  await AppDisplayMode.apply();
  if (!context.mounted || messenger?.mounted != true) return;

  final String? message = switch (result) {
    FeedbackDialogResult.sent => 'Report sent successfully.',
    FeedbackDialogResult.copiedToClipboard =>
      'Could not send report; report copied to clipboard.',
    null => null,
  };
  if (message != null) {
    messenger!.showSnackBar(SnackBar(content: Text(tr(context, message))));
  }
}

class FeedbackButton extends StatelessWidget {
  const FeedbackButton({
    super.key,
    required this.screenName,
    this.iconOnly = false,
    this.service,
  });

  final String screenName;
  final bool iconOnly;
  final FeedbackService? service;

  @override
  Widget build(BuildContext context) {
    final String label = tr(context, 'Report a bug / suggestion');
    void onPressed() {
      unawaited(
        showFeedbackDialog(
          context: context,
          screenName: screenName,
          service: service,
        ),
      );
    }

    if (iconOnly) {
      return IconButton(
        tooltip: label,
        onPressed: onPressed,
        color: SzlagierColors.pink,
        icon: const Icon(Icons.bug_report_outlined),
      );
    }

    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.bug_report_outlined),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: SzlagierColors.pink,
        side: const BorderSide(color: SzlagierColors.purple),
      ),
    );
  }
}

class FeedbackDialog extends StatefulWidget {
  const FeedbackDialog({
    super.key,
    required this.screenName,
    required this.service,
  });

  final String screenName;
  final FeedbackService service;

  @override
  State<FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<FeedbackDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();
  late final Future<String> _version = _loadVersion();
  FeedbackType _type = FeedbackType.bug;
  bool _sending = false;
  String? _errorKey;
  String? _selectableFallback;

  Future<String> _loadVersion() async {
    final PackageInfo packageInfo = await PackageInfo.fromPlatform();
    return '${packageInfo.version}+${packageInfo.buildNumber}';
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Map<String, Object?> _technicalMetadata(
    BuildContext context,
    String appVersion,
  ) => <String, Object?>{
    'isBeta': BetaFeatureFlags.isBetaBuild,
    'appVersion': appVersion,
    'locale': Localizations.localeOf(context).languageCode,
    'screen': widget.screenName,
    'enablePowerUps': BetaFeatureFlags.enablePowerUps,
    'enableSinglePlayerMode': BetaFeatureFlags.enableSinglePlayerMode,
    'platform': kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
  };

  Map<String, String> _technicalContext(
    BuildContext context,
    String appVersion,
  ) {
    final Map<String, Object?> metadata = _technicalMetadata(
      context,
      appVersion,
    );
    return <String, String>{
      tr(context, 'Beta build'): metadata['isBeta'].toString(),
      tr(context, 'App version'): metadata['appVersion'].toString(),
      tr(context, 'Language'): metadata['locale'].toString(),
      tr(context, 'Screen'): metadata['screen'].toString(),
      tr(context, 'Power-ups enabled'): metadata['enablePowerUps'].toString(),
      tr(context, 'Single-player mode enabled'):
          metadata['enableSinglePlayerMode'].toString(),
      tr(context, 'Platform'): metadata['platform'].toString(),
    };
  }

  String _createTitle(String description) {
    final List<int> codePoints = description.trim().runes.toList();
    if (codePoints.length <= 60) return String.fromCharCodes(codePoints);
    return '${String.fromCharCodes(codePoints.take(59))}…';
  }

  Future<void> _submit() async {
    if (_sending || !(_formKey.currentState?.validate() ?? false)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _sending = true;
      _errorKey = null;
      _selectableFallback = null;
    });

    final String unavailableVersion = tr(context, 'App version unavailable');
    String appVersion;
    try {
      appVersion = await _version;
    } on PlatformException {
      appVersion = unavailableVersion;
    } on MissingPluginException {
      appVersion = unavailableVersion;
    }
    if (!mounted) return;

    final FeedbackReport report = FeedbackReport(
      type: _type,
      title: _createTitle(_descriptionController.text),
      description: _descriptionController.text.trim(),
      contact: _contactController.text.trim().isEmpty
          ? null
          : _contactController.text.trim(),
      metadata: _technicalMetadata(context, appVersion),
    );
    final String formattedReport = report.toClipboardText();

    try {
      final FeedbackDeliveryStatus status = await widget.service.submit(report);
      if (!mounted) return;
      if (status == FeedbackDeliveryStatus.sent) {
        _descriptionController.clear();
        _contactController.clear();
        _formKey.currentState?.reset();
        _type = FeedbackType.bug;
        Navigator.of(context).pop(FeedbackDialogResult.sent);
        return;
      }
      if (status == FeedbackDeliveryStatus.cooldown) {
        _showCooldown(formattedReport);
        return;
      }
      await _copyFallback(
        formattedReport,
        FeedbackDialogResult.copiedToClipboard,
      );
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _copyFallback(
    String formattedReport,
    FeedbackDialogResult result,
  ) async {
    try {
      await Clipboard.setData(ClipboardData(text: formattedReport));
      if (mounted) Navigator.of(context).pop(result);
    } on PlatformException {
      _showCopyError(formattedReport);
    } on MissingPluginException {
      _showCopyError(formattedReport);
    }
  }

  void _showCopyError(String formattedReport) {
    if (!mounted) return;
    setState(() {
      _errorKey =
          'Could not copy the report. Please try again or copy it manually.';
      _selectableFallback = formattedReport;
    });
  }

  void _showCooldown(String formattedReport) {
    if (!mounted) return;
    setState(() {
      _errorKey = 'Please wait before sending another report.';
      _selectableFallback = formattedReport;
    });
  }

  Future<void> _copySelectableReport() async {
    final String? formattedReport = _selectableFallback;
    if (formattedReport == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: formattedReport));
      if (!mounted) return;
      setState(() {
        _errorKey = 'Report copied to clipboard.';
        _selectableFallback = null;
      });
    } on PlatformException {
      _showCopyError(formattedReport);
    } on MissingPluginException {
      _showCopyError(formattedReport);
    }
  }

  List<MapEntry<String, String>> _contextEntries(
    BuildContext context,
    String appVersion,
  ) => _technicalContext(context, appVersion).entries.toList(growable: false);

  Widget _technicalContextPreview(BuildContext context, String appVersion) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101420),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SzlagierColors.purple.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr(context, 'Technical context'),
            style: const TextStyle(
              color: Color(0xFF67E8F9),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final MapEntry<String, String> item in _contextEntries(
            context,
            appVersion,
          ))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      item.key,
                      style: const TextStyle(color: Color(0xFFA8C5E6)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      item.value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _formContents(BuildContext context, String appVersion) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(tr(context, 'Use this form to help us improve the beta.')),
          const SizedBox(height: 14),
          Text(
            tr(context, 'Category'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          SegmentedButton<FeedbackType>(
            segments: <ButtonSegment<FeedbackType>>[
              ButtonSegment<FeedbackType>(
                value: FeedbackType.bug,
                icon: const Icon(Icons.bug_report_outlined),
                label: Text(tr(context, 'Bug')),
              ),
              ButtonSegment<FeedbackType>(
                value: FeedbackType.suggestion,
                icon: const Icon(Icons.lightbulb_outline),
                label: Text(tr(context, 'Suggestion')),
              ),
            ],
            selected: <FeedbackType>{_type},
            onSelectionChanged: _sending
                ? null
                : (Set<FeedbackType> selected) {
                    setState(() => _type = selected.single);
                  },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _descriptionController,
            enabled: !_sending,
            minLines: 3,
            maxLines: 5,
            maxLength: 2000,
            decoration: InputDecoration(
              labelText: tr(context, 'Description'),
              hintText: tr(context, 'Please describe the issue or suggestion.'),
              alignLabelWithHint: true,
            ),
            validator: (String? value) => value?.trim().isNotEmpty == true
                ? null
                : tr(context, 'Please describe the issue or suggestion.'),
          ),
          TextFormField(
            controller: _contactController,
            enabled: !_sending,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: tr(context, 'Contact (optional)'),
              hintText: tr(context, 'Name or email (optional)'),
              helperText: tr(
                context,
                'Contact details you enter will be included in the email.',
              ),
            ),
          ),
          const SizedBox(height: 4),
          _technicalContextPreview(context, appVersion),
          if (_errorKey != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              tr(context, _errorKey!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (_selectableFallback != null) ...<Widget>[
              const SizedBox(height: 6),
              SelectableText(_selectableFallback!),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _version,
      builder: (BuildContext context, AsyncSnapshot<String> snapshot) {
        final String version =
            snapshot.data ??
            tr(
              context,
              snapshot.hasError
                  ? 'App version unavailable'
                  : 'Loading app version...',
            );
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 12,
          ),
          title: Row(
            children: <Widget>[
              const Icon(Icons.bug_report_outlined, color: SzlagierColors.pink),
              const SizedBox(width: 10),
              Expanded(child: Text(tr(context, 'Report a bug / suggestion'))),
            ],
          ),
          content: SizedBox(width: 600, child: _formContents(context, version)),
          actions: <Widget>[
            if (_selectableFallback != null)
              TextButton.icon(
                onPressed: _sending ? null : _copySelectableReport,
                icon: const Icon(Icons.copy_outlined),
                label: Text(tr(context, 'Copy report')),
              ),
            TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: Text(tr(context, 'Close')),
            ),
            FilledButton.icon(
              onPressed: _sending ? null : _submit,
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined),
              label: Text(tr(context, _sending ? 'Sending...' : 'Send report')),
            ),
          ],
        );
      },
    );
  }
}
