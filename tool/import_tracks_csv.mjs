// Imports tracks from a CSV file into trackPacks/{packId}/tracks in Firestore.
//
// Usage:
//   node tool/import_tracks_csv.mjs <csvFile> <packId> [packName] [packDescription]
//
// Env vars:
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080  -> target the local emulator instead of production
//   GCLOUD_PROJECT=schlagier                -> Firebase project id (defaults to "schlagier")
//
// Expected CSV columns (order-independent, comma or semicolon delimited): id,year,title,artist,youtubeId,qrCodeData
// Polish aliases are also recognized: Rok=year, Tytul/Tytuł=title, Wykonawca=artist, URL/Link=youtubeId
// - id is optional; a slug is generated from year/title/artist when omitted.
// - qrCodeData is optional; it defaults to the youtubeId value when omitted.
import fs from 'node:fs';
import process from 'node:process';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const [, , csvPath, packId, packName, packDescription] = process.argv;

if (!csvPath || !packId) {
  console.error(
    'Usage: node tool/import_tracks_csv.mjs <csvFile> <packId> [packName] [packDescription]',
  );
  process.exit(1);
}

function parseCsv(text, delimiter) {
  const rows = [];
  let row = [];
  let field = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i += 1) {
    const char = text[i];

    if (inQuotes) {
      if (char === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        field += char;
      }
      continue;
    }

    if (char === '"') {
      inQuotes = true;
    } else if (char === delimiter) {
      row.push(field);
      field = '';
    } else if (char === '\n' || char === '\r') {
      if (char === '\r' && text[i + 1] === '\n') i += 1;
      row.push(field);
      field = '';
      if (row.some((value) => value.trim() !== '')) rows.push(row);
      row = [];
    } else {
      field += char;
    }
  }
  if (field !== '' || row.length > 0) {
    row.push(field);
    if (row.some((value) => value.trim() !== '')) rows.push(row);
  }

  if (rows.length === 0) return [];
  const header = rows[0].map((column) => normalizeHeader(column.trim()));
  return rows.slice(1).map((values) => {
    const record = {};
    header.forEach((column, index) => {
      record[column] = (values[index] ?? '').trim();
    });
    return record;
  });
}

function stripDiacritics(value) {
  // "ł" doesn't decompose under NFKD, so replace it explicitly before stripping combining marks.
  return value
    .replace(/ł/g, 'l')
    .replace(/Ł/g, 'L')
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '');
}

const HEADER_ALIASES = {
  id: 'id',
  year: 'year',
  rok: 'year',
  title: 'title',
  tytul: 'title',
  artist: 'artist',
  wykonawca: 'artist',
  youtubeid: 'youtubeId',
  url: 'youtubeId',
  link: 'youtubeId',
  qrcodedata: 'qrCodeData',
  qrcode: 'qrCodeData',
};

function normalizeHeader(column) {
  const key = stripDiacritics(column).toLowerCase().replace(/[^a-z0-9]/g, '');
  return HEADER_ALIASES[key] ?? column;
}

function slugify(value) {
  return stripDiacritics(value)
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/(^-|-$)/g, '');
}

const rawCsvText = fs.readFileSync(csvPath, 'utf8').replace(/^\uFEFF/, '');
const headerLine = rawCsvText.split(/\r?\n/, 1)[0] ?? '';
const delimiter = (headerLine.match(/;/g)?.length ?? 0) > (headerLine.match(/,/g)?.length ?? 0)
  ? ';'
  : ',';
const records = parseCsv(rawCsvText, delimiter);

const seenIds = new Map();
const tracks = records.map((record) => {
  const year = Number.parseInt(record.year, 10);
  const title = record.title?.trim();
  const artist = record.artist?.trim();
  const youtubeId = record.youtubeId?.trim();

  if (!title || !artist || !youtubeId || Number.isNaN(year)) {
    throw new Error(
      `Invalid CSV row (requires year, title, artist, youtubeId): ${JSON.stringify(record)}`,
    );
  }

  let id = record.id?.trim() || `track-${year}-${slugify(`${title}-${artist}`)}`;
  const priorCount = seenIds.get(id) ?? 0;
  seenIds.set(id, priorCount + 1);
  if (priorCount > 0) id = `${id}-${priorCount + 1}`;

  const qrCodeData = record.qrCodeData?.trim() || youtubeId;

  return { id, year, title, artist, youtubeId, qrCodeData };
});

const projectId = process.env.GCLOUD_PROJECT ?? 'schlagier';
const emulatorHost = process.env.FIRESTORE_EMULATOR_HOST;

initializeApp({
  projectId,
  ...(emulatorHost ? {} : { credential: applicationDefault() }),
});

const db = getFirestore();

await db
  .collection('trackPacks')
  .doc(packId)
  .set({ name: packName || packId, description: packDescription || '' });

for (let start = 0; start < tracks.length; start += 500) {
  const batch = db.batch();
  for (const track of tracks.slice(start, start + 500)) {
    // MusicCatalogService.loadTracks() queries orderBy('id'), so the id must also be stored as a field.
    batch.set(db.collection('trackPacks').doc(packId).collection('tracks').doc(track.id), track);
  }
  await batch.commit();
}

console.log(`Imported ${tracks.length} tracks into trackPacks/${packId} on project ${projectId}.`);
