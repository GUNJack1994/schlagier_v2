import 'package:cloud_firestore/cloud_firestore.dart';

enum GameStatus {
  guessing,
  guessReview,
  playing,
  challenging,
  roundSummary,
  gameOver,
}

class TrackCard {
  const TrackCard({
    required this.id,
    required this.year,
    required this.title,
    required this.artist,
    this.youtubeId,
    this.qrCodeData,
  });

  final String id;
  final int year;
  final String title;
  final String artist;
  final String? youtubeId;
  final String? qrCodeData;

  String? get effectiveQrCodeData {
    final String raw = youtubeId?.trim() ?? '';
    if (raw.isEmpty) {
      final String fallback = qrCodeData?.trim() ?? '';
      return fallback.isEmpty ? null : fallback;
    }

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }

    return 'https://www.youtube.com/watch?v=$raw';
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'year': year,
      'title': title,
      'artist': artist,
      'youtubeId': youtubeId,
      'qrCodeData': qrCodeData,
    };
  }

  factory TrackCard.fromMap(Map<String, dynamic> map) {
    return TrackCard(
      id: map['id'] as String,
      year: map['year'] as int,
      title: map['title'] as String,
      artist: map['artist'] as String,
      youtubeId: map['youtubeId'] as String?,
      qrCodeData: map['qrCodeData'] as String?,
    );
  }
}

class PlacedToken {
  const PlacedToken({required this.playerId, required this.targetIndex});

  final String playerId;
  final int targetIndex;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{'playerId': playerId, 'targetIndex': targetIndex};
  }

  factory PlacedToken.fromMap(Map<String, dynamic> map) {
    return PlacedToken(
      playerId: map['playerId'] as String,
      targetIndex: map['targetIndex'] as int,
    );
  }
}

class PlayerState {
  PlayerState({
    required this.id,
    required this.name,
    required this.timeline,
    this.tokensCount = 2,
    this.isReady = false,
  });

  final String id;
  final String name;
  final List<TrackCard> timeline;
  int tokensCount;
  bool isReady;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'tokensCount': tokensCount,
      'isReady': isReady,
      'timeline': timeline.map((TrackCard card) => card.toMap()).toList(),
    };
  }

  factory PlayerState.fromMap(Map<String, dynamic> map) {
    return PlayerState(
      id: map['id'] as String,
      name: map['name'] as String,
      tokensCount: map['tokensCount'] as int? ?? 2,
      isReady: map['isReady'] as bool? ?? false,
      timeline: (map['timeline'] as List<dynamic>? ?? <dynamic>[])
          .cast<Map<String, dynamic>>()
          .map(TrackCard.fromMap)
          .toList(),
    );
  }
}

class GameRoom {
  GameRoom({
    required this.roomCode,
    required this.players,
    required this.turnPlayerId,
    String? hostPlayerId,
    this.status = GameStatus.playing,
    this.currentTrack,
    this.timeLocation,
    List<PlacedToken>? placedTokens,
    Map<String, bool>? challengeResponses,
    Set<String>? usedTrackIds,
    this.selectedPackId,
    this.selectedPackName,
    this.guessedTitle,
    this.guessedArtist,
    Map<String, bool>? guessApprovals,
    this.expiresAt,
  }) : hostPlayerId = hostPlayerId ?? turnPlayerId,
       placedTokens = placedTokens ?? <PlacedToken>[],
       challengeResponses = challengeResponses ?? <String, bool>{},
       guessApprovals = guessApprovals ?? <String, bool>{},
       usedTrackIds = <String>{
         ...?usedTrackIds,
         ...players.values.expand(
           (PlayerState player) =>
               player.timeline.map((TrackCard track) => track.id),
         ),
         if (currentTrack != null) currentTrack.id,
       };

