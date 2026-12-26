// D7.6 isolated emulator tests. Evidence references are trusted fixtures only.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDocFromServer, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, Timestamp } from 'firebase/firestore';
const host='127.0.0.1',port=8088,projectId='demo-cyclo-c8';
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port)throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId,firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const rid=n=>'REC-'+n.toString(16).padStart(32,'0');
const oid=n=>'ADJ-'+n.toString(16).padStart(32,'0');
const rec=(db,n)=>doc(db,'records',rid(n));
const notice=(db,n)=>doc(db,'notifications',oid(n));
const wallet=(db,uid='alice')=>doc(db,'users',uid);
const t=Timestamp.fromMillis(1798156800000);
const fixture=(n,{status='APPROVED',award=20,owner='alice',evidence=true}={})=>({
  user_id:owner,user_name_snapshot:owner,submitted_material_id:'MAT-001',submitted_material_name:'Plastic',
  submitted_centre_id:'CTR-001',submitted_centre_name:'Centre A',submitted_weight_kg:2.5,
  points_per_kg_at_submission:10,estimated_points:25,
  evidence_path:evidence?'evidence/'+owner+'/'+rid(n)+'/photo.jpg':null,evidence_name:evidence?'photo.jpg':null,
  status,verified_material_id:status==='APPROVED'?'MAT-001':null,
  verified_material_name:status==='APPROVED'?'Plastic':null,
  verified_centre_id:null,verified_centre_name:null,
  verified_weight_kg:status==='APPROVED'?award/10:null,
  points_per_kg_at_verification:status==='APPROVED'?10:null,
  awarded_points:status==='APPROVED'?award:0,points_credited:status==='APPROVED',
  rejection_reason:status==='REJECTED'?'Rejected':null,admin_notes:'',
  verified_by:status==='PENDING'?null:'admin-a',verified_at:status==='PENDING'?null:t,
  is_deleted:false,deleted_by:null,deleted_at:null,
  last_operation_id:status==='PENDING'?null:rid(n),created_at:t,updated_at:t,
});
const admin=dbFor('admin-a'),alice=dbFor('alice'),bob=dbFor('bob'),inactive=dbFor('admin-b');
const contribution=d=>d.points_credited&&!d.is_deleted?d.awarded_points:0;
async function adjustment(db,n,op,{remove=false,status='APPROVED',weight=3,material='MAT-001',
    centre='CTR-001',recordPatch={},noticePatch={},walletPatch={},walletUid=null,
    skipWallet=false,skipNotice=false,skipRecord=false,forceWallet=false}={}){
  const old=(await getDocFromServer(rec(admin,n))).data();
  const m=material==='MAT-001'?{name:'Plastic',rate:12}:{name:'Paper',rate:5};
  const rate=status==='APPROVED'?(old.status==='APPROVED'&&old.verified_material_id===material?
      old.points_per_kg_at_verification:m.rate):null;
  const newAward=remove?old.awarded_points:status==='APPROVED'?Math.round(weight*rate):0;
  const patch=remove?{
    is_deleted:true,points_credited:false,deleted_by:'admin-a',deleted_at:serverTimestamp(),
    updated_at:serverTimestamp(),last_operation_id:oid(op),
  }:{
    status,verified_material_id:material,verified_material_name:m.name,verified_centre_id:centre,
    verified_centre_name:centre==='CTR-001'?'Centre A':'Centre B',verified_weight_kg:weight,
    points_per_kg_at_verification:rate,awarded_points:newAward,points_credited:status==='APPROVED',
    rejection_reason:status==='REJECTED'?'Corrected reason':null,admin_notes:'Correction',
    verified_by:'admin-a',verified_at:serverTimestamp(),updated_at:serverTimestamp(),last_operation_id:oid(op),
  };
  Object.assign(patch,recordPatch);
  const next={...old,...patch},delta=contribution(next)-contribution(old);
  const owner=walletUid??old.user_id;
  const p=(await getDocFromServer(wallet(admin,owner))).data();
  const batch=writeBatch(db);
  if(!skipRecord)batch.update(rec(db,n),patch);
  if(!skipWallet&&(delta!==0||forceWallet))batch.update(wallet(db,owner),{
    available_points:p.available_points+delta,earned_points:p.earned_points+delta,
    last_operation_id:oid(op),updated_at:serverTimestamp(),...walletPatch,
  });
  if(!skipNotice)batch.set(notice(db,op),{
    recipient_uid:old.user_id,title:remove?'Submission deleted':'Submission updated',
    message:remove?'Your recycling submission has been removed.':'Your recycling submission has been updated.',
    type:remove?'deleted':'updated',record_id:rid(n),operation_id:oid(op),
    created_by:'admin-a',created_at:serverTimestamp(),previous_award:contribution(old),
    new_award:contribution(next),points_delta:delta,previous_status:old.status,
    new_status:remove?'DELETED':next.status,...noticePatch,
  });
  return batch.commit();
}
let passed=0,failed=0;
async function check(id,label,run){
  try{await run();passed++;console.log('PASS '+id+' — '+label);}
  catch(e){failed++;console.error('FAIL '+id+' — '+label+': '+e.message);}
}
const readWallet=async(uid='alice')=>(await getDocFromServer(wallet(admin,uid))).data();
const readRecord=async(n)=>(await getDocFromServer(rec(admin,n))).data();
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Admin'});
    await setDoc(doc(db,'admins','admin-b'),{is_active:false,display_name:'Inactive'});
    for(const [uid,available,earned,spent] of [['alice',70,100,30],['bob',5,25,20]]){
      await setDoc(wallet(db,uid),{full_name:uid,available_points:available,
        earned_points:earned,spent_points:spent,last_operation_id:null,updated_at:t,created_at:t});
    }
    await setDoc(doc(db,'materials','MAT-001'),{name:'Plastic',is_active:true,points_per_kg:12});
    await setDoc(doc(db,'materials','MAT-002'),{name:'Paper',is_active:true,points_per_kg:5});
    await setDoc(doc(db,'recycling_centres','CTR-001'),{name:'Centre A',is_active:true,accepted_material_ids:['MAT-001','MAT-002']});
    await setDoc(doc(db,'recycling_centres','CTR-002'),{name:'Centre B',is_active:true,accepted_material_ids:['MAT-002']});
    for(let n=1;n<=8;n++)await setDoc(rec(db,n),fixture(n,
      n===2?{owner:'bob'}:n===3?{status:'PENDING',evidence:false}:
      n===4?{status:'REJECTED'}:n===5?{status:'PENDING'}:{}));
  });
  await check('D7E-01','Approved edit increases wallet using historical rate',async()=>{
    await assertSucceeds(adjustment(admin,1,1,{weight:3}));
    const r=await readRecord(1),p=await readWallet();
    assert.equal(r.awarded_points,30);assert.equal(r.points_per_kg_at_verification,10);
    assert.equal(r.submitted_weight_kg,2.5);assert.equal(p.available_points,80);
    assert.equal(p.earned_points,110);assert.equal(p.spent_points,30);
    const n=(await getDocFromServer(notice(alice,1))).data();
    assert.equal(n.previous_award,20);assert.equal(n.new_award,30);assert.equal(n.points_delta,10);
  });
  await check('D7E-02','Approved edit decreases wallet by exact delta',async()=>{
    await assertSucceeds(adjustment(admin,1,2,{weight:1.5}));
    assert.equal((await readRecord(1)).awarded_points,15);assert.equal((await readWallet()).available_points,65);
  });
  await check('D7E-03','Changed material uses current rate and compatible centre',async()=>{
    await assertSucceeds(adjustment(admin,1,3,{material:'MAT-002',centre:'CTR-002',weight:2}));
    const r=await readRecord(1);
    assert.equal(r.awarded_points,10);assert.equal(r.points_per_kg_at_verification,5);
    assert.equal(r.verified_centre_id,'CTR-002');assert.equal((await readWallet()).available_points,60);
  });
  await check('D7E-04','Approved to rejected reverses contribution',async()=>{
    await assertSucceeds(adjustment(admin,1,4,{status:'REJECTED',material:'MAT-002',centre:'CTR-002'}));
    assert.equal((await readWallet()).available_points,50);assert.equal((await readRecord(1)).points_credited,false);
  });
  await check('D7E-05','Reapproval through correction uses current material rate',async()=>{
    await assertSucceeds(adjustment(admin,1,5,{weight:2}));
    assert.equal((await readRecord(1)).awarded_points,24);assert.equal((await readWallet()).available_points,74);
  });
  await check('D7E-06','Soft delete reverses credit but preserves historical award',async()=>{
    await assertSucceeds(adjustment(admin,1,6,{remove:true}));
    const r=await readRecord(1),p=await readWallet();
    assert.equal(r.is_deleted,true);assert.equal(r.awarded_points,24);assert.equal(r.points_credited,false);
    assert.equal(p.available_points,50);assert.equal(p.earned_points,80);
    await assertFails(getDocFromServer(rec(alice,1)));
    await assertSucceeds(getDocFromServer(rec(admin,1)));
  });
  await check('D7E-07','Repeated deletion and physical deletion denied',async()=>{
    await assertFails(adjustment(admin,1,7,{remove:true}));
    await assertFails(deleteDoc(rec(admin,1)));
  });
  await check('D7E-08','Insufficient available balance rejects reversal atomically',async()=>{
    await assertFails(adjustment(admin,2,8,{remove:true}));
    await assertFails(adjustment(admin,2,9,{weight:0.5}));
    assert.equal((await readRecord(2)).is_deleted,false);
    assert.equal((await readWallet('bob')).available_points,5);
    assert.equal((await getDocFromServer(notice(admin,8))).exists(),false);
  });
  await check('D7E-09','Pending deletion does not alter wallet',async()=>{
    await assertSucceeds(adjustment(admin,3,10,{remove:true}));
    assert.equal((await readWallet()).available_points,50);
  });
  await check('D7E-10','Rejected record edit and deletion are zero delta',async()=>{
    await assertSucceeds(adjustment(admin,4,11,{status:'REJECTED'}));
    await assertSucceeds(adjustment(admin,4,12,{remove:true}));
    assert.equal((await readWallet()).available_points,50);
  });
  await check('D7E-11','Normal user and inactive admin cannot adjust',async()=>{
    await assertFails(adjustment(alice,5,13));
    await assertFails(adjustment(inactive,5,13));
  });
  await check('D7E-12','Correction missing wallet or notice denied',async()=>{
    await assertFails(adjustment(admin,5,13,{skipWallet:true}));
    await assertFails(adjustment(admin,5,13,{skipNotice:true}));
  });
  await check('D7E-13','Wallet and notice without record transition denied',()=>assertFails(adjustment(admin,5,13,{skipRecord:true})));
  await check('D7E-14','Wrong owner or delta denied',async()=>{
    await assertFails(adjustment(admin,5,13,{walletUid:'bob'}));
    await assertFails(adjustment(admin,5,13,{walletPatch:{available_points:999}}));
    await assertFails(adjustment(admin,5,13,{walletPatch:{spent_points:0}}));
  });
  await check('D7E-15','Forged award and historical repricing denied',async()=>{
    await assertFails(adjustment(admin,6,13,{recordPatch:{awarded_points:100}}));
    await assertFails(adjustment(admin,6,13,{recordPatch:{points_per_kg_at_verification:12,awarded_points:36}}));
  });
  await check('D7E-16','Incompatible centre and fake original fields denied',async()=>{
    await assertFails(adjustment(admin,5,13,{centre:'CTR-002'}));
    await assertFails(adjustment(admin,5,13,{recordPatch:{submitted_weight_kg:99}}));
    await assertFails(adjustment(admin,5,13,{recordPatch:{evidence_path:'fake.jpg'}}));
  });
  await check('D7E-17','Forged audit notice and creator denied',async()=>{
    await assertFails(adjustment(admin,5,13,{noticePatch:{points_delta:999}}));
    await assertFails(adjustment(admin,5,13,{noticePatch:{recipient_uid:'bob'}}));
    await assertFails(adjustment(admin,5,13,{noticePatch:{created_by:'admin-b'}}));
    await assertFails(updateDoc(notice(admin,1),{points_delta:99}));
    await assertFails(deleteDoc(notice(admin,1)));
  });
  await check('D7E-18','Zero delta cannot be used to write wallet',()=>assertFails(adjustment(admin,5,13,{status:'PENDING',forceWallet:true})));
  await check('D7E-19','Pending correction remains uncredited and may later approve',async()=>{
    await assertSucceeds(adjustment(admin,5,14,{status:'PENDING'}));
    assert.equal((await readWallet()).available_points,50);
    await assertSucceeds(adjustment(admin,5,15,{weight:2}));
    assert.equal((await readWallet()).available_points,74);
  });
  await check('D7E-20','Operation ID reuse denied on another record',async()=>{
    // Establish a dedicated zero-delta operation independently of D7E-19.
    await assertSucceeds(adjustment(admin,8,20,{weight:2}));
    const existing=await getDocFromServer(notice(admin,20));
    assert.equal(existing.exists(),true);
    assert.equal(existing.data().record_id,rid(8));
    assert.equal(existing.data().points_delta,0);
    const previous=await readRecord(6);
    const before=await readWallet();
    await assertFails(adjustment(admin,6,20));
    assert.deepEqual(await readRecord(6),previous);
    assert.deepEqual(await readWallet(),before);
    assert.equal((await getDocFromServer(notice(admin,20))).data().record_id,rid(8));
  });
  await check('D7E-21','Evidence-less edit cannot approve',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(rec(ctx.firestore(),7),{
      status:'PENDING',awarded_points:0,points_credited:false,evidence_path:null,evidence_name:null,
      last_operation_id:null,
    }));
    await assertFails(adjustment(admin,7,16));
  });
  await check('D7E-22','Denied operations leave records and wallet intact',async()=>{
    assert.equal((await readRecord(6)).awarded_points,20);
    assert.equal((await readWallet()).available_points,74);
    assert.equal((await getDocFromServer(notice(admin,13))).exists(),false);
  });
  console.log('D7.6 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 22 total');
  if(failed||passed!==22)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
