import fs from 'node:fs';
import process from 'node:process';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const projectId = process.argv[2] ?? process.env.GCLOUD_PROJECT ?? 'schlagier';
const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST;

initializeApp({
  projectId,
  ...(emulatorHost ? {} : { credential: applicationDefault() }),
});

const packs = [
  {
    id: 'pop-classics',
    name: 'Pop Classics',
    description: 'Ten pop hits from 1981 to 2021.',
    tracksFile: './seed-data/tracks.seed.json',
  },
  {
    id: 'polskie-przeboje',
    name: 'Polskie Przeboje',
    description: 'Twelve Polish hits from 1976 to 2010.',
    tracksFile: './seed-data/polish_hits.seed.json',
  },
];
const db = getFirestore();

let seededTracks = 0;
for (const pack of packs) {
  const tracks = JSON.parse(
    fs.readFileSync(new URL(pack.tracksFile, import.meta.url), 'utf8'),
  );
  await db.collection('trackPacks').doc(pack.id).set({
    name: pack.name,
    description: pack.description,
  });

  for (let start = 0; start < tracks.length; start += 500) {
    const batch = db.batch();
    for (const track of tracks.slice(start, start + 500)) {
      const { qrCodeData, ...trackData } = track;
      batch.set(
        db
          .collection('trackPacks')
          .doc(pack.id)
          .collection('tracks')
          .doc(track.id),
        trackData,
      );
    }
    await batch.commit();
  }
  seededTracks += tracks.length;
}

console.log(`Seeded ${seededTracks} tracks in ${packs.length} packs into ${projectId}.`);