  final String roomCode;
  final Map<String, PlayerState> players;
  String turnPlayerId;
  String hostPlayerId;
  GameStatus status;
  TrackCard? currentTrack;
  int? timeLocation;
  final List<PlacedToken> placedTokens;
  final Map<String, bool> challengeResponses;
  final Set<String> usedTrackIds;
  String? selectedPackId;
  String? selectedPackName;
  String? guessedTitle;
  String? guessedArtist;
  final Map<String, bool> guessApprovals;
  Timestamp? expiresAt;

  PlayerState get activePlayer {
    final PlayerState? player = players[turnPlayerId];
    if (player == null) {
      throw StateError('Active player does not exist: $turnPlayerId');
    }
    return player;
  }

  List<String> get playerOrder => players.keys.toList(growable: false);

  bool get canStartRound =>
      status == GameStatus.playing &&
      currentTrack == null &&
      readyPlayersCount >= 2 &&
      selectedPackId != null;

  int get readyPlayersCount =>
      players.values.where((PlayerState p) => p.isReady).length;

  bool get canReveal =>
      status == GameStatus.challenging &&
      timeLocation != null &&
      players.keys
          .where((String id) => id != turnPlayerId)
          .every(challengeResponses.containsKey);

  bool get hasGuessApproval => players.keys
      .where((String id) => id != turnPlayerId)
      .every(guessApprovals.containsKey);

  bool hasRespondedToChallenge(String playerId) =>
      challengeResponses.containsKey(playerId);

  void leavePlayer(String playerId) {
    if (!players.containsKey(playerId)) {
      throw StateError('Unknown player: $playerId');
    }
    final List<String> remainingOrder = playerOrder
        .where((String id) => id != playerId)
        .toList(growable: false);

    final bool leavingActivePlayer = turnPlayerId == playerId;
    players.remove(playerId);
    placedTokens.removeWhere((PlacedToken token) => token.playerId == playerId);
    challengeResponses.remove(playerId);

    if (leavingActivePlayer) {
      turnPlayerId = remainingOrder.isEmpty ? playerId : remainingOrder.first;
      _clearRoundData();
      status = GameStatus.playing;
    }
    if (hostPlayerId == playerId) {
      hostPlayerId = remainingOrder.isEmpty ? playerId : remainingOrder.first;
    }
  }

  void startRound(TrackCard track) {
    if (!canStartRound) {
      throw StateError(
        'Round can only start in playing state with no current track.',
      );
    }

    _reserveTrack(track);
    currentTrack = track;
    timeLocation = null;
    placedTokens.clear();
    challengeResponses.clear();
    // Card is drawn but not yet placed; guessing only happens after placement.
    status = GameStatus.playing;
  }

  void skipGuess() {
    if (status != GameStatus.guessing || timeLocation == null) {
      throw StateError('There is no guess to skip.');
    }
    status = GameStatus.challenging;
  }

  void submitGuess({required String title, required String artist}) {
    if (status != GameStatus.guessing || timeLocation == null) {
      throw StateError('A guess can only be submitted after placement.');
    }
    if (title.trim().isEmpty || artist.trim().isEmpty) {
      throw StateError('Enter both title and artist, or skip the guess.');
    }

    guessedTitle = title.trim();
    guessedArtist = artist.trim();
    // The guess is reviewed after the correct card is revealed.
    status = GameStatus.challenging;
  }

  void reviewGuess({required String playerId, required bool accepted}) {
    if (status != GameStatus.guessReview || playerId == turnPlayerId) {
      throw StateError('Only other players can review this guess.');
    }
    if (!players.containsKey(playerId) ||
        guessApprovals.containsKey(playerId)) {
      throw StateError('This player cannot review the guess.');
    }
    guessApprovals[playerId] = accepted;
    if (!hasGuessApproval) return;

    if (guessApprovals.values.every((bool approved) => approved)) {
      _addTokens(activePlayer, 1);
    }
    _clearRoundData();
    _checkGameOverOrAdvanceTurn();
  }

