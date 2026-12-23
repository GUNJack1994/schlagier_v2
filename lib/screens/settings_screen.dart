import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_locale_controller.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/widgets/beta_release_widgets.dart';
import 'package:schlagier/src/features/feedback/presentation/feedback_dialog.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const List<({String code, String label})> _languages =
      <({String code, String label})>[
        (code: 'en', label: 'English'),
        (code: 'pl', label: 'Polski'),
        (code: 'de', label: 'Deutsch'),
        (code: 'es', label: 'Español'),
        (code: 'fr', label: 'Français'),
      ];

  Future<void> _selectLanguage(BuildContext context) async {
    final AppLocaleController controller = AppLocaleScope.of(context);
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: SzlagierColors.panel,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                child: Text(
                  tr(sheetContext, 'Choose your language'),
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              for (final ({String code, String label}) language in _languages)
                ListTile(
                  key: ValueKey<String>('language-${language.code}'),
                  title: Text(language.label),
                  selected: controller.locale.languageCode == language.code,
                  selectedTileColor: SzlagierColors.purple.withValues(
                    alpha: 0.2,
                  ),
                  leading: controller.locale.languageCode == language.code
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: SzlagierColors.pink,
                        )
                      : const SizedBox(width: 24),
                  onTap: () => Navigator.of(sheetContext).pop(language.code),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    try {
      await controller.setLocale(Locale(selected));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            color: SzlagierColors.panel,
            child: ListTile(
              key: const ValueKey<String>('language-setting-tile'),
              leading: const Icon(
                Icons.language_rounded,
                color: SzlagierColors.pink,
              ),
              title: Text(tr(context, 'Language')),
              subtitle: Text(
                _languages
                    .firstWhere(
                      (language) =>
                          language.code ==
                          AppLocaleScope.of(context).locale.languageCode,
                    )
                    .label,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _selectLanguage(context),
            ),
          ),
          if (BetaFeatureFlags.isBetaBuild) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              color: SzlagierColors.panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.55),
                ),
              ),
              child: ListTile(
                leading: const BetaBadge(),
                title: Text(
                  tr(
                    context,
                    'Some features are still in testing or reserved for the full release.',
                  ),
                  style: const TextStyle(color: Color(0xFFD8E5F5)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const FeedbackButton(screenName: 'settings'),
        ],
      ),
    );
  }
}
