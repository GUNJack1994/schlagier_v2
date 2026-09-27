import 'dart:math';

import 'package:flutter/material.dart';
import 'package:schlagier/src/features/game/presentation/room_lobby_screen.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final TextEditingController _roomCodeController = TextEditingController(
    text: _randomRoomCode(),
  );
  final TextEditingController _nicknameController = TextEditingController();

  static String _randomRoomCode() {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final Random random = Random();
    return List<String>.generate(
      6,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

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
      _showInfo('Room code must have at least 4 characters.');
      return;
    }
    if (nickname.isEmpty) {
      _showInfo('Please enter your nickname.');
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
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
    return Scaffold(
      appBar: AppBar(title: const Text('Schlagier - Join Table')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('Room code'),
              const SizedBox(height: 8),
              TextField(
                controller: _roomCodeController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'e.g. ABCD12',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  OutlinedButton(
                    onPressed: () {
                      _roomCodeController.text = _randomRoomCode();
                    },
                    child: const Text('New room code'),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    widget.firebaseReady
                        ? 'Realtime ready'
                        : 'Local mode fallback',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('Nickname'),
              const SizedBox(height: 8),
              TextField(
                controller: _nicknameController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Your name',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _enterTable,
                child: const Text('Enter table'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
