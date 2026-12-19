import fs from 'node:fs';
import test from 'node:test';

import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  setDoc,
  Timestamp,
  updateDoc,
} from 'firebase/firestore';

const PROJECT_ID = 'schlagier-rules-test';
const ROOM_CODE = 'ROOM1';
const ROOM_PATH = `rooms/${ROOM_CODE}`;
const [emulatorHost, emulatorPort] = (process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080').split(':');

const baseTrack = {
  id: 't1',
  year: 2005,
  title: 'Song',
  artist: 'Artist',
  youtubeId: null,
};

const baseRoom = {
  status: 'challenging',
  turnPlayerId: 'alice',
  hostPlayerId: 'alice',
  currentTrack: baseTrack,
  timeLocation: 1,
  placedTokens: [],
  challengeResponses: {},
  guessedTitle: null,
  guessedArtist: null,
  guessApprovals: {},
  usedTrackIds: ['t1', 'a-1', 'b-1'],
  selectedPackId: null,
  selectedPackName: null,
  expiresAt: null,
  players: {
    alice: {
      id: 'alice',
      name: 'Alice',
      tokensCount: 2,
      isReady: true,
      timeline: [
        {
          id: 'a-1',
          year: 1995,
          title: 'Wonderwall',
          artist: 'Oasis',
          youtubeId: null,
        },
      ],
    },
    bob: {
      id: 'bob',
      name: 'Bob',
      tokensCount: 2,
      isReady: false,
      timeline: [
        {
          id: 'b-1',
          year: 2001,
          title: 'Ms. Jackson',
          artist: 'Outkast',
          youtubeId: null,
        },
      ],
    },
  },
};

function lobbyRoomWithThreePlayers() {
  const room = clone(baseRoom);
  room.status = 'playing';
  room.currentTrack = null;
  room.timeLocation = null;
  room.placedTokens = [];
  room.players.bob.isReady = true;
  room.players.charlie = {
    id: 'charlie',
    name: 'Charlie',
    tokensCount: 2,
    isReady: false,
    timeline: [],
  };
  return room;
}

let testEnv;

function clone(value) {
  return JSON.parse(JSON.stringify(value));
}

async function seedRoom(data = baseRoom) {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, ROOM_PATH), clone(data));
  });
}

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync('firestore.rules', 'utf8'),
      host: emulatorHost,
      port: Number(emulatorPort),
    },
  });
});

test.after(async () => {
  await testEnv.cleanup();
});

test('deny read for unauthenticated user', async () => {
  await seedRoom();
  const db = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, ROOM_PATH)));
});

test('allow read for room member', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('alice').firestore();
  await assertSucceeds(getDoc(doc(db, ROOM_PATH)));
});

test('allow read for authenticated non-member (room code is the invite)', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('charlie').firestore();
  await assertSucceeds(getDoc(doc(db, ROOM_PATH)));
});

test('allow active player to change critical round fields', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('alice').firestore();
  const next = clone(baseRoom);
  next.status = 'playing';
  next.currentTrack = null;
  next.timeLocation = null;
  next.placedTokens = [];
  next.turnPlayerId = 'bob';
  next.players.alice.tokensCount = 3;

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow active player to reveal card before guess review', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('alice').firestore();
  const next = clone(baseRoom);
  next.status = 'guessReview';
  next.guessedTitle = 'Song';
  next.guessedArtist = 'Artist';

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow active player to set expiry when the game ends', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('alice').firestore();
  const next = clone(baseRoom);
  next.status = 'gameOver';
  next.expiresAt = Timestamp.now();

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow non-active player to finalize an accepted guess', async () => {
  const room = clone(baseRoom);
  room.status = 'guessReview';
  room.guessedTitle = 'Song';
  room.guessedArtist = 'Artist';
  room.challengeResponses.bob = false;
  room.placedTokens = [];
  await seedRoom(room);
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(room);
  next.status = 'playing';
  next.turnPlayerId = 'bob';
  next.currentTrack = null;
  next.timeLocation = null;
  next.placedTokens = [];
  next.challengeResponses = {};
  next.guessedTitle = null;
  next.guessedArtist = null;
  next.guessApprovals = {};
  next.players.alice.tokensCount = 3;

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny non-active player changing status', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();
  await assertFails(updateDoc(doc(db, ROOM_PATH), { status: 'playing' }));
});

