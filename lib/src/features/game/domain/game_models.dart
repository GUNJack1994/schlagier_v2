import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

enum GameStatus {
  guessing,
  guessReview,
  playing,
  challenging,
  roundSummary,
  gameOver,
}

enum PowerUpType {
  bis,
  forcedTrackSwap,
  vinylShield,
  goldenDecade,
  amnesty,
  micSteal,
  antiqueSale,
  duet,
}

class GameRulesConfig {
  const GameRulesConfig({
    this.cardsToWin = 10,
    this.startingTokens = 2,
    this.useMidTrack40sClip = false,
    this.enableTitleArtistGuess = true,
    this.allowChallengeWithoutTokens = false,
    this.enablePowerUps = false,
    this.startingPowerUps = 1,
  });

  final int cardsToWin;
  final int startingTokens;
  final bool useMidTrack40sClip;
  final bool enableTitleArtistGuess;
  final bool allowChallengeWithoutTokens;
  final bool enablePowerUps;
  final int startingPowerUps;

  GameRulesConfig copyWith({
    int? cardsToWin,
    int? startingTokens,
    bool? useMidTrack40sClip,
    bool? enableTitleArtistGuess,
    bool? allowChallengeWithoutTokens,
    bool? enablePowerUps,
    int? startingPowerUps,
  }) => GameRulesConfig(
    cardsToWin: cardsToWin ?? this.cardsToWin,
    startingTokens: startingTokens ?? this.startingTokens,
    useMidTrack40sClip: useMidTrack40sClip ?? this.useMidTrack40sClip,
    enableTitleArtistGuess:
        enableTitleArtistGuess ?? this.enableTitleArtistGuess,
    allowChallengeWithoutTokens:
        allowChallengeWithoutTokens ?? this.allowChallengeWithoutTokens,
    enablePowerUps: enablePowerUps ?? this.enablePowerUps,
    startingPowerUps: startingPowerUps ?? this.startingPowerUps,
  );

  Map<String, dynamic> toMap() => <String, dynamic>{
    'cardsToWin': cardsToWin,
    'startingTokens': startingTokens,
    'useMidTrack40sClip': useMidTrack40sClip,
    'enableTitleArtistGuess': enableTitleArtistGuess,
    'allowChallengeWithoutTokens': allowChallengeWithoutTokens,
    'enablePowerUps': enablePowerUps,
    'startingPowerUps': startingPowerUps,
  };

  factory GameRulesConfig.fromMap(Map<String, dynamic> map) => GameRulesConfig(
    cardsToWin: map['cardsToWin'] as int? ?? 10,
    startingTokens: map['startingTokens'] as int? ?? 2,
    useMidTrack40sClip: map['useMidTrack40sClip'] as bool? ?? false,
    enableTitleArtistGuess: map['enableTitleArtistGuess'] as bool? ?? true,
    allowChallengeWithoutTokens:
        map['allowChallengeWithoutTokens'] as bool? ?? false,
    enablePowerUps: map['enablePowerUps'] as bool? ?? false,
    startingPowerUps: map['startingPowerUps'] as int? ?? 1,
  );

