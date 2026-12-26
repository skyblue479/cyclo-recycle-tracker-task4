// D6.4: local-only admin authorization regression using populated fixtures.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDocFromServer, getDocsFromServer, setDoc, updateDoc, query, where, orderBy, Timestamp } from 'firebase/firestore';

const host = '127.0.0.1', port = 8088, projectId = 'demo-cyclo-c8';
if (process.env.FIRESTORE_EMULATOR_HOST !== host + ':' + port) {
  throw new Error('Refusing to run outside designated local emulator.');
}
const env = await initializeTestEnvironment({
  projectId, firestore: {host, port, rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8')},
});
let passed = 0, failed = 0;
const dbFor = uid => env.authenticatedContext(uid, {email: uid + '@example.com'}).firestore();
const records = db => query(collection(db,'records'), where('is_deleted','==',false), orderBy('created_at','desc'));
const notices = db => query(collection(db,'notifications'), orderBy('created_at','desc'));
const privateQueries = db => [collection(db,'users'), collection(db,'admins'), records(db), notices(db)];
async function ids(q, expected) {
  const result = await assertSucceeds(getDocsFromServer(q));
  assert.deepEqual(result.docs.map(d=>d.id).sort(), [...expected].sort());
}
async function denied(db) {
  for (const q of privateQueries(db)) await assertFails(getDocsFromServer(q));
}
async function check(id, label, run) {
  try { await run(); passed++; console.log('PASS ' + id + ' — ' + label); }
  catch (error) { failed++; console.error('FAIL ' + id + ' — ' + label + ': ' + error.message); }
}
try {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    const now = Timestamp.fromMillis(1798156800000);
    const fixtures = [
      ['admins/admin-a', {username:'admina',display_name:'Admin A',is_active:true}],
      ['admins/admin-b', {username:'adminb',display_name:'Admin B',is_active:false}],
      ['users/alice', {username:'alice',earned_points:20,spent_points:0,available_points:20}],
      ['users/bob', {username:'bob',earned_points:0,spent_points:0,available_points:0}],
      ['records/rec-a', {user_id:'alice',is_deleted:false,created_at:now}],
      ['records/rec-b', {user_id:'bob',is_deleted:false,created_at:now}],
      ['records/rec-deleted', {user_id:'alice',is_deleted:true,created_at:now}],
      ['notifications/notice-a', {recipient_uid:'alice',created_at:now}],
      ['notifications/notice-b', {recipient_uid:'bob',created_at:now}],
      ['notifications/broadcast', {recipient_uid:null,created_at:now}],
      ['users/alice/notification_states/broadcast', {is_read:true,is_hidden:false}],
      ['materials/MAT-001', {name:'Plastic',points_per_kg:10,is_active:true}],
    ];
    for (const [path,data] of fixtures) await setDoc(doc(db,path),data);
  });
  const admin = dbFor('admin-a'), inactive = dbFor('admin-b'), alice = dbFor('alice');
  const anon = env.unauthenticatedContext().firestore();
  await check('D6Q-01','Active admin user directory',()=>ids(collection(admin,'users'),['alice','bob']));
  await check('D6Q-02','Active admin role directory',()=>ids(collection(admin,'admins'),['admin-a','admin-b']));
  await check('D6Q-03','Active admin non-deleted submission query',()=>ids(records(admin),['rec-a','rec-b']));
  await check('D6Q-04','Active admin system notification query',()=>ids(notices(admin),['notice-a','notice-b','broadcast']));
  await check('D6Q-05','Normal user denied all four privileged queries',()=>denied(alice));
  await check('D6Q-06','Inactive admin denied all four privileged queries',()=>denied(inactive));
  await check('D6Q-07','Anonymous denied all four privileged queries',()=>denied(anon));
  await check('D6Q-08','Admin cannot read user notification state',()=>assertFails(getDocFromServer(doc(admin,'users/alice/notification_states/broadcast'))));
  await check('D6Q-09','Admin cannot directly modify own role',()=>assertFails(updateDoc(doc(admin,'admins/admin-a'),{is_active:false})));
  await check('D6Q-10','Inactive admin cannot reactivate own role',()=>assertFails(updateDoc(doc(inactive,'admins/admin-b'),{is_active:true})));
  await check('D6Q-11','Normal user cannot self-provision admin role',()=>assertFails(setDoc(doc(alice,'admins/alice'),{is_active:true})));
  await check('D6Q-12','Active admin wallet mutation still blocked',()=>assertFails(updateDoc(doc(admin,'users/alice'),{available_points:999})));
  await check('D6Q-13','Active admin notification creation still blocked',()=>assertFails(setDoc(doc(admin,'notifications/unauthorized'),{recipient_uid:null})));
  await check('D6Q-14','Active admin record mutation still blocked',()=>assertFails(updateDoc(doc(admin,'records/rec-a'),{is_deleted:true})));
  await check('D6Q-15','Trusted role revocation blocks subsequent privileged queries',async()=>{
    await env.withSecurityRulesDisabled(async context => {
      await updateDoc(doc(context.firestore(),'admins/admin-a'),{is_active:false});
    });
    await denied(admin);
    const snap = await assertSucceeds(getDocFromServer(doc(admin,'admins/admin-a')));
    assert.equal(snap.data().is_active,false);
  });
  await check('D6Q-16','Trusted role reactivation restores server permission',async()=>{
    await env.withSecurityRulesDisabled(async context => {
      await updateDoc(doc(context.firestore(),'admins/admin-a'),{is_active:true});
    });
    await ids(collection(admin,'users'),['alice','bob']);
    await ids(records(admin),['rec-a','rec-b']);
    await ids(notices(admin),['notice-a','notice-b','broadcast']);
  });
  console.log('D6 QUERY SUMMARY: ' + passed + ' passed, ' + failed + ' failed, 16 total');
  if (failed || passed!==16) process.exitCode=1;
} finally {
  try { await env.clearFirestore(); } finally { await env.cleanup(); }
}
