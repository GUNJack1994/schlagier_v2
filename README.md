# Schlagier

Schlagier is a multiplayer music timeline game built with Flutter, Firebase
Authentication, and Cloud Firestore. Players place tracks by release year,
challenge placements with tokens, and play together in realtime rooms.

## Project Structure

```text
lib/
	main.dart                         App entry point and root widget
	firebase_options.dart             FlutterFire-generated platform config
	src/
		core/config/                    Firebase initialization and emulator setup
		data/remote/                    Firestore-backed data access
		features/
			game/domain/                  Game and player models
			game/presentation/            Room lobby and game board screens
			lobby/presentation/           Room entry screen
			music/domain/                 Music and YouTube parsing
			music/presentation/           Scanner and playback screens
test/                               Flutter tests
tool/
	seed-data/                        Starter track-pack JSON data
	*.mjs, *.dart                     Development and data import scripts
```

Platform folders (`android`, `ios`, `web`, `windows`, `linux`, and `macos`)
contain Flutter platform runners and configuration.

On Android and iOS, the app requests landscape and immersive fullscreen.
iPad multitasking is disabled so iOS can enforce the orientation. Android
desktop windowing can still show its system caption bar, and system UI can
temporarily appear for gestures or text input.

## Local game

Select **GRA LOKALNA** from the main menu and grant camera access to scan a
physical card. Cards must contain an HTTP(S) YouTube link with a valid video ID
in the `v` query parameter, a shorts/embed path, or a youtu.be path. The track
opens in the same player as online games; return from the player to scan
another card. Android and iOS camera permissions are configured. The scanner
plugin does not support desktop Linux or Windows. Playback requires an
internet connection and can be restricted by YouTube or device autoplay
policies.

## Firebase Setup

This project now contains Firestore security rules and Firebase CLI config files:

- `firestore.rules`
- `firestore.indexes.json`
- `firebase.json`

### 1. Configure FlutterFire

Run in project root:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

The command generates `lib/firebase_options.dart` and configures platforms.

### 2. Enable Auth + Firestore

In Firebase Console:

- Enable **Authentication** with **Anonymous** provider.
- Create **Cloud Firestore** in production mode.

### 3. Deploy Firestore Rules

Install Firebase CLI and log in:

```bash
npm install -g firebase-tools
firebase login
```

Initialize project ID (or use `--project` in deploy command):

```bash
firebase use --add
```

Deploy rules and indexes:

```bash
firebase deploy --only firestore:rules,firestore:indexes
```

### 4. Data Model

Room documents are stored under:

- `rooms/{roomCode}`

Track packs and their tracks are stored under:

- `trackPacks/{packId}`
- `trackPacks/{packId}/tracks/{trackId}`

Main fields:

- `turnPlayerId`
- `currentTrack`
- `timeLocation`
- `placedTokens`
- `players`

Music catalog documents contain:

- `id`
- `year`
- `title`
- `artist`
- `youtubeId`
- `qrCodeData`

The app reads the catalog from Firestore after anonymous sign-in. The host
selects a pack in the lobby, and the game deals tracks from that pack. The
current track is stored in the room document as `currentTrack`.

The host can set match rules in the lobby; other players can view changes
there. The settings determine the winning card count, starting tokens,
title/artist guessing, challenges without tokens, and an optional 30-second
clip starting at 40 seconds. Deploy the updated Firestore rules before using
these settings online. All players should update their app: older clients may
still apply a legacy turn timer or ignore the clip setting. The physical
card scanner remains a playback-only local mode and does not apply match rules.

The host can enable power-ups and choose 0–3 random starting items per player.
Each player earns one additional random item on reaching five timeline cards,
once per match. The in-game shop exchanges two tokens for a random item.
The game's rules screen describes the eight available items and their effects.
During a match, open the power-up panel to view an owned item's information or
the shop's possible random items; use the info button or long-press an item.
The table's Details dialog also includes a scrollable power-up reference.

Track lists are stored as Firestore packs. Each pack is a document at
`trackPacks/{packId}` with a `name` and optional `description`; its cards are
stored in `trackPacks/{packId}/tracks/{trackId}`. After all players mark
themselves ready, the host selects a pack in the lobby. The app deals unique
starting cards from that pack and uses only that pack for the rest of the game.
Add a new pack by creating its metadata document and track subcollection, then
run the seed script or add a dedicated importer for its cards.

To import the starter catalog into the cloud project, authenticate the
Firebase Admin SDK with Google Cloud Application Default Credentials and run:

```bash
npm install
gcloud auth application-default login
npm run seed:tracks -- schlagier
```

Alternatively, set `GOOGLE_APPLICATION_CREDENTIALS` to a service-account JSON
file before running the seed command. The script creates or updates the starter
packs and their track documents, so it can be run again to refresh the same
seed data.

For local development, start the emulator and set
`FIRESTORE_EMULATOR_HOST=127.0.0.1:8080` before running the same command. In
that mode no cloud credentials are used.

Rules enforce:

- authenticated access only,
- authenticated room reads (the room code acts as the invite),
- valid room schema,
- safe player membership transition (member update or self-join),
- no client-side deletes of room documents.

### 5. Run Firestore Rules Tests (Emulator)

Rules tests are stored in `firestore.rules.test.mjs` and run against the
Firestore Emulator.

Requirements:

- Node.js and npm
- Firebase CLI
- JDK 21+ (required by current firebase-tools emulator runtime)

Install test dependencies:

```bash
npm install
```

Run rules tests:

```bash
npm run test:rules
```

The script starts Firestore Emulator, runs rule unit tests, and shuts down
automatically.

### 6. Flutter Coverage Threshold

CI also enforces a minimum Flutter line coverage threshold.

Run coverage locally:

```bash
npm run test:flutter:coverage
```

Check threshold (currently `30%`):

```bash
npm run check:coverage
```

Threshold logic is implemented in `tool/check_coverage.dart`.

## Run Locally

Install Flutter dependencies and launch the app:

```bash
flutter pub get
flutter run
```

To use the local Firebase Emulator Suite, start the Auth and Firestore
emulators, then launch with:

```bash
flutter run --dart-define=USE_FIREBASE_EMULATOR=true
```

See [Firebase Setup](#firebase-setup) for emulator and project configuration.

## Verification

Run Flutter tests and static analysis:

```bash
flutter test
flutter analyze
```

Firestore rules tests and the coverage threshold are described in the sections
above and can be run with `npm run test:rules` and
`npm run test:flutter:coverage`.
