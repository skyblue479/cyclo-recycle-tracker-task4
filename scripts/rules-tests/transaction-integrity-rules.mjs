// D7.8 — connected wallet lifecycle, local emulator only.
// The sole privileged record mutation is a simulated evidence attachment.
// It is NOT an implementation of Phase F and creates no storage object.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, query, where, getDocsFromServer, getDocFromServer,
  setDoc, updateDoc, writeBatch, runTransaction, serverTimestamp, Timestamp } from 'firebase/firestore';

const projectId='demo-cyclo-c8',host='127.0.0.1',port=8088;
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port)throw new Error('Designated local emulator required.');
const env=await initializeTestEnvironment({projectId,firestore:{host,port,
  rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')}});
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const alice=dbFor('alice'),bob=dbFor('bob'),admin=dbFor('admin-a');
const id=(prefix,n)=>prefix+'-'+n.toString(16).padStart(32,'0');
const rec=n=>id('REC',n),adj=n=>id('ADJ',n),rdm=n=>id('RDM',n),ann=id('ANN',1);
const user=(db,uid='alice')=>doc(db,'users',uid);
const record=(db,key)=>doc(db,'records',key);
const receipt=(db,key)=>doc(db,'redemptions',key);
const notice=(db,key)=>doc(db,'notifications',key);
const state=(db,uid,key)=>doc(db,'users',uid,'notification_states',key);
const material=db=>doc(db,'materials','MAT-001');
const centre=db=>doc(db,'recycling_centres','CTR-001');
const voucher=db=>doc(db,'vouchers','VCH-001');
const stamp=()=>serverTimestamp();
const contribution=d=>d.is_deleted===false&&d.points_credited===true?d.awarded_points:0;
async function register(db,uid){
  const batch=writeBatch(db);
  batch.set(user(db,uid),{full_name:'Test '+uid,username:uid,username_normalized:uid,
    email:uid+'@example.com',earned_points:0,spent_points:0,available_points:0,
    last_operation_id:null,created_at:stamp(),updated_at:stamp()});
  batch.set(doc(db,'usernames',uid),{user_id:uid,created_at:stamp()});
  return batch.commit();
}
async function stage(key,weight){
  return setDoc(record(alice,key),{
    user_id:'alice',user_name_snapshot:'Test alice',submitted_material_id:'MAT-001',
    submitted_material_name:'Plastic',submitted_centre_id:'CTR-001',submitted_centre_name:'Centre A',
    submitted_weight_kg:weight,points_per_kg_at_submission:10,estimated_points:Math.round(weight*10),
    evidence_path:null,evidence_name:null,status:'PENDING',verified_material_id:null,
    verified_material_name:null,verified_centre_id:null,verified_centre_name:null,
    verified_weight_kg:null,points_per_kg_at_verification:null,awarded_points:0,
    points_credited:false,rejection_reason:null,admin_notes:'',verified_by:null,verified_at:null,
    is_deleted:false,deleted_by:null,deleted_at:null,last_operation_id:null,
    created_at:stamp(),updated_at:stamp(),
  });
}
async function attachFixture(key){
  await env.withSecurityRulesDisabled(async ctx=>{
    await updateDoc(record(ctx.firestore(),key),{
      evidence_path:'emulator-fixture/alice/'+key+'/photo.jpg',evidence_name:'photo.jpg',updated_at:stamp(),
    });
  });
}
function initialNotice(key,status,reason){
  const approved=status==='APPROVED';
  return {recipient_uid:'alice',title:approved?'Submission approved':'Submission rejected',
    message:approved?'Your recycling submission has been approved.':reason,
    type:approved?'approved':'rejected',record_id:key,operation_id:key,
    created_by:'admin-a',created_at:stamp()};
}
async function verify(key,weight,{reject=false}={}){
  return runTransaction(admin,async tx=>{
    const r=(await tx.get(record(admin,key))).data();
    const p=(await tx.get(user(admin))).data();
    const m=(await tx.get(material(admin))).data();
    const award=reject?0:Math.round(weight*m.points_per_kg);
    const status=reject?'REJECTED':'APPROVED',reason=reject?'Missing evidence':null;
    assert.equal(r.status,'PENDING');
    tx.update(record(admin,key),{status,verified_material_id:reject?null:'MAT-001',
      verified_material_name:reject?null:m.name,verified_weight_kg:reject?null:weight,
      points_per_kg_at_verification:reject?null:m.points_per_kg,
      awarded_points:award,points_credited:!reject,rejection_reason:reason,
      verified_by:'admin-a',verified_at:stamp(),updated_at:stamp(),last_operation_id:key});
    if(!reject)tx.update(user(admin),{available_points:p.available_points+award,
      earned_points:p.earned_points+award,last_operation_id:key,updated_at:stamp()});
    tx.set(notice(admin,key),initialNotice(key,status,reason));
  });
}
async function correct(key,op,weight,{remove=false}={}){
  return runTransaction(admin,async tx=>{
    const old=(await tx.get(record(admin,key))).data();
    const p=(await tx.get(user(admin))).data();
    const m=(await tx.get(material(admin))).data();
    const c=(await tx.get(centre(admin))).data();
    assert.equal(old.is_deleted,false);
    const rate=old.status==='APPROVED'?old.points_per_kg_at_verification:m.points_per_kg;
    const previous=contribution(old),next=remove?0:Math.round(weight*rate),delta=next-previous;
    const patch=remove?{is_deleted:true,points_credited:false,deleted_by:'admin-a',deleted_at:stamp()}:
      {status:'APPROVED',verified_material_id:'MAT-001',verified_material_name:m.name,
      verified_centre_id:'CTR-001',verified_centre_name:c.name,verified_weight_kg:weight,
      points_per_kg_at_verification:rate,awarded_points:next,points_credited:true,
      rejection_reason:null,admin_notes:'Lifecycle correction',verified_by:'admin-a',verified_at:stamp()};
    tx.update(record(admin,key),{...patch,last_operation_id:op,updated_at:stamp()});
    if(delta!==0)tx.update(user(admin),{available_points:p.available_points+delta,
      earned_points:p.earned_points+delta,last_operation_id:op,updated_at:stamp()});
    tx.set(notice(admin,op),{recipient_uid:'alice',title:remove?'Submission deleted':'Submission updated',
      message:remove?'Your recycling submission has been removed.':'Your recycling submission has been updated.',
      type:remove?'deleted':'updated',record_id:key,operation_id:op,created_by:'admin-a',
      created_at:stamp(),previous_award:previous,new_award:next,points_delta:delta,
      previous_status:old.status,new_status:remove?'DELETED':'APPROVED'});
  });
}
function redemptionData(op,v){
  return {user_id:'alice',voucher_id:'VCH-001',voucher_name:v.name,merchant:v.merchant,
    points_spent:v.points_cost,code:op,operation_id:op,redeemed_at:stamp(),
    expires_at:Timestamp.fromMillis(Date.now()+30*86400000)};
}
async function redeem(op){
  return runTransaction(alice,async tx=>{
    const p=(await tx.get(user(alice))).data();
    const v=(await tx.get(voucher(alice))).data();
    tx.update(user(alice),{available_points:p.available_points-v.points_cost,
      spent_points:p.spent_points+v.points_cost,last_operation_id:op,updated_at:stamp()});
    tx.set(receipt(alice,op),redemptionData(op,v));
  });
}
// Independent reconciliation from authoritative documents, not from cached totals.
async function reconcile(earned,spent,uid='alice'){
  const p=(await getDocFromServer(user(admin,uid))).data();
  const records=await getDocsFromServer(query(collection(admin,'records'),where('user_id','==',uid)));
  const receipts=await getDocsFromServer(query(collection(admin,'redemptions'),where('user_id','==',uid)));
  const sumEarned=records.docs.reduce((sum,r)=>sum+contribution(r.data()),0);
  const sumSpent=receipts.docs.reduce((sum,r)=>sum+r.data().points_spent,0);
  assert.equal(sumEarned,earned);assert.equal(sumSpent,spent);
  assert.equal(p.earned_points,sumEarned);assert.equal(p.spent_points,sumSpent);
  assert.equal(p.available_points,sumEarned-sumSpent);assert.ok(p.available_points>=0);
  console.log('  WALLET '+uid+': earned='+earned+' spent='+spent+' available='+p.available_points);
  return p;
}
let passed=0,failed=0;
const total=17;
// Sequential lifecycle: stop on first failure rather than report cascading failures.
async function step(key,label,run){
  try{await run();passed++;console.log('PASS '+key+' — '+label);}
  catch(e){failed++;console.error('FAIL '+key+' — '+label+': '+e.message);throw e;}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Lifecycle Admin'});
    await setDoc(material(db),{name:'Plastic',points_per_kg:10,is_active:true,created_at:stamp(),updated_at:stamp()});
    await setDoc(centre(db),{name:'Centre A',address:'Demo',operating_hours:'Daily',note:'',
      latitude:null,longitude:null,accepted_material_ids:['MAT-001'],is_active:true,
      created_at:stamp(),updated_at:stamp()});
    await setDoc(voucher(db),{name:'Demo voucher',merchant:'Demo merchant',points_cost:200,is_active:true});
  });
  await step('D7I-01','Register two real rules-authorized zero-wallet profiles',async()=>{
    await assertSucceeds(register(alice,'alice'));await assertSucceeds(register(bob,'bob'));
    await reconcile(0,0);await reconcile(0,0,'bob');
  });
  await step('D7I-02','Stage two records and preserve zero wallet',async()=>{
    await assertSucceeds(stage(rec(1),25));await assertSucceeds(stage(rec(2),5));
    await reconcile(0,0);
  });
  await step('D7I-03','Evidence gate denies owner attachment and premature approval',async()=>{
    await assertFails(updateDoc(record(alice,rec(1)),{evidence_path:'fake.jpg'}));
    await assertFails(verify(rec(1),25));
    await reconcile(0,0);
  });
  await step('D7I-04','Trusted emulator evidence fixture then approval credits 250',async()=>{
    await attachFixture(rec(1));
    await assertSucceeds(verify(rec(1),25));
    await reconcile(250,0);
    const n=(await getDocFromServer(notice(alice,rec(1)))).data();
    assert.equal(n.type,'approved');assert.equal(n.created_by,'admin-a');
  });
  await step('D7I-05','Rejection of second staged record adds no credit',async()=>{
    await assertSucceeds(verify(rec(2),5,{reject:true}));
    await reconcile(250,0);
  });
  await step('D7I-06','Admin updates catalogue rate, correction retains historical rate',async()=>{
    await assertSucceeds(updateDoc(material(admin),{points_per_kg:12,updated_at:stamp()}));
    await assertSucceeds(correct(rec(1),adj(1),30));
    const r=(await getDocFromServer(record(alice,rec(1)))).data();
    assert.equal(r.points_per_kg_at_verification,10);assert.equal(r.awarded_points,300);
    await reconcile(300,0);
  });
  await step('D7I-07','Redeem 200 points and preserve historical award',async()=>{
    await assertSucceeds(redeem(rdm(1)));await reconcile(300,200);
    const receiptData=(await getDocFromServer(receipt(alice,rdm(1)))).data();
    assert.equal(receiptData.points_spent,200);
  });
  await step('D7I-08','Post-redemption correction reverses 50 points',async()=>{
    await assertSucceeds(correct(rec(1),adj(2),25));await reconcile(250,200);
  });
  await step('D7I-09','Reject reversal that would make wallet negative',async()=>{
    await assertFails(correct(rec(1),adj(3),0,{remove:true}));
    await reconcile(250,200);
    assert.equal((await getDocFromServer(record(admin,rec(1)))).data().is_deleted,false);
    assert.equal((await getDocFromServer(notice(admin,adj(3)))).exists(),false);
  });
  await step('D7I-10','Delete rejected record with zero wallet adjustment',async()=>{
    await assertSucceeds(correct(rec(2),adj(4),0,{remove:true}));
    await reconcile(250,200);
    await assertFails(getDocFromServer(record(alice,rec(2))));
    assert.equal((await getDocFromServer(record(admin,rec(2)))).data().is_deleted,true);
  });
  await step('D7I-11','Broadcast and independent owner notification states',async()=>{
    await assertSucceeds(setDoc(notice(admin,ann),{recipient_uid:null,title:'Campaign',
      message:'Recycle today',type:'announcement',record_id:null,operation_id:ann,
      created_by:'admin-a',created_at:stamp()}));
    await assertSucceeds(setDoc(state(alice,'alice',ann),{is_read:true,is_hidden:false,updated_at:stamp()}));
    await assertSucceeds(setDoc(state(bob,'bob',ann),{is_read:false,is_hidden:true,updated_at:stamp()}));
    assert.equal((await getDocFromServer(state(alice,'alice',ann))).data().is_hidden,false);
    assert.equal((await getDocFromServer(state(bob,'bob',ann))).data().is_hidden,true);
    await assertFails(getDocFromServer(state(bob,'alice',ann)));
    await reconcile(250,200);
  });
  await step('D7I-12','Replay, cross-owner access and direct counter tampering denied',async()=>{
    await assertFails(redeem(rdm(1)));
    await assertFails(getDocFromServer(receipt(bob,rdm(1))));
    await assertFails(updateDoc(user(alice),{available_points:999,earned_points:1199}));
    await assertFails(updateDoc(user(admin),{available_points:999,earned_points:1199}));
    await reconcile(250,200);await reconcile(0,0,'bob');
  });
  await step('D7I-13','Additional legitimate credit makes reversal affordable',async()=>{
    // New submission now uses the updated 12 pt rate. Reset catalogue via authorized update
    // to 10 before stage to reuse the exact staged-schema helper.
    await assertSucceeds(updateDoc(material(admin),{points_per_kg:10,updated_at:stamp()}));
    await assertSucceeds(stage(rec(3),30));await attachFixture(rec(3));
    await assertSucceeds(verify(rec(3),30));await reconcile(550,200);
    await assertSucceeds(correct(rec(1),adj(5),0,{remove:true}));await reconcile(300,200);
    const old=(await getDocFromServer(record(admin,rec(1)))).data();
    assert.equal(old.awarded_points,250);assert.equal(old.points_credited,false);
  });
  await step('D7I-14','One debit cannot authorize two receipts in the same batch',async()=>{
    // Fund both vouchers so the test does not depend on insufficient funds.
    await assertSucceeds(correct(rec(3),adj(6),70));await reconcile(700,200);
    const p=(await getDocFromServer(user(alice))).data();
    const v=(await getDocFromServer(voucher(alice))).data();
    const batch=writeBatch(alice);
    batch.update(user(alice),{available_points:p.available_points-v.points_cost,
      spent_points:p.spent_points+v.points_cost,last_operation_id:rdm(2),updated_at:stamp()});
    batch.set(receipt(alice,rdm(2)),redemptionData(rdm(2),v));
    batch.set(receipt(alice,rdm(3)),redemptionData(rdm(3),v));
    await assertFails(batch.commit());await reconcile(700,200);
    assert.equal((await getDocFromServer(receipt(admin,rdm(2)))).exists(),false);
    assert.equal((await getDocFromServer(receipt(admin,rdm(3)))).exists(),false);
  });
  await step('D7I-15','Concurrent correction versus redemption cannot overspend',async()=>{
    // Balance 500. Correction reverses 400; redemption costs 200.
    // Only one can commit. Each path uses its own authenticated transaction.
    const results=await Promise.allSettled([correct(rec(3),adj(7),30),redeem(rdm(4))]);
    assert.equal(results.filter(x=>x.status==='fulfilled').length,1);
    assert.equal(results.filter(x=>x.status==='rejected').length,1);
    if(results[0].status==='fulfilled')await reconcile(300,200);
    else await reconcile(700,400);
  });
  await step('D7I-16','Final independent reconciliation and immutable audit history',async()=>{
    const r=(await getDocFromServer(record(admin,rec(3)))).data();
    const receipts=await getDocsFromServer(query(collection(alice,'redemptions'),where('user_id','==','alice')));
    await reconcile(r.awarded_points,receipts.docs.reduce((sum,x)=>sum+x.data().points_spent,0));
    for(const op of [adj(1),adj(2),adj(4),adj(5),adj(6)]){
      const n=(await getDocFromServer(notice(alice,op))).data();
      assert.equal(n.new_award-n.previous_award,n.points_delta);
      await assertFails(updateDoc(notice(admin,op),{points_delta:999}));
    }
    await assertFails(updateDoc(receipt(admin,rdm(1)),{points_spent:1}));
    await reconcile(0,0,'bob');
  });
  await step('D7I-17','Revoked admin denied and final balances remain consistent',async()=>{
    const before=await getDocFromServer(user(alice));
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'admins','admin-a'),{is_active:false}));
    await assertFails(correct(rec(3),adj(8),35));
    await assertFails(getDocFromServer(record(admin,rec(1))));
    const after=await getDocFromServer(user(alice));
    assert.deepEqual(after.data(),before.data());
  });
}catch(error){
  if(failed===0){failed++;console.error('FAIL SETUP — '+error.message);}
}finally{
  console.log('D7.8 LIFECYCLE SUMMARY: '+passed+' passed, '+failed+' failed, '+Math.max(0,total-passed-failed)+' not run, '+total+' total');
  if(failed||passed!==total)process.exitCode=1;
  try{await env.clearFirestore();}finally{await env.cleanup();}
}
