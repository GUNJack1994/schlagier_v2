import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class BetaBadge extends StatelessWidget {
  const BetaBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF101420),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: const Color(0xFF06B6D4)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF06B6D4).withValues(alpha: 0.3),
            blurRadius: 10,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          tr(context, 'Beta badge'),
          style: const TextStyle(
            color: Color(0xFF67E8F9),
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class BetaFeatureNotice extends StatelessWidget {
  const BetaFeatureNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101420),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SzlagierColors.purple.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.lock_outline_rounded, color: Color(0xFF67E8F9)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(context, 'Coming soon in the full version of the game.'),
              style: const TextStyle(
                color: Color(0xFFD8E5F5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