test('allow non-active player to place valid challenge token', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(baseRoom);
  next.players.bob.tokensCount = 1;
  next.players.bob.isReady = false;
  next.placedTokens.push({ playerId: 'bob', targetIndex: 0 });
  next.challengeResponses.bob = true;

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny non-active player if token playerId mismatches requester', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(baseRoom);
  next.players.bob.tokensCount = 1;
  next.players.bob.isReady = false;
  next.placedTokens.push({ playerId: 'alice', targetIndex: 0 });
  next.challengeResponses.bob = true;

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny non-active player challenge with out-of-range index', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(baseRoom);
  next.players.bob.tokensCount = 1;
  next.players.bob.isReady = false;
  next.placedTokens.push({ playerId: 'bob', targetIndex: 5 });
  next.challengeResponses.bob = true;

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow self-join with exactly one added player and no core changes', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('charlie').firestore();

  const next = clone(baseRoom);
  next.players.charlie = {
    id: 'charlie',
    name: 'Charlie',
    tokensCount: 2,
    isReady: false,
    timeline: [],
  };

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny self-join when changing core fields', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('charlie').firestore();

  const next = clone(baseRoom);
  next.players.charlie = {
    id: 'charlie',
    name: 'Charlie',
    tokensCount: 2,
    isReady: false,
    timeline: [],
  };
  next.status = 'playing';

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny self-join when requester player id differs from auth uid', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('charlie').firestore();

  const next = clone(baseRoom);
  next.players.charlie = {
    id: 'not-charlie',
    name: 'Charlie',
    tokensCount: 2,
    isReady: false,
    timeline: [],
  };

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny self-join when requester does not start with 2 tokens', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('charlie').firestore();

  const next = clone(baseRoom);
  next.players.charlie = {
    id: 'charlie',
    name: 'Charlie',
    tokensCount: 3,
    isReady: false,
    timeline: [],
  };

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny deleting room document for regular member case', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('alice').firestore();
  await assertFails(deleteDoc(doc(db, ROOM_PATH)));
});

test('allow member toggling own ready status only', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(baseRoom);
  next.players.bob.isReady = true;

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny ready toggle when changing another player payload', async () => {
  await seedRoom();
  const db = testEnv.authenticatedContext('bob').firestore();

  const next = clone(baseRoom);
  next.players.bob.isReady = true;
  next.players.alice.isReady = false;

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow non-host self leave in lobby before game start', async () => {
  const seeded = lobbyRoomWithThreePlayers();
  await seedRoom(seeded);
  const db = testEnv.authenticatedContext('charlie').firestore();

  const next = clone(seeded);
  delete next.players.charlie;

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow host self leave with host and turn transfer', async () => {
  const seeded = lobbyRoomWithThreePlayers();
  await seedRoom(seeded);
  const db = testEnv.authenticatedContext('alice').firestore();

  const next = clone(seeded);
  delete next.players.alice;
  next.hostPlayerId = 'bob';
  next.turnPlayerId = 'bob';

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('deny host self leave without valid host transfer', async () => {
  const seeded = lobbyRoomWithThreePlayers();
  await seedRoom(seeded);
  const db = testEnv.authenticatedContext('alice').firestore();

  const next = clone(seeded);
  delete next.players.alice;

  await assertFails(updateDoc(doc(db, ROOM_PATH), next));
});

test('allow active player self leave during round when room resets state', async () => {
  const seeded = clone(baseRoom);
  seeded.players.charlie = {
    id: 'charlie',
    name: 'Charlie',
    tokensCount: 2,
    isReady: true,
    timeline: [],
  };
  await seedRoom(seeded);
  const db = testEnv.authenticatedContext('alice').firestore();

  const next = clone(seeded);
  delete next.players.alice;
  next.status = 'playing';
  next.currentTrack = null;
  next.timeLocation = null;
  next.placedTokens = [];
  next.hostPlayerId = 'bob';
  next.turnPlayerId = 'bob';

  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
});

test('keep room document when requester is last human player', async () => {
  const room = clone(baseRoom);
  room.status = 'playing';
  room.currentTrack = null;
  room.timeLocation = null;
  room.placedTokens = [];
  delete room.players.bob;
  await seedRoom(room);

  const db = testEnv.authenticatedContext('alice').firestore();
  const next = clone(room);
  delete next.players.alice;
  await assertSucceeds(updateDoc(doc(db, ROOM_PATH), next));
  await assertSucceeds(getDoc(doc(db, ROOM_PATH)));
});

const customRules = {
  cardsToWin: 15,
  startingTokens: 0,
  useMidTrack40sClip: true,
  enableTitleArtistGuess: false,
  allowChallengeWithoutTokens: true,
};

test('only host can change rules before the match starts', async () => {
  const room = lobbyRoomWithThreePlayers();
  room.matchStarted = false;
  room.turnStartedAt = null;
  await seedRoom(room);
  const alice = testEnv.authenticatedContext('alice').firestore();
  const bob = testEnv.authenticatedContext('bob').firestore();
  await assertFails(updateDoc(doc(bob, ROOM_PATH), { rules: customRules }));
  const updatedPlayers = clone(room.players);
  for (const player of Object.values(updatedPlayers)) player.tokensCount = 0;
  await assertSucceeds(updateDoc(doc(alice, ROOM_PATH), {
    rules: customRules,
    players: updatedPlayers,
  }));
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await updateDoc(doc(ctx.firestore(), ROOM_PATH), { matchStarted: true });
  });

  await assertFails(updateDoc(doc(alice, ROOM_PATH), {
    rules: { ...customRules, cardsToWin: 5 },
  }));
});

