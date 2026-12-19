import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

extension PowerUpPresentation on PowerUpType {
  String get nameKey => switch (this) {
    PowerUpType.bis => 'Encore',
    PowerUpType.forcedTrackSwap => 'Forced track swap',
    PowerUpType.vinylShield => 'Vinyl shield',
    PowerUpType.goldenDecade => 'Golden decade',
    PowerUpType.amnesty => 'Amnesty',
    PowerUpType.micSteal => 'Mic steal',
    PowerUpType.antiqueSale => 'Antique sale',
    PowerUpType.duet => 'Duet',
  };

  String get rulesKey => 'Power-up description: $nameKey';

  IconData get icon => switch (this) {
    PowerUpType.bis => Icons.replay_circle_filled,
    PowerUpType.forcedTrackSwap => Icons.swap_horiz,
    PowerUpType.vinylShield => Icons.shield,
    PowerUpType.goldenDecade => Icons.filter_center_focus,
    PowerUpType.amnesty => Icons.health_and_safety,
    PowerUpType.micSteal => Icons.mic,
    PowerUpType.antiqueSale => Icons.local_offer,
    PowerUpType.duet => Icons.group,
  };
}

class PowerUpIcon extends StatelessWidget {
  const PowerUpIcon({super.key, required this.type});

  final PowerUpType type;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: SzlagierColors.background,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: SzlagierColors.purple),
    ),
    child: Icon(type.icon, color: SzlagierColors.purple),
  );
}

class PowerUpRulesTile extends StatelessWidget {
  const PowerUpRulesTile({super.key, required this.type});

  final PowerUpType type;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: SzlagierTheme.panel(),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PowerUpIcon(type: type),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                tr(context, type.nameKey),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(tr(context, type.rulesKey)),
            ],
          ),
        ),
      ],
    ),
  );
}
