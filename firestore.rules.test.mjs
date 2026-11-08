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
      host: '127.0.0.1',
      port: 8080,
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