test('legacy timed rooms accept placements after the old deadline', async () => {
  const room = lobbyRoomWithThreePlayers();
  room.rules = { ...customRules, turnTimeLimitSeconds: 30 };
  delete room.rules.useMidTrack40sClip;
  room.matchStarted = true;
  room.currentTrack = baseTrack;
  room.turnStartedAt = Timestamp.fromMillis(Date.now() - 31000);
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), ROOM_PATH), room);
  });
  const alice = testEnv.authenticatedContext('alice').firestore();
  await assertSucceeds(updateDoc(doc(alice, ROOM_PATH), {
    status: 'challenging',
    timeLocation: 1,
  }));
});

test('clip setting must be boolean', async () => {
  const room = lobbyRoomWithThreePlayers();
  await seedRoom(room);
  const alice = testEnv.authenticatedContext('alice').firestore();
  await assertFails(updateDoc(doc(alice, ROOM_PATH), {
    rules: { ...customRules, useMidTrack40sClip: 'yes' },
  }));
});

test('a guest can finish a winning round by reviewing the guess', async () => {
  const room = clone(baseRoom);
  room.rules = { ...customRules, cardsToWin: 5 };
  room.matchStarted = true;
  room.turnStartedAt = null;
  room.status = 'guessReview';
  room.guessedTitle = 'Song';
  room.guessedArtist = 'Artist';
  room.players.alice.timeline = Array.from({ length: 5 }, (_, i) => ({
    ...baseTrack,
    id: `winning-${i}`,
  }));
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const players = clone(room.players);
  players.alice.tokensCount += 1;
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), {
    status: 'gameOver',
    currentTrack: null,
    timeLocation: null,
    placedTokens: [],
    challengeResponses: {},
    guessedTitle: null,
    guessedArtist: null,
    guessApprovals: {},
    players,
    expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
  }));
});

test('join and challenge respect configured starting tokens', async () => {
  const room = clone(baseRoom);
  room.rules = customRules;
  room.matchStarted = true;
  room.turnStartedAt = null;
  room.players.bob.tokensCount = 0;
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const next = clone(room);
  next.placedTokens.push({ playerId: 'bob', targetIndex: 0 });
  next.challengeResponses.bob = true;
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), next));

  const charlie = testEnv.authenticatedContext('charlie').firestore();
  next.players.charlie = {
    id: 'charlie', name: 'Charlie', tokensCount: 0, isReady: false, timeline: [],
  };
  await assertSucceeds(updateDoc(doc(charlie, ROOM_PATH), next));
});

function powerUpRoom() {
  const room = clone(baseRoom);
  room.rules = { ...customRules, enablePowerUps: true, startingPowerUps: 1 };
  room.matchStarted = true;
  room.powerUpRound = {
    vinylShieldActive: false, goldenDecadeActive: false, amnestyActive: false,
    antiqueSaleActive: false, duetPartnerId: null, clipExtraSeconds: 0,
    micStealPlayers: [], returnTrackToPool: false,
  };
  for (const player of Object.values(room.players)) {
    player.powerUps = [];
    player.fifthCardBonusAwarded = false;
  }
  return room;
}

