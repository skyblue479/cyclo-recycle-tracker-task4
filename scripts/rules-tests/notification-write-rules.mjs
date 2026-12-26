// D7.1: isolated rules tests; never run against the live Firebase project.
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
const state=(db,uid,id)=>doc(db,'users',uid,'notification_states',id);
const flags=(read,hidden)=>({is_read:read,is_hidden:hidden,updated_at:serverTimestamp()});
async function check(id,label,run){
  try{await run();passed++;console.log('PASS '+id+' — '+label);}
  catch(e){failed++;console.error('FAIL '+id+' — '+label+': '+e.message);}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context=>{
    const db=context.firestore();
    for(const uid of ['alice','bob','admin-a']) await setDoc(doc(db,'users',uid),{username:uid});
    await setDoc(doc(db,'admins','admin-a'),{is_active:true});
    for(const [id,recipient] of [['personal-a','alice'],['personal-b','bob'],['broadcast',null]]){
      await setDoc(doc(db,'notifications',id),{recipient_uid:recipient,title:'Test',created_at:Timestamp.now()});
    }
  });
  const alice=dbFor('alice'),bob=dbFor('bob'),admin=dbFor('admin-a'),anon=env.unauthenticatedContext().firestore();
  await check('D7N-01','Owner marks personal notification read',()=>assertSucceeds(setDoc(state(alice,'alice','personal-a'),flags(true,false))));
  await check('D7N-02','Owner hides personal notification preserving read',()=>assertSucceeds(setDoc(state(alice,'alice','personal-a'),flags(true,true))));
  await check('D7N-03','Broadcast has independent states for two owners',async()=>{
    await assertSucceeds(setDoc(state(alice,'alice','broadcast'),flags(true,false)));
    await assertSucceeds(setDoc(state(bob,'bob','broadcast'),flags(false,true)));
    const a=(await getDocFromServer(state(alice,'alice','broadcast'))).data();
    const b=(await getDocFromServer(state(bob,'bob','broadcast'))).data();
    assert.equal(a.is_read,true);assert.equal(a.is_hidden,false);
    assert.equal(b.is_read,false);assert.equal(b.is_hidden,true);
    assert.equal((await getDocFromServer(doc(bob,'notifications','broadcast'))).exists(),true);
  });
  await check('D7N-04','Foreign personal notice state denied',()=>assertFails(setDoc(state(alice,'alice','personal-b'),flags(true,false))));
  await check('D7N-05','Cross-user state write denied',()=>assertFails(setDoc(state(alice,'bob','broadcast'),flags(true,true))));
  await check('D7N-06','Admin cannot change another user state',()=>assertFails(setDoc(state(admin,'alice','broadcast'),flags(true,true))));
  await check('D7N-07','Anonymous state creation denied',()=>assertFails(setDoc(state(anon,'alice','broadcast'),flags(true,true))));
  await check('D7N-08','Nonexistent notification state denied',()=>assertFails(setDoc(state(alice,'alice','missing'),flags(true,false))));
  await check('D7N-09','Account without profile denied',()=>assertFails(setDoc(state(dbFor('missing-profile'),'missing-profile','broadcast'),flags(true,false))));
  await check('D7N-10','Unexpected field rejected',()=>assertFails(setDoc(state(alice,'alice','broadcast'),{...flags(true,true),points:999})));
  await check('D7N-11','Nonboolean flag rejected',()=>assertFails(setDoc(state(alice,'alice','broadcast'),{...flags(true,true),is_read:'true'})));
  await check('D7N-12','Client timestamp rejected',()=>assertFails(setDoc(state(alice,'alice','broadcast'),{is_read:true,is_hidden:true,updated_at:Timestamp.fromMillis(0)})));
  await check('D7N-13','Read and hidden flags cannot be reset',async()=>{
    await assertFails(setDoc(state(alice,'alice','personal-a'),flags(false,true)));
    await assertFails(setDoc(state(alice,'alice','personal-a'),flags(true,false)));
  });
  await check('D7N-14','State deletion denied',()=>assertFails(deleteDoc(state(alice,'alice','personal-a'))));
  await check('D7N-15','Shared notification mutation or deletion denied',async()=>{
    await assertFails(updateDoc(doc(alice,'notifications','broadcast'),{title:'tampered'}));
    await assertFails(deleteDoc(doc(alice,'notifications','broadcast')));
  });
  await check('D7N-16','Direct wallet modification still denied',()=>assertFails(updateDoc(doc(alice,'users','alice'),{available_points:999})));
  console.log('D7.1 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 16 total');
  if(failed||passed!==16)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
