// D7.4: local emulator only. No evidence objects or wallet credits are created.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, query, where, getDocsFromServer, getDocFromServer, setDoc, updateDoc, deleteDoc, serverTimestamp, Timestamp, writeBatch } from 'firebase/firestore';

const host='127.0.0.1',port=8088,projectId='demo-cyclo-c8';
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port) throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId,firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
let passed=0,failed=0;
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const id=n=>'REC-'+n.toString(16).padStart(32,'0');
const ref=(db,n)=>doc(db,'records',id(n));
const payload=(patch={})=>({
  user_id:'alice',user_name_snapshot:'Alice Example',
  submitted_material_id:'MAT-001',submitted_material_name:'Plastic',
  submitted_centre_id:'CTR-001',submitted_centre_name:'Centre A',
  submitted_weight_kg:2.55,points_per_kg_at_submission:10,estimated_points:26,
  evidence_path:null,evidence_name:null,status:'PENDING',
  verified_material_id:null,verified_material_name:null,
  verified_centre_id:null,verified_centre_name:null,verified_weight_kg:null,
  points_per_kg_at_verification:null,awarded_points:0,points_credited:false,
  rejection_reason:null,admin_notes:'',verified_by:null,verified_at:null,
  is_deleted:false,deleted_by:null,deleted_at:null,last_operation_id:null,
  created_at:serverTimestamp(),updated_at:serverTimestamp(),...patch,
});
async function check(key,label,run){
  try{await run();passed++;console.log('PASS '+key+' — '+label);}
  catch(e){failed++;console.error('FAIL '+key+' — '+label+': '+e.message);}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    for(const uid of ['alice','bob']) await setDoc(doc(db,'users',uid),{
      full_name:uid==='alice'?'Alice Example':'Bob Example',
      available_points:0,earned_points:0,spent_points:0,
    });
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Admin A'});
    await setDoc(doc(db,'materials','MAT-001'),{name:'Plastic',is_active:true,points_per_kg:10});
    await setDoc(doc(db,'materials','MAT-002'),{name:'Paper',is_active:false,points_per_kg:5});
    await setDoc(doc(db,'materials','MAT-003'),{name:'Glass',is_active:true,points_per_kg:8});
    await setDoc(doc(db,'recycling_centres','CTR-001'),{name:'Centre A',is_active:true,accepted_material_ids:['MAT-001','MAT-002']});
    await setDoc(doc(db,'recycling_centres','CTR-002'),{name:'Centre B',is_active:false,accepted_material_ids:['MAT-001']});
  });
  const alice=dbFor('alice'),bob=dbFor('bob'),admin=dbFor('admin-a'),anon=env.unauthenticatedContext().firestore();
  await check('D7S-01','Owner creates zero-credit pending record with rounded estimate',async()=>{
    await assertSucceeds(setDoc(ref(alice,1),payload()));
    const d=(await getDocFromServer(ref(alice,1))).data();
    assert.equal(d.estimated_points,26);assert.equal(d.awarded_points,0);
    assert.equal(d.points_credited,false);assert.equal(d.evidence_path,null);
    assert.equal(d.status,'PENDING');
    assert.equal((await getDocFromServer(doc(alice,'users','alice'))).data().available_points,0);
  });
  await check('D7S-02','Owner and admin read pending record, other user denied',async()=>{
    await assertSucceeds(getDocFromServer(ref(alice,1)));
    await assertSucceeds(getDocFromServer(ref(admin,1)));
    await assertFails(getDocFromServer(ref(bob,1)));
    const result=await assertSucceeds(getDocsFromServer(query(collection(alice,'records'),where('user_id','==','alice'),where('is_deleted','==',false))));
    assert.equal(result.size,1);
  });
  await check('D7S-03','Anonymous and foreign owner creation denied',async()=>{
    await assertFails(setDoc(ref(anon,2),payload()));
    await assertFails(setDoc(ref(bob,2),payload()));
    await assertFails(setDoc(ref(admin,2),payload()));
  });
  await check('D7S-04','Missing user profile rejected',()=>assertFails(setDoc(ref(dbFor('missing'),2),payload({user_id:'missing'}))));
  await check('D7S-05','Forged user or catalogue labels rejected',async()=>{
    for(const patch of [{user_name_snapshot:'Fake'},{submitted_material_name:'Fake'},{submitted_centre_name:'Fake'}])
      await assertFails(setDoc(ref(alice,2),payload(patch)));
  });
  await check('D7S-06','Missing or invalid material and centre IDs denied',async()=>{
    for(const patch of [{submitted_material_id:'MAT-MISSING'},{submitted_material_id:'a/b'},{submitted_centre_id:'CTR-MISSING'},{submitted_centre_id:123}])
      await assertFails(setDoc(ref(alice,2),payload(patch)));
  });
  await check('D7S-07','Inactive material rejected',()=>assertFails(setDoc(ref(alice,2),payload({
    submitted_material_id:'MAT-002',submitted_material_name:'Paper',points_per_kg_at_submission:5,estimated_points:13,
  }))));
  await check('D7S-08','Inactive centre rejected',()=>assertFails(setDoc(ref(alice,2),payload({submitted_centre_id:'CTR-002',submitted_centre_name:'Centre B'}))));
  await check('D7S-09','Material not accepted by centre rejected',()=>assertFails(setDoc(ref(alice,2),payload({
    submitted_material_id:'MAT-003',submitted_material_name:'Glass',points_per_kg_at_submission:8,estimated_points:20,
  }))));
  await check('D7S-10','Invalid weight rejected',async()=>{
    for(const weight of [0,-1,1001,'2.5',NaN,Infinity])
      await assertFails(setDoc(ref(alice,2),payload({submitted_weight_kg:weight})));
  });
  await check('D7S-11','Valid weight boundaries and rounded zero permitted',async()=>{
    await assertSucceeds(setDoc(ref(alice,3),payload({submitted_weight_kg:0.01,estimated_points:0})));
    await assertSucceeds(setDoc(ref(alice,4),payload({submitted_weight_kg:1000,estimated_points:10000})));
  });
  await check('D7S-12','Manipulated rate and estimate rejected',async()=>{
    for(const patch of [{points_per_kg_at_submission:100,estimated_points:255},{estimated_points:25},{estimated_points:999},{estimated_points:26.5}])
      await assertFails(setDoc(ref(alice,2),payload(patch)));
  });
  await check('D7S-13','Approval credit and verification fields cannot be forged',async()=>{
    for(const patch of [{status:'APPROVED'},{awarded_points:26},{points_credited:true},{verified_by:'admin-a'},{verified_weight_kg:2.5},{admin_notes:'Verified'},{last_operation_id:'op'}])
      await assertFails(setDoc(ref(alice,2),payload(patch)));
  });
  await check('D7S-14','Fake evidence references and raw bytes rejected',async()=>{
    for(const patch of [{evidence_path:'evidence/alice/fake.jpg'},{evidence_name:'photo.jpg'},{evidence:[1,2,3]}])
      await assertFails(setDoc(ref(alice,2),payload(patch)));
  });
  await check('D7S-15','Unexpected missing fields and timestamps rejected',async()=>{
    const missing=payload();delete missing.evidence_path;
    await assertFails(setDoc(ref(alice,2),missing));
    await assertFails(setDoc(ref(alice,2),payload({extra:true})));
    await assertFails(setDoc(ref(alice,2),payload({created_at:Timestamp.fromMillis(0)})));
    await assertFails(setDoc(doc(alice,'records','bad-id'),payload()));
  });
  await check('D7S-16','Overwrite update and delete remain denied',async()=>{
    await assertFails(setDoc(ref(alice,1),payload()));
    await assertFails(updateDoc(ref(alice,1),{status:'APPROVED'}));
    await assertFails(updateDoc(ref(admin,1),{status:'APPROVED'}));
    await assertFails(deleteDoc(ref(alice,1)));
  });
  await check('D7S-17','Record plus illicit wallet write denied atomically',async()=>{
    const batch=writeBatch(alice);
    batch.set(ref(alice,5),payload());
    batch.update(doc(alice,'users','alice'),{available_points:26});
    await assertFails(batch.commit());
    await env.withSecurityRulesDisabled(async ctx=>{
      assert.equal((await getDocFromServer(ref(ctx.firestore(),5))).exists(),false);
    });
    assert.equal((await getDocFromServer(doc(alice,'users','alice'))).data().available_points,0);
  });
  await check('D7S-18','Stale rate rejected after catalogue update',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'materials','MAT-001'),{points_per_kg:12}));
    await assertFails(setDoc(ref(alice,2),payload()));
    await assertSucceeds(setDoc(ref(alice,2),payload({points_per_kg_at_submission:12,estimated_points:31})));
  });
  console.log('D7.4 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 18 total');
  if(failed||passed!==18)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