  void selectTrackPack({
    required String packId,
    required String packName,
    required List<TrackCard> startingTracks,
  }) {
    if (status != GameStatus.playing ||
        currentTrack != null ||
        readyPlayersCount < 2) {
      throw StateError(
        'A track pack can only be selected after players are ready.',
      );
    }
    if (startingTracks.length != players.length) {
      throw StateError('Not enough tracks for every player.');
    }

    if (selectedPackId != null) {
      for (final PlayerState player in players.values) {
        for (final TrackCard track in player.timeline) {
          usedTrackIds.remove(track.id);
        }
        player.timeline.clear();
      }
    }

    for (final MapEntry<String, PlayerState> entry in players.entries) {
      final TrackCard track = startingTracks.removeAt(0);
      entry.value.timeline.add(track);
      _reserveTrack(track);
    }
    selectedPackId = packId;
    selectedPackName = packName;
  }

  void skipCurrentTrack({required TrackCard replacement}) {
    if (status != GameStatus.playing || currentTrack == null) {
      throw StateError('No active track to skip.');
    }

    final PlayerState player = activePlayer;
    if (player.tokensCount < 1) {
      throw StateError('Not enough tokens to skip.');
    }

    _reserveTrack(replacement);
    player.tokensCount -= 1;
    currentTrack = replacement;
  }

  void buyCardWithoutGuess({required TrackCard boughtCard}) {
    if (status != GameStatus.playing || currentTrack != null) {
      throw StateError('Buy card is available only before a round starts.');
    }

    final PlayerState player = activePlayer;
    if (player.tokensCount < 3) {
      throw StateError('Not enough tokens to buy a card.');
    }

    _reserveTrack(boughtCard);
    player.tokensCount -= 3;
    _insertTrackSorted(player, boughtCard);

    _clearRoundData();
    _checkGameOverOrAdvanceTurn();
  }

  void choosePlacementForActivePlayer(int index) {
    if (status != GameStatus.playing || currentTrack == null) {
      throw StateError('Cannot place card without an active round.');
    }

    final int maxIndex = activePlayer.timeline.length;
    if (index < 0 || index > maxIndex) {
      throw RangeError.range(index, 0, maxIndex, 'index');
    }

    timeLocation = index;
    challengeResponses.clear();
    // Placement is followed by the guessing phase, then challenges.
    status = GameStatus.guessing;
  }

  List<int> challengeSlots() {
    final int maxIndex = activePlayer.timeline.length;
    final Set<int> occupied = placedTokens
        .map((PlacedToken token) => token.targetIndex)
        .toSet();

    return List<int>.generate(maxIndex + 1, (int i) => i)
        .where(
          (int index) => index != timeLocation && !occupied.contains(index),
        )
        .toList(growable: false);
  }

  void placeChallengeToken({
    required String playerId,
    required int targetIndex,
  }) {
    if (status != GameStatus.challenging ||
        currentTrack == null ||
        timeLocation == null) {
      throw StateError('Challenges can only be placed in challenging state.');
    }

    if (playerId == turnPlayerId) {
      throw StateError('Active player cannot challenge their own card.');
    }
    if (hasRespondedToChallenge(playerId)) {
      throw StateError('This player has already answered the challenge.');
    }

    final PlayerState? challenger = players[playerId];
    if (challenger == null) {
      throw StateError('Unknown challenger: $playerId');
    }

    if (challenger.tokensCount < 1) {
      throw StateError('Not enough tokens for challenge.');
    }

    if (!challengeSlots().contains(targetIndex)) {
      throw StateError('Selected challenge slot is unavailable.');
    }

    challenger.tokensCount -= 1;
    placedTokens.add(PlacedToken(playerId: playerId, targetIndex: targetIndex));
    challengeResponses[playerId] = true;
  }

  void passChallenge({required String playerId}) {
    if (status != GameStatus.challenging || currentTrack == null) {
      throw StateError('Challenges can only be answered in challenging state.');
    }
    if (playerId == turnPlayerId || !players.containsKey(playerId)) {
      throw StateError('Only a non-active player can pass.');
    }
    if (hasRespondedToChallenge(playerId)) {
      throw StateError('This player has already answered.');
    }

    challengeResponses[playerId] = false;
  }

