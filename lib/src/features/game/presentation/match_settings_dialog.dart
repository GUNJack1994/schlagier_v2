import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/widgets/beta_release_widgets.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';

class MatchSettingsDialog extends StatefulWidget {
  const MatchSettingsDialog({
    super.key,
    required this.initialRules,
    required this.canEdit,
    this.roomStream,
    this.onSave,
  });

  final GameRulesConfig initialRules;
  final bool canEdit;
  final Stream<GameRoom>? roomStream;
  final Future<void> Function(GameRulesConfig rules)? onSave;

  @override
  State<MatchSettingsDialog> createState() => _MatchSettingsDialogState();
}

class _MatchSettingsDialogState extends State<MatchSettingsDialog> {
  late GameRulesConfig _rules;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rules = widget.initialRules;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave!(BetaFeatureFlags.applyToRules(_rules));
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _saving = false;
        });
      }
    }
  }

  Widget _content(GameRulesConfig rules, {required bool editable}) {
    final bool powerUpsEnabled =
        BetaFeatureFlags.enablePowerUps && rules.enablePowerUps;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (!editable)
            Text(tr(context, 'Only the host can change settings.')),
          DropdownButtonFormField<int>(
            key: ValueKey<String>('cards-${rules.cardsToWin}'),
            initialValue: rules.cardsToWin,
            decoration: InputDecoration(labelText: tr(context, 'Cards to win')),
            items: <int>[5, 7, 10, 15]
                .map(
                  (int value) => DropdownMenuItem<int>(
                    value: value,
                    child: Text('$value'),
                  ),
                )
                .toList(),
            onChanged: editable && !_saving
                ? (int? value) => setState(
                    () => _rules = _rules.copyWith(cardsToWin: value),
                  )
                : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey<String>('tokens-${rules.startingTokens}'),
            initialValue: rules.startingTokens,
            decoration: InputDecoration(
              labelText: tr(context, 'Starting tokens'),
            ),
            items: <int>[0, 2, 3, 5]
                .map(
                  (int value) => DropdownMenuItem<int>(
                    value: value,
                    child: Text('$value'),
                  ),
                )
                .toList(),
            onChanged: editable && !_saving
                ? (int? value) => setState(
                    () => _rules = _rules.copyWith(startingTokens: value),
                  )
                : null,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, '30-second clip starting at 40 seconds')),
            value: rules.useMidTrack40sClip,
            onChanged: editable && !_saving
                ? (bool value) => setState(
                    () => _rules = _rules.copyWith(useMidTrack40sClip: value),
                  )
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, 'Enable power-ups')),
            value: powerUpsEnabled,
            onChanged: BetaFeatureFlags.enablePowerUps && editable && !_saving
                ? (bool value) => setState(
                    () => _rules = _rules.copyWith(enablePowerUps: value),
                  )
                : null,
          ),
          if (BetaFeatureFlags.isBetaBuild &&
              !BetaFeatureFlags.enablePowerUps) ...<Widget>[
            const SizedBox(height: 4),
            const BetaFeatureNotice(),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<int>(
            key: ValueKey<String>(
              'powerups-${BetaFeatureFlags.enablePowerUps ? rules.startingPowerUps : 0}',
            ),
            initialValue: BetaFeatureFlags.enablePowerUps
                ? rules.startingPowerUps
                : 0,
            decoration: InputDecoration(
              labelText: tr(context, 'Starting power-ups per player'),
            ),
            items: <int>[0, 1, 2, 3]
                .map(
                  (int value) => DropdownMenuItem<int>(
                    value: value,
                    child: Text('$value'),
                  ),
                )
                .toList(),
            onChanged:
                BetaFeatureFlags.enablePowerUps &&
                    editable &&
                    !_saving &&
                    rules.enablePowerUps
                ? (int? value) => setState(
                    () => _rules = _rules.copyWith(startingPowerUps: value),
                  )
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, 'Guess title and artist')),
            value: rules.enableTitleArtistGuess,
            onChanged: editable && !_saving
                ? (bool value) => setState(
                    () =>
                        _rules = _rules.copyWith(enableTitleArtistGuess: value),
                  )
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, 'Allow challenges without tokens')),
            value: rules.allowChallengeWithoutTokens,
            onChanged: editable && !_saving
                ? (bool value) => setState(
                    () => _rules = _rules.copyWith(
                      allowChallengeWithoutTokens: value,
                    ),
                  )
                : null,
          ),
          if (_error != null)
            Text(
              tr(
                context,
                'Could not save settings: {error}',
                args: <String, Object?>{'error': _error},
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr(context, 'Match settings')),
      content: SizedBox(
        width: 420,
        child: widget.canEdit || widget.roomStream == null
            ? _content(_rules, editable: widget.canEdit)
            : StreamBuilder<GameRoom>(
                stream: widget.roomStream,
                builder:
                    (BuildContext context, AsyncSnapshot<GameRoom> snapshot) {
                      if (snapshot.hasError) {
                        return Text(
                          tr(
                            context,
                            'Could not load settings: {error}',
                            args: <String, Object?>{'error': snapshot.error},
                          ),
                        );
                      }
                      return _content(
                        snapshot.data?.rules ?? _rules,
                        editable: false,
                      );
                    },
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(tr(context, 'Close')),
        ),
        if (widget.canEdit)
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(tr(context, 'Save')),
          ),
      ],
    );
  }
}
