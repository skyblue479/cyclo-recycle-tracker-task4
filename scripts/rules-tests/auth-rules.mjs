// C8: isolated, local-only Firestore Security Rules regression tests.
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, getDoc, getDocs, setDoc, updateDoc, writeBatch, serverTimestamp } from 'firebase/firestore';

const projectId = 'demo-cyclo-c8';
const host = '127.0.0.1';
const port = 8088;
if (process.env.FIRESTORE_EMULATOR_HOST !== host + ':' + port) {
  throw new Error('Refusing to run outside the designated local C8 emulator. Use firebase emulators:exec.');
}
const env = await initializeTestEnvironment({
  projectId,
  firestore: {host, port, rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8')},
});
let passed = 0, failed = 0;
const dbFor = (uid) => env.authenticatedContext(uid, {email: uid + '@example.com'}).firestore();
const user = (db, uid) => doc(db, 'users', uid);
const admin = (db, uid) => doc(db, 'admins', uid);
const reservation = (db, name) => doc(db, 'usernames', name);
const profile = (uid, name, overrides = {}) => ({
  full_name: 'Test ' + uid, username: name, username_normalized: name,
  email: uid + '@example.com', earned_points: 0, spent_points: 0,
  available_points: 0, last_operation_id: null,
  created_at: serverTimestamp(), updated_at: serverTimestamp(), ...overrides,
});
const reserve = (uid) => ({user_id: uid, created_at: serverTimestamp()});
function registration(db, uid, name, overrides = {}) {
  const batch = writeBatch(db);
  batch.set(user(db, uid), profile(uid, name, overrides));
  batch.set(reservation(db, name), reserve(uid));
  return batch.commit();
}
async function check(id, description, operation) {
  try { await operation(); passed++; console.log('PASS ' + id + ' — ' + description); }
  catch (e) { failed++; console.error('FAIL ' + id + ' — ' + description + ': ' + e.message); }
}
try {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(user(db, 'alice'), profile('alice','alice'));
    await setDoc(user(db, 'bob'), profile('bob','bob'));
    await setDoc(reservation(db, 'alice'), reserve('alice'));
    await setDoc(reservation(db, 'bob'), reserve('bob'));
    await setDoc(admin(db, 'active-admin'), {username:'admin', display_name:'Test Admin', is_active:true});
    await setDoc(admin(db, 'inactive-admin'), {username:'inactive', display_name:'Inactive Admin', is_active:false});
    await setDoc(doc(db,'materials','MAT-001'), {name:'Plastic', points_per_kg:10, is_active:true});
  });
  const anon = env.unauthenticatedContext().firestore();
  const alice = dbFor('alice');
  const active = dbFor('active-admin');
  const inactive = dbFor('inactive-admin');
  await check('C8-01','Anonymous catalogue read denied',()=>assertFails(getDoc(doc(anon,'materials','MAT-001'))));
  await check('C8-02','Authenticated catalogue read allowed',()=>assertSucceeds(getDoc(doc(alice,'materials','MAT-001'))));
  await check('C8-03','Own profile read allowed',()=>assertSucceeds(getDoc(user(alice,'alice'))));
  await check('C8-04','Cross-user profile read denied',()=>assertFails(getDoc(user(alice,'bob'))));
  await check('C8-05','Normal user listing denied',()=>assertFails(getDocs(collection(alice,'users'))));
  await check('C8-06','Active admin listing allowed',()=>assertSucceeds(getDocs(collection(active,'users'))));
  await check('C8-07','Inactive admin listing denied',()=>assertFails(getDocs(collection(inactive,'users'))));
  await check('C8-08','Direct wallet credit denied',()=>assertFails(updateDoc(user(alice,'alice'),{available_points:999,earned_points:999})));
  await check('C8-09','Normal user cannot create active admin role',()=>assertFails(setDoc(admin(alice,'alice'),{username:'alice',display_name:'Alice',is_active:true})));
  await check('C8-10','Inactive admin cannot reactivate own role',()=>assertFails(updateDoc(admin(inactive,'inactive-admin'),{is_active:true})));
  await check('C8-11','Active admin cannot directly credit wallet yet',()=>assertFails(updateDoc(user(active,'alice'),{available_points:999,earned_points:999})));
  await check('C8-12','Profile without username reservation denied',()=>assertFails(setDoc(user(dbFor('profile-only'),'profile-only'),profile('profile-only','profile-only'))));
  await check('C8-13','Username reservation without profile denied',()=>assertFails(setDoc(reservation(dbFor('reserve-only'),'reserve-only'),reserve('reserve-only'))));
  await check('C8-14','Valid atomic zero-balance registration allowed',async()=>{
    const db=dbFor('new-user');
    await assertSucceeds(registration(db,'new-user','new-user'));
    const snap=await assertSucceeds(getDoc(user(db,'new-user')));
    if (!snap.exists() || snap.data().available_points !== 0) throw new Error('Saved profile missing or invalid wallet');
  });
  await check('C8-15','Duplicate username registration denied atomically',async()=>{
    const db=dbFor('duplicate');
    await assertFails(registration(db,'duplicate','alice'));
    const snap=await assertSucceeds(getDoc(user(db,'duplicate')));
    if (snap.exists()) throw new Error('Failed registration left a profile');
  });
  await check('C8-16','Nonzero initial wallet denied',()=>assertFails(registration(dbFor('bonus'),'bonus','bonus',{available_points:100,earned_points:100})));
  await check('C8-17','Mismatched authenticated email denied',()=>assertFails(registration(dbFor('wrong-email'),'wrong-email','wrong-email',{email:'other@example.com'})));
  await check('C8-18','Invalid username format denied',()=>assertFails(registration(dbFor('bad-name'),'bad-name','BAD NAME')));
  await check('C8-19','Unknown collection write denied',()=>assertFails(setDoc(doc(alice,'unknown','test'),{value:1})));
  await check('C8-20','Client record creation remains blocked in Phase C',()=>assertFails(setDoc(doc(alice,'records','test'),{user_id:'alice',is_deleted:false,status:'PENDING'})));
  console.log('C8 SUMMARY: ' + passed + ' passed, ' + failed + ' failed, ' + (passed+failed) + ' total');
  if(failed || passed!==20) process.exitCode=1;
} finally {
  try { await env.clearFirestore(); } finally { await env.cleanup(); }
}
