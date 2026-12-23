import 'package:schlagier/src/features/game/domain/game_models.dart';

class BetaFeatureFlags {
  BetaFeatureFlags._();

  static const bool isBetaBuild = true;
  static const bool enablePowerUps = false;
  static const bool enableSinglePlayerMode = false;

  static GameRulesConfig applyToRules(GameRulesConfig rules) {
    if (enablePowerUps) return rules;
    return rules.copyWith(enablePowerUps: false, startingPowerUps: 0);
  }
}