  bool get isValid =>
      <int>{5, 7, 10, 15}.contains(cardsToWin) &&
      <int>{0, 2, 3, 5}.contains(startingTokens) &&
      startingPowerUps >= 0 &&
      startingPowerUps <= 3;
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
    List<PowerUpType>? powerUps,
    this.fifthCardBonusAwarded = false,
    this.powerUpsInitialized = false,
  }) : powerUps = powerUps ?? <PowerUpType>[];

  final String id;
  final String name;
  final List<TrackCard> timeline;
  int tokensCount;
  bool isReady;
  final List<PowerUpType> powerUps;
  bool fifthCardBonusAwarded;
  bool powerUpsInitialized;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'tokensCount': tokensCount,
      'isReady': isReady,
      'timeline': timeline.map((TrackCard card) => card.toMap()).toList(),
      if (powerUpsInitialized) 'powerUps': powerUps.map((p) => p.name).toList(),
      if (powerUpsInitialized) 'fifthCardBonusAwarded': fifthCardBonusAwarded,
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
      powerUps: (map['powerUps'] as List<dynamic>? ?? <dynamic>[])
          .map((dynamic value) => PowerUpType.values.byName(value as String))
          .toList(),
      fifthCardBonusAwarded: map['fifthCardBonusAwarded'] as bool? ?? false,
      powerUpsInitialized: map.containsKey('powerUps'),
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
    this.rules = const GameRulesConfig(),
    this.matchStarted = false,
    this.vinylShieldActive = false,
    this.goldenDecadeActive = false,
    this.amnestyActive = false,
    this.antiqueSaleActive = false,
    this.duetPartnerId,
    this.clipExtraSeconds = 0,
    Set<String>? micStealPlayers,
    this.returnTrackToPool = false,
  }) : hostPlayerId = hostPlayerId ?? turnPlayerId,
       placedTokens = placedTokens ?? <PlacedToken>[],
       challengeResponses = challengeResponses ?? <String, bool>{},
       guessApprovals = guessApprovals ?? <String, bool>{},
       micStealPlayers = micStealPlayers ?? <String>{},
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
  GameRulesConfig rules;
  bool matchStarted;
  bool vinylShieldActive;
  bool goldenDecadeActive;
  bool amnestyActive;
  bool antiqueSaleActive;
  String? duetPartnerId;
  int clipExtraSeconds;
  final Set<String> micStealPlayers;
  bool returnTrackToPool;
  static final Random _powerUpRandom = Random.secure();

  PowerUpType _randomPowerUp() =>
      PowerUpType.values[_powerUpRandom.nextInt(PowerUpType.values.length)];

  void _initializePowerUps(PlayerState player) {
    if (!rules.enablePowerUps || player.powerUpsInitialized) return;
    player.powerUpsInitialized = true;
    player.powerUps.addAll(
      List<PowerUpType>.generate(
        rules.startingPowerUps,
        (_) => _randomPowerUp(),
      ),
    );
    if (player.timeline.length >= 5) {
      player.fifthCardBonusAwarded = true;
    }
  }

  void initializeJoiningPlayer(PlayerState player) {
    if (matchStarted) _initializePowerUps(player);
  }

  void buyPowerUp(String playerId) {
    final PlayerState? player = players[playerId];
    if (!rules.enablePowerUps ||
        !matchStarted ||
        player == null ||
        player.tokensCount < 2 ||
        status == GameStatus.gameOver) {
      throw StateError('Cannot buy a power-up.');
    }
    player.tokensCount -= 2;
    player.powerUps.add(_randomPowerUp());
  }

  void usePowerUp({
    required String playerId,
    required PowerUpType type,
    TrackCard? replacement,
    String? partnerId,
  }) {
    final PlayerState? player = players[playerId];
    if (!rules.enablePowerUps ||
        !matchStarted ||
        player == null ||
        !player.powerUps.contains(type)) {
      throw StateError('Power-up is unavailable.');
    }
    final bool active = playerId == turnPlayerId;
    final bool beforePlacement =
        status == GameStatus.playing && currentTrack != null;
    switch (type) {
      case PowerUpType.bis:
        if (!active || !beforePlacement || !rules.useMidTrack40sClip) {
          throw StateError('Bis requires an active clip.');
        }
        clipExtraSeconds += 20;
      case PowerUpType.forcedTrackSwap:
        if (active || !beforePlacement || replacement == null) {
          throw StateError('Cannot force a track change now.');
        }
        _reserveTrack(replacement);
        currentTrack = replacement;
        clipExtraSeconds = 0;
      case PowerUpType.vinylShield:
        if (!active || !beforePlacement || vinylShieldActive) {
          throw StateError('Cannot use the shield now.');
        }
        vinylShieldActive = true;
      case PowerUpType.goldenDecade:
        if (!active ||
            !beforePlacement ||
            goldenDecadeActive ||
            activePlayer.timeline.isEmpty) {
          throw StateError('Cannot use the hint now.');
        }
        goldenDecadeActive = true;
      case PowerUpType.amnesty:
        if (!active || !beforePlacement || amnestyActive) {
          throw StateError('Cannot use amnesty now.');
        }
        amnestyActive = true;
      case PowerUpType.micSteal:
        if (active ||
            status != GameStatus.challenging ||
            vinylShieldActive ||
            hasRespondedToChallenge(playerId) ||
            micStealPlayers.contains(playerId)) {
          throw StateError('Cannot use microphone steal now.');
        }
        micStealPlayers.add(playerId);
      case PowerUpType.antiqueSale:
        if (!active ||
            status != GameStatus.playing ||
            currentTrack != null ||
            antiqueSaleActive) {
          throw StateError('Cannot use the sale now.');
        }
        antiqueSaleActive = true;
      case PowerUpType.duet:
        if (!active ||
            !beforePlacement ||
            duetPartnerId != null ||
            partnerId == null ||
            partnerId == playerId ||
            !players.containsKey(partnerId)) {
          throw StateError('Cannot use duet without another player.');
        }
        duetPartnerId = partnerId;
    }
    player.powerUps.remove(type);
  }

  int? get goldenDecadeSplitIndex =>
      !goldenDecadeActive ||
          currentTrack == null ||
          activePlayer.timeline.isEmpty
      ? null
      : activePlayer.timeline.length ~/ 2;

  bool get goldenDecadeIsBeforeSplit {
    final int split = goldenDecadeSplitIndex!;
    return currentTrack!.year <= activePlayer.timeline[split].year;
  }

  void updateRules(GameRulesConfig config) {
    if (matchStarted || currentTrack != null || status != GameStatus.playing) {
      throw StateError('Rules cannot be changed after the match starts.');
    }
    if (!config.isValid) {
      throw ArgumentError('Invalid match settings.');
    }
    rules = config;
    for (final PlayerState player in players.values) {
      player.tokensCount = config.startingTokens;
    }
  }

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
      (vinylShieldActive ||
          players.keys
              .where((String id) => id != turnPlayerId)
              .every(challengeResponses.containsKey));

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
    micStealPlayers.remove(playerId);
    if (duetPartnerId == playerId) duetPartnerId = null;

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
    if (!matchStarted && rules.enablePowerUps) {
      for (final PlayerState player in players.values) {
        _initializePowerUps(player);
      }
    }
    matchStarted = true;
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
    if ((!amnestyActive && (title.trim().isEmpty || artist.trim().isEmpty)) ||
        (title.trim().isEmpty && artist.trim().isEmpty)) {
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
    clipExtraSeconds = 0;
  }

  void buyCardWithoutGuess({required TrackCard boughtCard}) {
    if (status != GameStatus.playing || currentTrack != null) {
      throw StateError('Buy card is available only before a round starts.');
    }

    final PlayerState player = activePlayer;
    final int cost = antiqueSaleActive ? 2 : 3;
    if (player.tokensCount < cost) {
      throw StateError('Not enough tokens to buy a card.');
    }

    _reserveTrack(boughtCard);
    player.tokensCount -= cost;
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
    status = rules.enableTitleArtistGuess
        ? GameStatus.guessing
        : GameStatus.challenging;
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
        vinylShieldActive ||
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

    if (challenger.tokensCount < 1 && !rules.allowChallengeWithoutTokens) {
      throw StateError('Not enough tokens for challenge.');
    }

    if (!challengeSlots().contains(targetIndex)) {
      throw StateError('Selected challenge slot is unavailable.');
    }

    if (challenger.tokensCount > 0) challenger.tokensCount -= 1;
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

    if (!activeWasCorrect && goldenDecadeActive && active.tokensCount > 0) {
      active.tokensCount -= 1;
    }
    if (activeWasCorrect) {
      _insertTrackAt(active, track, correctIndex);
      final PlayerState? partner = players[duetPartnerId];
      if (partner != null) _addTokens(partner, 1);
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
          if (micStealPlayers.contains(challenger.id)) {
            _addTokens(challenger, 1);
          }
        }
        break;
      }
      if (amnestyActive &&
          !players.values.any(
            (PlayerState p) =>
                p.timeline.any((TrackCard c) => c.id == track.id),
          )) {
        returnTrackToPool = true;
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
      'rules': rules.toMap(),
      'matchStarted': matchStarted,
      if (rules.enablePowerUps && matchStarted)
        'powerUpRound': <String, dynamic>{
          'vinylShieldActive': vinylShieldActive,
          'goldenDecadeActive': goldenDecadeActive,
          'amnestyActive': amnestyActive,
          'antiqueSaleActive': antiqueSaleActive,
          'duetPartnerId': duetPartnerId,
          'clipExtraSeconds': clipExtraSeconds,
          'micStealPlayers': micStealPlayers.toList()..sort(),
          'returnTrackToPool': returnTrackToPool,
        },
      'players': players.map(
        (String id, PlayerState player) =>
            MapEntry<String, dynamic>(id, player.toMap()),
      ),
    };
  }

  factory GameRoom.fromMap(String roomCode, Map<String, dynamic> map) {
    final Map<String, dynamic> effects =
        (map['powerUpRound'] as Map<dynamic, dynamic>? ?? <dynamic, dynamic>{})
            .cast<String, dynamic>();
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
      rules: map['rules'] == null
          ? const GameRulesConfig()
          : GameRulesConfig.fromMap(
              (map['rules'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
            ),
      matchStarted:
          map['matchStarted'] as bool? ??
          (map['currentTrack'] != null || map['status'] != 'playing'),
      vinylShieldActive: effects['vinylShieldActive'] as bool? ?? false,
      goldenDecadeActive: effects['goldenDecadeActive'] as bool? ?? false,
      amnestyActive: effects['amnestyActive'] as bool? ?? false,
      antiqueSaleActive: effects['antiqueSaleActive'] as bool? ?? false,
      duetPartnerId: effects['duetPartnerId'] as String?,
      clipExtraSeconds: effects['clipExtraSeconds'] as int? ?? 0,
      micStealPlayers:
          (effects['micStealPlayers'] as List<dynamic>? ?? <dynamic>[])
              .cast<String>()
              .toSet(),
      returnTrackToPool: effects['returnTrackToPool'] as bool? ?? false,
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
      (PlayerState player) => player.timeline.length >= rules.cardsToWin,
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
    if (returnTrackToPool && currentTrack != null) {
      usedTrackIds.remove(currentTrack!.id);
    }
    currentTrack = null;
    timeLocation = null;
    placedTokens.clear();
    challengeResponses.clear();
    _clearGuess();
    vinylShieldActive = false;
    goldenDecadeActive = false;
    amnestyActive = false;
    antiqueSaleActive = false;
    duetPartnerId = null;
    clipExtraSeconds = 0;
    micStealPlayers.clear();
    returnTrackToPool = false;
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

  void _insertTrackAt(PlayerState player, TrackCard track, int index) {
    player.timeline.insert(index, track);
    if (rules.enablePowerUps &&
        player.timeline.length == 5 &&
        !player.fifthCardBonusAwarded) {
      player.fifthCardBonusAwarded = true;
      player.powerUps.add(_randomPowerUp());
    }
  }

  void _insertTrackSorted(PlayerState player, TrackCard track) {
    final int index = _calculateInsertionIndex(player.timeline, track.year);
    _insertTrackAt(player, track, index);
  }

  static void _addTokens(PlayerState player, int amount) {
    final int nextValue = player.tokensCount + amount;
    player.tokensCount = nextValue > 5 ? 5 : nextValue;
  }
}
