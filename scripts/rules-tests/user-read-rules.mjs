// D5.5: local-only query authorization tests using populated fixtures.
// These fixtures validate query boundaries, not full application schema.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDoc, getDocs, setDoc, query, where, orderBy, Timestamp } from 'firebase/firestore';

const projectId = 'demo-cyclo-c8';
const host = '127.0.0.1';
const port = 8088;
if (process.env.FIRESTORE_EMULATOR_HOST !== host + ':' + port) {
  throw new Error('Refusing to run outside designated local emulator.');
}
const env = await initializeTestEnvironment({
  projectId,
  firestore: {host, port, rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8')},
});
let passed = 0, failed = 0;
const dbFor = uid => env.authenticatedContext(uid, {email: uid + '@example.com'}).firestore();
const records = (db, uid) => query(collection(db, 'records'),
  where('user_id', '==', uid), where('is_deleted', '==', false), orderBy('created_at', 'desc'));
const notifications = (db, recipient) => query(collection(db, 'notifications'),
  where('recipient_uid', '==', recipient), orderBy('created_at', 'desc'));
const redemptions = (db, uid) => query(collection(db, 'redemptions'),
  where('user_id', '==', uid), orderBy('redeemed_at', 'desc'));
const states = (db, uid) => collection(db, 'users', uid, 'notification_states');
async function ids(q, expected) {
  const result = await assertSucceeds(getDocs(q));
  assert.deepEqual(result.docs.map(d => d.id), expected);
}
async function check(id, description, operation) {
  try { await operation(); passed++; console.log('PASS ' + id + ' — ' + description); }
  catch (e) { failed++; console.error('FAIL ' + id + ' — ' + description + ': ' + e.message); }
}
try {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    const t = Timestamp.fromMillis(1798156800000);
    const later = Timestamp.fromMillis(1798156801000);
    const fixtures = [
      ['records/alice-old', {user_id:'alice',is_deleted:false,created_at:t}],
      ['records/alice-new', {user_id:'alice',is_deleted:false,created_at:later}],
      ['records/alice-deleted', {user_id:'alice',is_deleted:true,created_at:later}],
      ['records/bob-record', {user_id:'bob',is_deleted:false,created_at:t}],
      ['notifications/alice-notice', {recipient_uid:'alice',created_at:t}],
      ['notifications/bob-notice', {recipient_uid:'bob',created_at:t}],
      ['notifications/broadcast', {recipient_uid:null,created_at:later}],
      ['users/alice/notification_states/broadcast', {is_read:true,is_hidden:false}],
      ['users/bob/notification_states/broadcast', {is_read:false,is_hidden:true}],
      ['redemptions/alice-old', {user_id:'alice',redeemed_at:t}],
      ['redemptions/alice-new', {user_id:'alice',redeemed_at:later}],
      ['redemptions/bob-redemption', {user_id:'bob',redeemed_at:t}],
      ['admins/active-admin', {is_active:true}],
    ];
    for (const [path, data] of fixtures) await setDoc(doc(db,path),data);
  });
  const alice = dbFor('alice');
  const bob = dbFor('bob');
  const anon = env.unauthenticatedContext().firestore();
  const admin = dbFor('active-admin');
  await check('D5Q-01','Owner record query excludes deleted records, newest first',
    ()=>ids(records(alice,'alice'),['alice-new','alice-old']));
  await check('D5Q-02','Unscoped record listing denied',()=>assertFails(getDocs(collection(alice,'records'))));
  await check('D5Q-03','Foreign record query denied',()=>assertFails(getDocs(records(alice,'bob'))));
  await check('D5Q-04','Soft-deleted own record read denied',()=>assertFails(getDoc(doc(alice,'records','alice-deleted'))));
  await check('D5Q-05','Owner-only record filter without deletion filter denied',
    ()=>assertFails(getDocs(query(collection(alice,'records'),where('user_id','==','alice')))));
  await check('D5Q-06','Personal notification query returns only own message',
    ()=>ids(notifications(alice,'alice'),['alice-notice']));
  await check('D5Q-07','Null recipient broadcast query allowed for both users',async()=>{
    await ids(notifications(alice,null),['broadcast']);
    await ids(notifications(bob,null),['broadcast']);
  });
  await check('D5Q-08','Unscoped notification listing denied',()=>assertFails(getDocs(collection(alice,'notifications'))));
  await check('D5Q-09','Foreign personal notification query denied',()=>assertFails(getDocs(notifications(alice,'bob'))));
  await check('D5Q-10','Own notification state read remains independent',async()=>{
    const a=await assertSucceeds(getDocs(states(alice,'alice')));
    const b=await assertSucceeds(getDocs(states(bob,'bob')));
    assert.equal(a.docs.length,1); assert.equal(b.docs.length,1);
    assert.equal(a.docs[0].data().is_read,true);
    assert.equal(b.docs[0].data().is_hidden,true);
  });
  await check('D5Q-11','Foreign notification state listing denied',()=>assertFails(getDocs(states(alice,'bob'))));
  await check('D5Q-12','Owner redemption history sorted newest first',
    ()=>ids(redemptions(alice,'alice'),['alice-new','alice-old']));
  await check('D5Q-13','Unscoped redemption listing denied',()=>assertFails(getDocs(collection(alice,'redemptions'))));
  await check('D5Q-14','Foreign redemption query denied',()=>assertFails(getDocs(redemptions(alice,'bob'))));
  await check('D5Q-15','Active admin can query non-deleted records across users',async()=>{
    const result=await assertSucceeds(getDocs(query(collection(admin,'records'),where('is_deleted','==',false))));
    assert.deepEqual(result.docs.map(d=>d.id).sort(),['alice-new','alice-old','bob-record']);
  });
  await check('D5Q-16','Anonymous broadcast query denied',()=>assertFails(getDocs(notifications(anon,null))));
  console.log('D5 QUERY SUMMARY: ' + passed + ' passed, ' + failed + ' failed, 16 total');
  if (failed || passed!==16) process.exitCode=1;
} finally {
  try { await env.clearFirestore(); } finally { await env.cleanup(); }
}
