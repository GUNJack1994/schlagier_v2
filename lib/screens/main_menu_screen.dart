import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/screens/qr_scanner_screen.dart';
import 'package:schlagier/screens/settings_screen.dart';
import 'package:schlagier/src/core/config/beta_feature_flags.dart';
import 'package:schlagier/src/core/services/app_services.dart';
import 'package:schlagier/src/core/widgets/beta_release_widgets.dart';
import 'package:schlagier/src/data/remote/firestore_room_service.dart';
import 'package:schlagier/src/features/feedback/presentation/feedback_dialog.dart';
import 'package:schlagier/src/features/game/domain/game_models.dart';
import 'package:schlagier/src/features/game/presentation/power_up_presentation.dart';
import 'package:schlagier/src/features/lobby/presentation/lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                children: <Widget>[
                  const Expanded(flex: 4, child: _MenuHeader()),
                  Expanded(
                    flex: 2,
                    child: _MenuButton(
                      label: tr(context, 'GRAJ ONLINE (WIRTUALNY STÓŁ)'),
                      icon: Icons.language,
                      color: SzlagierColors.acceptance,
                      gradient: const <Color>[
                        Color(0xFF087D69),
                        SzlagierColors.acceptance,
                      ],
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MultiplayerModeScreen(
                            firebaseReady: firebaseReady,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    flex: 2,
                    child: _MenuButton(
                      label: tr(context, 'GRA LOKALNA (JEDEN TELEFON)'),
                      icon: Icons.phonelink_ring,
                      color: SzlagierColors.purple,
                      gradient: const <Color>[
                        SzlagierColors.purple,
                        SzlagierColors.pink,
                      ],
                      disabled: !BetaFeatureFlags.enableSinglePlayerMode,
                      onTap: () {
                        if (!BetaFeatureFlags.enableSinglePlayerMode) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    context,
                                    'Coming soon in the full version of the game.',
                                  ),
                                ),
                              ),
                            );
                          return;
                        }
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const QrScannerScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    flex: 2,
                    child: _MenuButton(
                      label: tr(context, 'ZESTAWY UTWORÓW'),
                      icon: Icons.library_music_outlined,
                      color: const Color(0xFF06B6D4),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _TrackPacksScreen(firebaseReady: firebaseReady),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    flex: 2,
                    child: _MenuButton(
                      label: tr(context, 'ZASADY GRY'),
                      icon: Icons.menu_book_outlined,
                      color: SzlagierColors.purple,
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(tr(context, 'Game rules')),
                          content: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  tr(
                                    context,
                                    'Listen to a song and place it on the timeline by release year. After choosing a spot, guess the title and artist; a correct answer earns a token.\n\nOther players can spend a token to challenge the placement and suggest another spot. The first player to collect 10 cards wins.',
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  tr(context, 'Power-up rules'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tr(context, 'Power-up rules introduction'),
                                ),
                                const SizedBox(height: 12),
                                for (final PowerUpType type
                                    in PowerUpType.values)
                                  Padding(
                                    key: ValueKey<String>('rules-${type.name}'),
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: PowerUpRulesTile(type: type),
                                  ),
                              ],
                            ),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: Text(tr(context, 'Close')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    flex: 2,
                    child: _MenuButton(
                      label: tr(context, 'USTAWIENIA'),
                      icon: Icons.settings_outlined,
                      color: SzlagierColors.border,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double disc = math.min(constraints.maxHeight * 0.65, 135);
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List<Widget>.generate(25, (int i) {
                        final double height =
                            disc * (0.08 + 0.28 * math.sin(i * 1.7).abs());
                        return Container(
                          width: 2,
                          height: height,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          color:
                              (i.isEven
                                      ? const Color(0xFF06B6D4)
                                      : SzlagierColors.purple)
                                  .withValues(alpha: 0.5),
                        );
                      }),
                    ),
                    Container(
                      width: disc,
                      height: disc,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: <Color>[
                            Color(0xFF37334F),
                            Color(0xFF101420),
                            Colors.black,
                          ],
                        ),
                        border: Border.all(
                          color: SzlagierColors.purple.withValues(alpha: 0.7),
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: SzlagierColors.purple.withValues(
                              alpha: 0.45,
                            ),
                            blurRadius: 38,
                            spreadRadius: 3,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Container(
                          width: disc * 0.25,
                          height: disc * 0.25,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: <Color>[
                                Color(0xFF06B6D4),
                                SzlagierColors.purple,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'SZLAGIER 🎵',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 36,
                              fontWeight: FontWeight.w900,
                              shadows: <Shadow>[
                                Shadow(
                                  color: Color(0xFF06B6D4),
                                  blurRadius: 18,
                                ),
                              ],
                            ),
                          ),
                          if (BetaFeatureFlags.isBetaBuild) ...<Widget>[
                            const SizedBox(width: 8),
                            const BetaBadge(),
                            const SizedBox(width: 2),
                            const FeedbackButton(
                              screenName: 'main_menu',
                              iconOnly: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tr(context, 'MUZYCZNA GRA TOWARZYSKA'),
                  style: TextStyle(
                    color: Color(0xFFA8C5E6),
                    letterSpacing: 2,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.gradient,
    this.disabled = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final List<Color>? gradient;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: gradient == null ? SzlagierColors.panel : null,
          gradient: gradient == null ? null : LinearGradient(colors: gradient!),
          borderRadius: BorderRadius.circular(gradient == null ? 16 : 18),
          border: Border.all(
            color: color.withValues(alpha: disabled ? 0.55 : 1),
            width: 1.3,
          ),
          boxShadow: gradient == null
              ? null
              : <BoxShadow>[
                  BoxShadow(
                    color: color.withValues(alpha: 0.38),
                    blurRadius: 18,
                  ),
                ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Icon(
                    icon,
                    color: gradient == null
                        ? color.withValues(alpha: disabled ? 0.55 : 1)
                        : Colors.white,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackPacksScreen extends StatefulWidget {
  const _TrackPacksScreen({required this.firebaseReady});
  final bool firebaseReady;

  @override
  State<_TrackPacksScreen> createState() => _TrackPacksScreenState();
}

class _TrackPacksScreenState extends State<_TrackPacksScreen> {
  Future<List<TrackPack>>? _packs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.firebaseReady) _packs ??= _loadPacks();
  }

  Future<List<TrackPack>> _loadPacks() async {
    final AppServices services = AppServices.of(context);
    await services.roomServiceFactory().ensureSignedIn();
    return services.catalogServiceFactory().loadPacks();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Track packs'))),
      body: SafeArea(
        child: !widget.firebaseReady
            ? Center(
                child: Text(
                  tr(context, 'Connect to Firebase to view track packs.'),
                ),
              )
            : FutureBuilder<List<TrackPack>>(
                future: _packs,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              tr(
                                context,
                                'Could not load track packs: {error}',
                                args: <String, Object?>{
                                  'error': snapshot.error,
                                },
                              ),
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: () {
                                final Future<List<TrackPack>> packs =
                                    _loadPacks();
                                setState(() {
                                  _packs = packs;
                                });
                              },
                              child: Text(tr(context, 'Try again')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final List<TrackPack> packs = snapshot.requireData;
                  if (packs.isEmpty) {
                    return Center(
                      child: Text(tr(context, 'No track packs available.')),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: packs.length,
                    itemBuilder: (context, index) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.library_music_outlined),
                        title: Text(packs[index].name),
                        subtitle: packs[index].description.isEmpty
                            ? null
                            : Text(packs[index].description),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
