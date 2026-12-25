// CYCLO B8: trusted operator, create-only Firestore seed. Node 22+; no npm dependencies.
// Dry run by default. Requires gcloud ADC only for --apply.
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
const project = 'cyclo-database-5cc2d';
const manifest = JSON.parse(readFileSync(new URL('./catalogue.json', import.meta.url), 'utf8'));
const root = 'projects/' + project + '/databases/(default)';
const apply = process.argv.includes('--apply');
if (process.argv.slice(2).some(arg => arg !== '--apply')) throw Error('Usage: node scripts/seed_catalogue.mjs [--apply]');
const allowed = {materials: /^MAT-\d{3}$/, recycling_centres: /^CTR-\d{3}$/, vouchers: /^VCH-\d{3}$/};
const keys = new Set();
for (const doc of manifest) {
  const key = doc.collection + '/' + doc.id;
  if (!Object.hasOwn(allowed, doc.collection) || !allowed[doc.collection].test(doc.id) || keys.has(key)) throw Error('Invalid or duplicate seed path: ' + key);
  keys.add(key);
}
if (manifest.length !== 18) throw Error('Expected 18 seed documents');
console.log('Project: ' + project + ' | Database: (default) | Mode: ' + (apply ? 'CREATE ONLY' : 'DRY RUN'));
if (!apply) {
  for (const doc of manifest) console.log('PLAN ' + doc.collection + '/' + doc.id + ' — ' + doc.data.name);
  console.log('18 documents planned. No network requests or writes made.');
  process.exit(0);
}
if (process.env.FIRESTORE_EMULATOR_HOST) throw Error('Unset FIRESTORE_EMULATOR_HOST before live seed.');
// Windows gcloud is a .cmd launcher; use a fixed command with no user input.
const auth = spawnSync('gcloud', ['auth', 'application-default', 'print-access-token'], { encoding: 'utf8', shell: process.platform === 'win32' });
if (auth.error || auth.status !== 0 || !auth.stdout?.trim()) throw Error('gcloud ADC token unavailable. Run gcloud auth application-default login first.');
const token = auth.stdout.trim();
function value(v) {
  if (v === null) return {nullValue: null};
  if (typeof v === 'string') return {stringValue: v};
  if (typeof v === 'boolean') return {booleanValue: v};
  if (Number.isInteger(v)) return {integerValue: String(v)};
  if (typeof v === 'number' && Number.isFinite(v)) return {doubleValue: v};
  if (Array.isArray(v)) return {arrayValue: {values: v.map(value)}};
  throw Error('Unsupported seed field type');
}
let created = 0, skipped = 0;
for (const doc of manifest) {
  const path = doc.collection + '/' + doc.id;
  const fields = Object.fromEntries(Object.entries(doc.data).map(([k,v])=>[k,value(v)]));
  const response = await fetch('https://firestore.googleapis.com/v1/' + root + '/documents:commit', {
    method: 'POST',
    headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'},
    body: JSON.stringify({writes: [{
      update: {name: root + '/documents/' + path, fields},
      currentDocument: {exists: false},
      updateTransforms: [
        {fieldPath: 'created_at', setToServerValue: 'REQUEST_TIME'},
        {fieldPath: 'updated_at', setToServerValue: 'REQUEST_TIME'}
      ]
    }]})
  });
  const result = await response.json();
  if (response.ok) { created++; console.log('CREATED ' + path); continue; }
  if (result.error?.status === 'ALREADY_EXISTS' || result.error?.status === 'FAILED_PRECONDITION') {
    // Verify existence before classifying a failed precondition as a harmless skip.
    const check = await fetch('https://firestore.googleapis.com/v1/' + root + '/documents/' + path, {headers: {Authorization: 'Bearer ' + token}});
    if (check.ok) { skipped++; console.log('SKIPPED existing ' + path); continue; }
  }
  throw Error('Seed stopped at ' + path + ': HTTP ' + response.status + ' ' + (result.error?.status ?? 'UNKNOWN') + '. Previously created documents remain; rerun safely after resolving.');
}
console.log('Complete: created=' + created + ', skipped=' + skipped + ', total=' + (created+skipped));