test('power-up purchases spend tokens and cannot modify another player', async () => {
  const room = powerUpRoom();
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const players = clone(room.players);
  players.bob.tokensCount -= 2;
  players.bob.powerUps.push('bis');
  const forged = clone(players);
  forged.alice.tokensCount = 5;
  await assertFails(updateDoc(doc(bob, ROOM_PATH), { players: forged }));
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), { players }));
  players.bob.powerUps.push('duet');
  await assertFails(updateDoc(doc(bob, ROOM_PATH), { players }));
});

test('non-active player may use mic steal only before challenging', async () => {
  const room = powerUpRoom();
  room.players.bob.powerUps = ['micSteal'];
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const players = clone(room.players);
  players.bob.powerUps = [];
  const effects = { ...room.powerUpRound, micStealPlayers: ['bob'] };
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), {
    players, powerUpRound: effects,
  }));
  await assertFails(updateDoc(doc(bob, ROOM_PATH), {
    powerUpRound: { ...effects, vinylShieldActive: true },
  }));
});

test('forced swap consumes the power-up and replaces only the current track', async () => {
  const room = powerUpRoom();
  room.status = 'playing';
  room.timeLocation = null;
  room.players.bob.powerUps = ['forcedTrackSwap'];
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const players = clone(room.players);
  players.bob.powerUps = [];
  const newTrack = { ...baseTrack, id: 'new-track' };
  await assertFails(updateDoc(doc(bob, ROOM_PATH), {
    players, currentTrack: newTrack,
    usedTrackIds: [...room.usedTrackIds, 'new-track'],
    powerUpRound: { ...room.powerUpRound, vinylShieldActive: true },
  }));
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), {
    players, currentTrack: newTrack,
    usedTrackIds: [...room.usedTrackIds, 'new-track'],
  }));
});

test('vinyl shield prevents challenge writes', async () => {
  const room = powerUpRoom();
  room.powerUpRound.vinylShieldActive = true;
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const next = clone(room);
  next.players.bob.tokensCount -= 1;
  next.placedTokens.push({ playerId: 'bob', targetIndex: 0 });
  next.challengeResponses.bob = true;
  await assertFails(updateDoc(doc(bob, ROOM_PATH), next));
});

test('a guest can finalize amnesty without changing unrelated tracks or effects', async () => {
  const room = powerUpRoom();
  room.status = 'guessReview';
  room.guessedTitle = 'Song';
  room.guessedArtist = '';
  room.powerUpRound.amnestyActive = true;
  room.powerUpRound.returnTrackToPool = true;
  await seedRoom(room);
  const bob = testEnv.authenticatedContext('bob').firestore();
  const next = clone(room);
  next.status = 'playing';
  next.turnPlayerId = 'bob';
  next.currentTrack = null;
  next.timeLocation = null;
  next.guessedTitle = null;
  next.guessedArtist = null;
  next.players.alice.tokensCount += 1;
  next.usedTrackIds = room.usedTrackIds.filter((id) => id !== baseTrack.id);
  next.powerUpRound = { ...powerUpRoom().powerUpRound };
  const forged = clone(next);
  forged.usedTrackIds = [];
  await assertFails(updateDoc(doc(bob, ROOM_PATH), forged));
  await assertSucceeds(updateDoc(doc(bob, ROOM_PATH), next));
});

test('joining a started match gets only the configured inventory', async () => {
  const room = powerUpRoom();
  await seedRoom(room);
  const charlie = testEnv.authenticatedContext('charlie').firestore();
  const next = clone(room);
  next.players.charlie = {
    id: 'charlie', name: 'Charlie', tokensCount: 0, isReady: false, timeline: [],
    powerUps: ['bis'], fifthCardBonusAwarded: false,
  };
  const forged = clone(next);
  forged.powerUpRound.vinylShieldActive = true;
  await assertFails(updateDoc(doc(charlie, ROOM_PATH), forged));
  await assertSucceeds(updateDoc(doc(charlie, ROOM_PATH), next));
});
