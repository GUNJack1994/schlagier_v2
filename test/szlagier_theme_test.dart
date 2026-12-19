import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schlagier/main.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

void main() {
  test('dark theme uses the requested palette and card shape', () {
    final ThemeData theme = SzlagierTheme.dark;
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, const Color(0xFF0B0E17));
    expect(theme.colorScheme.surface, const Color(0xFF161B2E));
    expect(theme.colorScheme.surfaceContainerLow, const Color(0xFF161B2E));
    expect(theme.colorScheme.primary, const Color(0xFFA855F7));
    expect(theme.colorScheme.secondary, const Color(0xFFEC4899));
    expect(theme.colorScheme.error, const Color(0xFFEF4444));
    expect(SzlagierColors.acceptance, const Color(0xFF10B981));
    expect(SzlagierColors.token, const Color(0xFFF59E0B));
    expect(theme.cardTheme.color, const Color(0xFF161B2E));

    final RoundedRectangleBorder shape =
        theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(16));
    expect(shape.side.color, SzlagierColors.border);
  });

  test('neon decorations provide a rounded border and matching glow', () {
    final BoxDecoration panel = SzlagierTheme.panel();
    expect(panel.color, SzlagierColors.panel);
    expect(panel.borderRadius, BorderRadius.circular(16));
    expect((panel.border! as Border).top.color, SzlagierColors.border);

    final BoxDecoration glow = SzlagierTheme.glow(
      color: SzlagierColors.pink,
      backgroundColor: SzlagierColors.acceptance,
      radius: 24,
    );
    expect(glow.color, SzlagierColors.acceptance);
    expect(glow.borderRadius, BorderRadius.circular(24));
    expect((glow.border! as Border).top.color, SzlagierColors.pink);
    expect(glow.boxShadow, hasLength(1));
    expect(
      glow.boxShadow!.single.color,
      SzlagierColors.pink.withValues(alpha: 0.35),
    );
    expect(glow.boxShadow!.single.blurRadius, greaterThan(0));
  });

  testWidgets('application applies the dark theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(firebaseReady: false));

    final ThemeData theme = Theme.of(tester.element(find.text('SZLAGIER 🎵')));
    expect(theme.scaffoldBackgroundColor, SzlagierColors.background);
    expect(theme.colorScheme.surface, SzlagierColors.panel);
  });
}
