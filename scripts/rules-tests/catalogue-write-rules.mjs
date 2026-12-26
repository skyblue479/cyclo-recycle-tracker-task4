// D7.2: isolated catalogue authorization tests. No live writes.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDocFromServer, setDoc, updateDoc, deleteDoc, serverTimestamp, Timestamp } from 'firebase/firestore';

const host='127.0.0.1', port=8088, projectId='demo-cyclo-c8';
if (process.env.FIRESTORE_EMULATOR_HOST !== host+':'+port) throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId, firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
let passed=0,failed=0;
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const material=(db,id)=>doc(db,'materials',id);
const centre=(db,id)=>doc(db,'recycling_centres',id);
const materialData=(overrides={})=>({
  name:'New material',points_per_kg:15,is_active:true,rm_per_kg:null,co2_kg_per_kg:null,
  created_at:serverTimestamp(),updated_at:serverTimestamp(),...overrides,
});
const centreData=(overrides={})=>({
  name:'Test centre',address:'Test address',operating_hours:'9am to 5pm',note:'',
  latitude:null,longitude:null,accepted_material_ids:['MAT-001'],is_active:true,
  created_at:serverTimestamp(),updated_at:serverTimestamp(),...overrides,
});
async function check(id,label,run){
  try{await run();passed++;console.log('PASS '+id+' — '+label);}
  catch(e){failed++;console.error('FAIL '+id+' — '+label+': '+e.message);}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context=>{
    const db=context.firestore();
    await setDoc(doc(db,'admins','admin-a'),{is_active:true});
    await setDoc(doc(db,'admins','admin-b'),{is_active:false});
    for(let i=1;i<=8;i++){
      await setDoc(material(db,'MAT-00'+i),materialData({name:'Material '+i,is_active:i===1||i===8}));
    }
    await setDoc(centre(db,'CTR-001'),centreData());
  });
  const admin=dbFor('admin-a'),inactive=dbFor('admin-b'),alice=dbFor('alice'),anon=env.unauthenticatedContext().firestore();
  await check('D7C-01','Active admin creates material',()=>assertSucceeds(setDoc(material(admin,'MAT-NEW'),materialData())));
  await check('D7C-02','Active admin updates rate and name preserving creation timestamp',async()=>{
    const before=(await getDocFromServer(material(admin,'MAT-NEW'))).data();
    await assertSucceeds(updateDoc(material(admin,'MAT-NEW'),{name:'Renamed',points_per_kg:22,updated_at:serverTimestamp()}));
    const after=(await getDocFromServer(material(admin,'MAT-NEW'))).data();
    assert.equal(after.points_per_kg,22);assert.equal(after.name,'Renamed');
    assert.ok(before.created_at.isEqual(after.created_at));
  });
  await check('D7C-03','Material soft deactivation retains document',async()=>{
    await assertSucceeds(updateDoc(material(admin,'MAT-NEW'),{is_active:false,updated_at:serverTimestamp()}));
    const saved=await getDocFromServer(material(admin,'MAT-NEW'));
    assert.equal(saved.exists(),true);assert.equal(saved.data().is_active,false);
  });
  await check('D7C-04','Physical material deletion denied',()=>assertFails(deleteDoc(material(admin,'MAT-001'))));
  await check('D7C-05','Normal user cannot create or update materials',async()=>{
    await assertFails(setDoc(material(alice,'MAT-BAD'),materialData()));
    await assertFails(updateDoc(material(alice,'MAT-001'),{points_per_kg:99,updated_at:serverTimestamp()}));
  });
  await check('D7C-06','Inactive admin and anonymous writes denied',async()=>{
    await assertFails(setDoc(material(inactive,'MAT-BAD'),materialData()));
    await assertFails(setDoc(material(anon,'MAT-BAD'),materialData()));
  });
  await check('D7C-07','Invalid material rate rejected',async()=>{
    for(const rate of [0,-1,10001,1.5,'10']){
      await assertFails(setDoc(material(admin,'MAT-BAD'),materialData({points_per_kg:rate})));
    }
  });
  await check('D7C-08','Invalid material fields and numeric values rejected',async()=>{
    for(const patch of [{name:''},{name:'   '},{rm_per_kg:-1},{co2_kg_per_kg:1000001},{is_active:'true'},{wallet:100}]){
      await assertFails(setDoc(material(admin,'MAT-BAD'),materialData(patch)));
    }
  });
  await check('D7C-09','Client timestamps and creation time changes denied',async()=>{
    await assertFails(setDoc(material(admin,'MAT-BAD'),materialData({updated_at:Timestamp.fromMillis(0)})));
    await assertFails(updateDoc(material(admin,'MAT-001'),{created_at:Timestamp.fromMillis(0),updated_at:serverTimestamp()}));
  });
  await check('D7C-10','Active admin creates centre with existing material references',()=>assertSucceeds(setDoc(centre(admin,'CTR-NEW'),centreData())));
  await check('D7C-11','Admin updates centre address and coordinate pair',()=>assertSucceeds(updateDoc(centre(admin,'CTR-NEW'),{address:'Updated address',latitude:3.1,longitude:101.6,updated_at:serverTimestamp()})));
  await check('D7C-12','Centre soft deactivation retains references',async()=>{
    await assertSucceeds(updateDoc(centre(admin,'CTR-NEW'),{is_active:false,updated_at:serverTimestamp()}));
    const saved=await getDocFromServer(centre(admin,'CTR-NEW'));
    assert.equal(saved.data().is_active,false);assert.deepEqual(saved.data().accepted_material_ids,['MAT-001']);
  });
  await check('D7C-13','Physical centre deletion denied',()=>assertFails(deleteDoc(centre(admin,'CTR-001'))));
  await check('D7C-14','Normal and inactive users cannot manage centres',async()=>{
    await assertFails(setDoc(centre(alice,'CTR-BAD'),centreData()));
    await assertFails(updateDoc(centre(inactive,'CTR-001'),{is_active:false,updated_at:serverTimestamp()}));
  });
  await check('D7C-15','Unknown, duplicate and non-string references rejected',async()=>{
    for(const ids of [['MAT-MISSING'],['MAT-001','MAT-001'],[123]]){
      await assertFails(setDoc(centre(admin,'CTR-BAD'),centreData({accepted_material_ids:ids})));
    }
  });
  await check('D7C-16','Active centre requires an active material',async()=>{
    for(const ids of [[],['MAT-002']]){
      await assertFails(setDoc(centre(admin,'CTR-BAD'),centreData({accepted_material_ids:ids})));
    }
  });
  await check('D7C-17','Eight distinct references allowed, ninth rejected',async()=>{
    const ids=Array.from({length:8},(_,i)=>'MAT-00'+(i+1));
    // Active reference is last to exercise worst-case rule lookups.
    const reordered=[...ids.slice(1),ids[0]];
    await assertSucceeds(setDoc(centre(admin,'CTR-EIGHT'),centreData({accepted_material_ids:reordered})));
    await assertFails(setDoc(centre(admin,'CTR-BAD'),centreData({accepted_material_ids:[...ids,'MAT-NEW']})));
  });
  await check('D7C-18','Invalid centre coordinates and schema rejected',async()=>{
    for(const patch of [{latitude:91,longitude:101},{latitude:null,longitude:101},{latitude:3,longitude:181},{address:''},{extra:true}]){
      await assertFails(setDoc(centre(admin,'CTR-BAD'),centreData(patch)));
    }
  });
  await check('D7C-19','Authenticated user can still read catalogue',async()=>{
    await assertSucceeds(getDocFromServer(material(alice,'MAT-001')));
    await assertSucceeds(getDocFromServer(centre(alice,'CTR-001')));
  });
  await check('D7C-20','Wallet and voucher mutations remain denied',async()=>{
    await assertFails(setDoc(doc(admin,'vouchers','VCH-BAD'),{points_cost:1}));
    await assertFails(setDoc(doc(admin,'users','alice'),{available_points:999}));
  });
  console.log('D7.2 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 20 total');
  if(failed||passed!==20)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
