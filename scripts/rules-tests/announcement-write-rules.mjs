// D7.3: local-only announcement rules, atomic create and owner-state isolation.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, query, where, getDocsFromServer, getDocFromServer, setDoc, updateDoc, deleteDoc, runTransaction, serverTimestamp, Timestamp } from 'firebase/firestore';

const host='127.0.0.1',port=8088,projectId='demo-cyclo-c8';
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port) throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId,firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
let passed=0,failed=0;
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const id=n=>'ANN-'+n.toString(16).padStart(32,'0');
const ref=(db,n)=>doc(db,'notifications',id(n));
const payload=(n,patch={})=>({
  recipient_uid:null,title:'Recycling campaign',message:'First line\nSecond line',
  type:'announcement',record_id:null,operation_id:id(n),created_by:'admin-a',
  created_at:serverTimestamp(),...patch,
});
const flags=(read,hidden)=>({is_read:read,is_hidden:hidden,updated_at:serverTimestamp()});
const state=(db,uid,n)=>doc(db,'users',uid,'notification_states',id(n));
async function check(key,label,run){
  try{await run();passed++;console.log('PASS '+key+' — '+label);}
  catch(e){failed++;console.error('FAIL '+key+' — '+label+': '+e.message);}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    for(const uid of ['alice','bob']) await setDoc(doc(db,'users',uid),{username:uid,available_points:0});
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Admin A'});
    await setDoc(doc(db,'admins','admin-b'),{is_active:false,display_name:'Admin B'});
  });
  const admin=dbFor('admin-a'),inactive=dbFor('admin-b'),alice=dbFor('alice'),bob=dbFor('bob'),anon=env.unauthenticatedContext().firestore();
  await check('D7A-01','Active admin creates one broadcast with multiline message',async()=>{
    await assertSucceeds(setDoc(ref(admin,1),payload(1)));
    const snap=await getDocFromServer(ref(admin,1));
    assert.equal(snap.data().recipient_uid,null);
    assert.equal(snap.data().created_by,'admin-a');
    assert.equal(snap.data().operation_id,id(1));
    assert.ok(snap.data().created_at instanceof Timestamp);
  });
  await check('D7A-02','Both users can query the same broadcast',async()=>{
    for(const db of [alice,bob]){
      const result=await assertSucceeds(getDocsFromServer(query(collection(db,'notifications'),where('recipient_uid','==',null))));
      assert.deepEqual(result.docs.map(d=>d.id),[id(1)]);
    }
  });
  await check('D7A-03','Broadcast read and hide states remain independent',async()=>{
    await assertSucceeds(setDoc(state(alice,'alice',1),flags(true,false)));
    await assertSucceeds(setDoc(state(bob,'bob',1),flags(false,true)));
    const a=(await getDocFromServer(state(alice,'alice',1))).data();
    const b=(await getDocFromServer(state(bob,'bob',1))).data();
    assert.equal(a.is_read,true);assert.equal(a.is_hidden,false);
    assert.equal(b.is_read,false);assert.equal(b.is_hidden,true);
    assert.equal((await getDocFromServer(ref(alice,1))).exists(),true);
  });
  await check('D7A-04','Normal user cannot create broadcast',()=>assertFails(setDoc(ref(alice,2),payload(2,{created_by:'alice'}))));
  await check('D7A-05','Inactive admin cannot create broadcast',()=>assertFails(setDoc(ref(inactive,2),payload(2,{created_by:'admin-b'}))));
  await check('D7A-06','Anonymous broadcast creation denied',()=>assertFails(setDoc(ref(anon,2),payload(2))));
  await check('D7A-07','Forged creator UID rejected',()=>assertFails(setDoc(ref(admin,2),payload(2,{created_by:'admin-b'}))));
  await check('D7A-08','Direct personal notification creation rejected',()=>assertFails(setDoc(ref(admin,2),payload(2,{recipient_uid:'alice'}))));
  await check('D7A-09','Fake record events and record references denied',async()=>{
    for(const patch of [{type:'approved'},{type:'rejected'},{record_id:'REC-1'}]){
      await assertFails(setDoc(ref(admin,2),payload(2,patch)));
    }
  });
  await check('D7A-10','Invalid document or operation ID denied',async()=>{
    await assertFails(setDoc(ref(admin,2),payload(2,{operation_id:id(3)})));
    await assertFails(setDoc(doc(admin,'notifications','invalid'),payload(2,{operation_id:'invalid'})));
  });
  await check('D7A-11','Empty whitespace and oversized announcement text rejected',async()=>{
    for(const patch of [{title:''},{title:'   '},{message:'\n\t '},{title:'x'.repeat(121)},{message:'x'.repeat(2001)},{message:123}]){
      await assertFails(setDoc(ref(admin,2),payload(2,patch)));
    }
  });
  await check('D7A-12','Unexpected or missing fields and client timestamps rejected',async()=>{
    await assertFails(setDoc(ref(admin,2),payload(2,{is_read:true})));
    const missing=payload(2);delete missing.record_id;
    await assertFails(setDoc(ref(admin,2),missing));
    await assertFails(setDoc(ref(admin,2),payload(2,{created_at:Timestamp.fromMillis(0)})));
  });
  await check('D7A-13','Broadcast immutable: no overwrite update or physical delete',async()=>{
    await assertFails(setDoc(ref(admin,1),payload(1)));
    await assertFails(updateDoc(ref(admin,1),{title:'Changed'}));
    await assertFails(deleteDoc(ref(admin,1)));
    await assertFails(deleteDoc(ref(alice,1)));
  });
  await check('D7A-14','Atomic same-operation retry creates only one document',async()=>{
    const send=()=>runTransaction(admin,async tx=>{
      const role=await tx.get(doc(admin,'admins','admin-a'));
      assert.equal(role.data().is_active,true);
      const existing=await tx.get(ref(admin,3));
      if(existing.exists()){
        assert.equal(existing.data().operation_id,id(3));
        return;
      }
      tx.set(ref(admin,3),payload(3));
    });
    await assertSucceeds(send());
    await assertSucceeds(send());
    const snap=await getDocFromServer(ref(admin,3));
    assert.equal(snap.data().operation_id,id(3));
    const result=await getDocsFromServer(query(collection(admin,'notifications'),where('operation_id','==',id(3))));
    assert.equal(result.size,1);
  });
  await check('D7A-15','Revoked admin cannot publish',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'admins','admin-a'),{is_active:false}));
    await assertFails(setDoc(ref(admin,4),payload(4)));
  });
  await check('D7A-16','Notification operations cannot modify wallet',()=>assertFails(updateDoc(doc(alice,'users','alice'),{available_points:999})));
  console.log('D7.3 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 16 total');
  if(failed||passed!==16)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