  void revealRound() {
    if (!canReveal || currentTrack == null || timeLocation == null) {
      throw StateError('Round cannot be revealed yet.');
    }

    final TrackCard track = currentTrack!;
    final PlayerState active = activePlayer;
    final List<TrackCard> originalTimeline = List<TrackCard>.of(
      active.timeline,
    );
    final int correctIndex = _calculateInsertionIndex(
      originalTimeline,
      track.year,
    );
    final bool activeWasCorrect = isValidTrackPlacement(
      originalTimeline,
      timeLocation!,
      track.year,
    );

    if (activeWasCorrect) {
      _insertTrackAt(active, track, correctIndex);
    } else {
      // The active player misplaced the card; the first challenger who bet
      // on a slot that would have been correct wins the card instead.
      for (final PlacedToken token in placedTokens) {
        if (!isValidTrackPlacement(
          originalTimeline,
          token.targetIndex,
          track.year,
        )) {
          continue;
        }

        final PlayerState? challenger = players[token.playerId];
        if (challenger != null) {
          _insertTrackSorted(challenger, track);
        }
        break;
      }
    }

    if (guessedTitle != null && guessedArtist != null) {
      status = GameStatus.guessReview;
      return;
    }

    _clearRoundData();
    _checkGameOverOrAdvanceTurn();
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'status': status.name,
      'turnPlayerId': turnPlayerId,
      'hostPlayerId': hostPlayerId,
      'currentTrack': currentTrack?.toMap(),
      'timeLocation': timeLocation,
      'placedTokens': placedTokens
          .map((PlacedToken token) => token.toMap())
          .toList(),
      'challengeResponses': challengeResponses,
      'guessedTitle': guessedTitle,
      'guessedArtist': guessedArtist,
      'guessApprovals': guessApprovals,
      'usedTrackIds': usedTrackIds.toList()..sort(),
      'selectedPackId': selectedPackId,
      'selectedPackName': selectedPackName,
      'expiresAt': expiresAt,
      'players': players.map(
        (String id, PlayerState player) =>
            MapEntry<String, dynamic>(id, player.toMap()),
      ),
    };
  }

  factory GameRoom.fromMap(String roomCode, Map<String, dynamic> map) {
    final Map<String, dynamic> playersMap =
        (map['players'] as Map<String, dynamic>? ?? <String, dynamic>{});

    final Map<String, PlayerState> players = playersMap.map(
      (String id, dynamic value) => MapEntry<String, PlayerState>(
        id,
        PlayerState.fromMap(
          (value as Map<dynamic, dynamic>).cast<String, dynamic>(),
        ),
      ),
    );

    return GameRoom(
      roomCode: roomCode,
      players: players,
      turnPlayerId: map['turnPlayerId'] as String,
      hostPlayerId:
          map['hostPlayerId'] as String? ??
          (players.isNotEmpty
              ? players.keys.first
              : map['turnPlayerId'] as String),
      status: GameStatus.values.firstWhere(
        (GameStatus entry) => entry.name == map['status'],
        orElse: () => GameStatus.playing,
      ),
      currentTrack: map['currentTrack'] == null
          ? null
          : TrackCard.fromMap(
              (map['currentTrack'] as Map<dynamic, dynamic>)
                  .cast<String, dynamic>(),
            ),
      timeLocation: map['timeLocation'] as int?,
      placedTokens: (map['placedTokens'] as List<dynamic>? ?? <dynamic>[])
          .cast<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> item) =>
                PlacedToken.fromMap(item.cast<String, dynamic>()),
          )
          .toList(),
      challengeResponses:
          (map['challengeResponses'] as Map<dynamic, dynamic>? ??
                  <dynamic, dynamic>{})
              .map(
                (dynamic key, dynamic value) =>
                    MapEntry<String, bool>(key as String, value as bool),
              ),
      guessedTitle: map['guessedTitle'] as String?,
      guessedArtist: map['guessedArtist'] as String?,
      guessApprovals:
          (map['guessApprovals'] as Map<dynamic, dynamic>? ??
                  <dynamic, dynamic>{})
              .map(
                (dynamic key, dynamic value) =>
                    MapEntry<String, bool>(key as String, value as bool),
              ),
      usedTrackIds: (map['usedTrackIds'] as List<dynamic>? ?? <dynamic>[])
          .cast<String>()
          .toSet(),
      selectedPackId: map['selectedPackId'] as String?,
      selectedPackName: map['selectedPackName'] as String?,
      expiresAt: map['expiresAt'] as Timestamp?,
    );
  }

  static GameRoom demo() {
    final TrackCard seedAlice = TrackCard(
      id: 'seed-alice',
      year: 1995,
      title: 'Wonderwall',
      artist: 'Oasis',
    );
    final TrackCard seedBob = TrackCard(
      id: 'seed-bob',
      year: 2001,
      title: 'Ms. Jackson',
      artist: 'Outkast',
    );

    return GameRoom(
      roomCode: 'DEMO42',
      hostPlayerId: 'alice',
      turnPlayerId: 'alice',
      selectedPackId: 'demo-pack',
      selectedPackName: 'Demo Pack',
      players: <String, PlayerState>{
        'alice': PlayerState(
          id: 'alice',
          name: 'Alice',
          timeline: <TrackCard>[seedAlice],
          tokensCount: 2,
          isReady: true,
        ),
        'bob': PlayerState(
          id: 'bob',
          name: 'Bob',
          timeline: <TrackCard>[seedBob],
          tokensCount: 2,
          isReady: true,
        ),
      },
    );
  }

  void _checkGameOverOrAdvanceTurn() {
    final bool hasWinner = players.values.any(
      (PlayerState player) => player.timeline.length >= 10,
    );
    if (hasWinner) {
      status = GameStatus.gameOver;
      expiresAt = Timestamp.fromDate(
        DateTime.now().add(const Duration(hours: 24)),
      );
      return;
    }

    _advanceTurn();
    status = GameStatus.playing;
  }

  void _advanceTurn() {
    final List<String> order = playerOrder;
    final int currentIndex = order.indexOf(turnPlayerId);
    final int nextIndex = (currentIndex + 1) % order.length;
    turnPlayerId = order[nextIndex];
  }

  void _clearRoundData() {
    currentTrack = null;
    timeLocation = null;
    placedTokens.clear();
    challengeResponses.clear();
    _clearGuess();
  }

  void _clearGuess() {
    guessedTitle = null;
    guessedArtist = null;
    guessApprovals.clear();
  }

  void _reserveTrack(TrackCard track) {
    if (!usedTrackIds.add(track.id)) {
      throw StateError('Track has already been used in this game.');
    }
  }

  static int _calculateInsertionIndex(List<TrackCard> timeline, int year) {
    int idx = 0;
    while (idx < timeline.length && timeline[idx].year <= year) {
      idx += 1;
    }
    return idx;
  }

  static bool isValidTrackPlacement(
    List<TrackCard> timeline,
    int index,
    int year,
  ) {
    if (index < 0 || index > timeline.length) {
      return false;
    }

    final bool fitsBefore = index == 0 || timeline[index - 1].year <= year;
    final bool fitsAfter =
        index == timeline.length || timeline[index].year >= year;
    return fitsBefore && fitsAfter;
  }

  static void _insertTrackAt(PlayerState player, TrackCard track, int index) {
    player.timeline.insert(index, track);
  }

  static void _insertTrackSorted(PlayerState player, TrackCard track) {
    final int index = _calculateInsertionIndex(player.timeline, track.year);
    _insertTrackAt(player, track, index);
  }

  static void _addTokens(PlayerState player, int amount) {
    final int nextValue = player.tokensCount + amount;
    player.tokensCount = nextValue > 5 ? 5 : nextValue;
  }
}
