import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:schlagier/l10n/app_localizations.dart';
import 'package:schlagier/src/features/game/presentation/room_lobby_screen.dart';
import 'package:schlagier/theme/szlagier_theme.dart';

class MultiplayerModeScreen extends StatelessWidget {
  const MultiplayerModeScreen({super.key, required this.firebaseReady});

  final bool firebaseReady;

  static String _randomRoomCode() {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final Random random = Random.secure();
    return List<String>.generate(
      6,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  Future<void> _hostGame(BuildContext context) async {
    final String? playerName = await showDialog<String>(
      context: context,
      builder: (_) => const _HostGameDialog(),
    );
    if (playerName == null || !context.mounted) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoomLobbyScreen(
          firebaseReady: firebaseReady,
          roomCode: _randomRoomCode(),
          playerName: playerName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Multiplayer game'))),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool wide = constraints.maxWidth >= 600;
            final Widget hostCard = _MultiplayerModeCard(
              icon: Icons.add_circle_outline,
              title: tr(context, 'Host game'),
              description: tr(context, 'Create a room and invite others.'),
              color: SzlagierColors.acceptance,
              onTap: () => _hostGame(context),
            );
            final Widget joinCard = _MultiplayerModeCard(
              icon: Icons.login,
              title: tr(context, 'Join game'),
              description: tr(context, 'Enter a room code to join friends.'),
              color: SzlagierColors.purple,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LobbyScreen(firebaseReady: firebaseReady),
                ),
              ),
            );

            return Padding(
              padding: const EdgeInsets.all(16),
              child: wide
                  ? Row(
                      children: <Widget>[
                        Expanded(child: hostCard),
                        const SizedBox(width: 16),
                        Expanded(child: joinCard),
                      ],
                    )
                  : Column(
                      children: <Widget>[
                        Expanded(child: hostCard),
                        const SizedBox(height: 16),
                        Expanded(child: joinCard),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

class _MultiplayerModeCard extends StatelessWidget {
  const _MultiplayerModeCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[color.withValues(alpha: 0.24), SzlagierColors.panel],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color, width: 1.5),
        boxShadow: <BoxShadow>[
          BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 22),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 48, color: color),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFA8C5E6),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HostGameDialog extends StatefulWidget {
  const _HostGameDialog();

  @override
  State<_HostGameDialog> createState() => _HostGameDialogState();
}

class _HostGameDialogState extends State<_HostGameDialog> {
  final TextEditingController _nicknameController = TextEditingController();

  @override
  void dispose() {
    _nicknameController.dispose();
    super.dispose();
  }

  void _submit() {
    final String nickname = _nicknameController.text.trim();
    if (nickname.isNotEmpty) {
      Navigator.of(context).pop(nickname);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr(context, 'Host game')),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _nicknameController,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: tr(context, 'Nickname'),
            hintText: tr(context, 'Your name'),
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(context, 'Cancel')),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _nicknameController,
          builder:
              (BuildContext context, TextEditingValue value, Widget? child) =>
                  FilledButton(
                    onPressed: value.text.trim().isEmpty ? null : _submit,
                    child: Text(tr(context, 'Create room')),
                  ),
        ),
      ],
    );
  }
}

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final TextEditingController _roomCodeController = TextEditingController();
  final TextEditingController _nicknameController = TextEditingController();

  @override
  void dispose() {
    _roomCodeController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  void _enterTable() {
    final String code = _roomCodeController.text.trim().toUpperCase();
    final String nickname = _nicknameController.text.trim();

    if (code.length < 4) {
      _showInfo(tr(context, 'Room code must have at least 4 characters.'));
      return;
    }
    if (nickname.isEmpty) {
      _showInfo(tr(context, 'Please enter your nickname.'));
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RoomLobbyScreen(
          firebaseReady: widget.firebaseReady,
          roomCode: code,
          playerName: nickname,
        ),
      ),
    );
  }

  void _showInfo(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final Widget codeSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(tr(context, 'Room code')),
        const SizedBox(height: 8),
        TextField(
          controller: _roomCodeController,
          textCapitalization: TextCapitalization.characters,
          textAlign: TextAlign.center,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
          inputFormatters: <TextInputFormatter>[
            TextInputFormatter.withFunction(
              (TextEditingValue oldValue, TextEditingValue newValue) =>
                  newValue.copyWith(text: newValue.text.toUpperCase()),
            ),
          ],
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: tr(context, 'e.g. ABCD12'),
          ),
        ),
      ],
    );
    final Widget nicknameSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(tr(context, 'Nickname')),
        const SizedBox(height: 8),
        TextField(
          controller: _nicknameController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: tr(context, 'Your name'),
          ),
        ),
      ],
    );
    final Widget enterButton = FilledButton.icon(
      onPressed: _enterTable,
      icon: const Icon(Icons.login),
      label: Text(tr(context, 'Join room')),
    );

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Join a game'))),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final bool wide =
                box.maxWidth >= 600 && box.maxWidth > box.maxHeight;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(child: codeSection),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              nicknameSection,
                              const SizedBox(height: 16),
                              enterButton,
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        codeSection,
                        const SizedBox(height: 16),
                        nicknameSection,
                        const SizedBox(height: 20),
                        enterButton,
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
