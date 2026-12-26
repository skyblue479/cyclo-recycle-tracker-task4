// D7.5 local-only tests. Evidence references below are trusted emulator fixtures,
// NOT actual uploaded objects. Never seed these into a live project.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDocFromServer, setDoc, updateDoc, serverTimestamp, Timestamp, writeBatch, runTransaction } from 'firebase/firestore';
const host='127.0.0.1',port=8088,projectId='demo-cyclo-c8';
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port) throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId,firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const id=n=>'REC-'+n.toString(16).padStart(32,'0');
const record=(db,n)=>doc(db,'records',id(n));
const notice=(db,n)=>doc(db,'notifications',id(n));
const wallet=(db,uid='alice')=>doc(db,'users',uid);
const time=Timestamp.fromMillis(1798156800000);
const pending=(n,evidence=true)=>({
  user_id:'alice',user_name_snapshot:'Alice Example',
  submitted_material_id:'MAT-001',submitted_material_name:'Plastic',
  submitted_centre_id:'CTR-001',submitted_centre_name:'Centre A',
  submitted_weight_kg:2.5,points_per_kg_at_submission:10,estimated_points:25,
  evidence_path:evidence?'evidence/alice/'+id(n)+'/photo.jpg':null,
  evidence_name:evidence?'photo.jpg':null,status:'PENDING',
  verified_material_id:null,verified_material_name:null,
  verified_centre_id:null,verified_centre_name:null,verified_weight_kg:null,
  points_per_kg_at_verification:null,awarded_points:0,points_credited:false,
  rejection_reason:null,admin_notes:'',verified_by:null,verified_at:null,
  is_deleted:false,deleted_by:null,deleted_at:null,last_operation_id:null,
  created_at:time,updated_at:time,
});
const decision=(n,patch={})=>({
  status:'APPROVED',verified_material_id:'MAT-001',verified_material_name:'Plastic',
  verified_weight_kg:2,points_per_kg_at_verification:10,awarded_points:20,
  points_credited:true,rejection_reason:null,verified_by:'admin-a',
  verified_at:serverTimestamp(),updated_at:serverTimestamp(),last_operation_id:id(n),...patch,
});
const rejected=(n,patch={})=>decision(n,{
  status:'REJECTED',verified_material_id:null,verified_material_name:null,
  verified_weight_kg:null,points_per_kg_at_verification:null,awarded_points:0,
  points_credited:false,rejection_reason:'Evidence missing',...patch,
});
const credit=(n,available,earned,award=20,patch={})=>({
  available_points:available+award,earned_points:earned+award,
  last_operation_id:id(n),updated_at:serverTimestamp(),...patch,
});
const notification=(n,patch={})=>({
  recipient_uid:'alice',title:'Submission approved',message:'Your recycling submission has been approved.',
  type:'approved',record_id:id(n),operation_id:id(n),created_by:'admin-a',
  created_at:serverTimestamp(),...patch,
});
const rejectionNotice=n=>notification(n,{title:'Submission rejected',message:'Evidence missing',type:'rejected'});
const admin=dbFor('admin-a'),inactive=dbFor('admin-b'),alice=dbFor('alice'),bob=dbFor('bob');
async function approve(db,n,{recordPatch={},walletPatch={},noticePatch={},walletUid='alice',skipWallet=false,skipNotice=false,skipRecord=false,award=20}={}){
  const p=(await getDocFromServer(wallet(admin,walletUid))).data();
  const batch=writeBatch(db);
  if(!skipRecord)batch.update(record(db,n),decision(n,recordPatch));
  if(!skipWallet)batch.update(wallet(db,walletUid),credit(n,p.available_points,p.earned_points,award,walletPatch));
  if(!skipNotice)batch.set(notice(db,n),notification(n,noticePatch));
  return batch.commit();
}
async function reject(db,n,{recordPatch={},noticePatch={},withCredit=false,skipNotice=false}={}){
  const batch=writeBatch(db);
  batch.update(record(db,n),rejected(n,recordPatch));
  if(!skipNotice)batch.set(notice(db,n),{...rejectionNotice(n),...noticePatch});
  if(withCredit){const p=(await getDocFromServer(wallet(admin))).data();
    batch.update(wallet(db),credit(n,p.available_points,p.earned_points));}
  return batch.commit();
}
let passed=0,failed=0;
async function check(key,label,run){
  try{await run();passed++;console.log('PASS '+key+' — '+label);}
  catch(e){failed++;console.error('FAIL '+key+' — '+label+': '+e.message);}
}
try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    for(const uid of ['alice','bob'])await setDoc(wallet(db,uid),{
      full_name:uid,available_points:5,earned_points:8,spent_points:3,
      last_operation_id:null,created_at:time,updated_at:time,
    });
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Admin A'});
    await setDoc(doc(db,'admins','admin-b'),{is_active:false,display_name:'Admin B'});
    await setDoc(doc(db,'materials','MAT-001'),{name:'Plastic',is_active:true,points_per_kg:10});
    await setDoc(doc(db,'materials','MAT-002'),{name:'Paper',is_active:false,points_per_kg:5});
    for(let n=1;n<=8;n++)await setDoc(record(db,n),pending(n,n!==3));
  });
  await check('D7V-01','Atomic approval credits wallet exactly once and creates notice',async()=>{
    await assertSucceeds(approve(admin,1));
    const r=(await getDocFromServer(record(alice,1))).data();
    const p=(await getDocFromServer(wallet(alice))).data();
    assert.equal(r.status,'APPROVED');assert.equal(r.awarded_points,20);
    assert.equal(r.estimated_points,25);assert.equal(r.points_credited,true);
    assert.equal(p.available_points,25);assert.equal(p.earned_points,28);assert.equal(p.spent_points,3);
    assert.equal(p.last_operation_id,id(1));assert.equal(r.last_operation_id,id(1));
    assert.equal((await getDocFromServer(notice(alice,1))).data().type,'approved');
    await assertFails(getDocFromServer(notice(bob,1)));
  });
  await check('D7V-02','Repeated approval cannot double credit',async()=>{
    await assertFails(approve(admin,1));
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,25);
  });
  await check('D7V-03','Rejection creates notice without wallet credit',async()=>{
    await assertSucceeds(reject(admin,2));
    const r=(await getDocFromServer(record(alice,2))).data();
    assert.equal(r.status,'REJECTED');assert.equal(r.awarded_points,0);
    assert.equal(r.points_credited,false);
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,25);
    assert.equal((await getDocFromServer(notice(alice,2))).data().message,'Evidence missing');
  });
  await check('D7V-04','Evidence-less staged record cannot be approved',()=>assertFails(approve(admin,3)));
  await check('D7V-05','Normal and inactive admin decisions denied',async()=>{
    await assertFails(approve(alice,4));
    await assertFails(approve(inactive,4,{recordPatch:{verified_by:'admin-b'},noticePatch:{created_by:'admin-b'}}));
  });
  await check('D7V-06','Record-only approval denied',()=>assertFails(approve(admin,4,{skipWallet:true,skipNotice:true})));
  await check('D7V-07','Approval without wallet denied',()=>assertFails(approve(admin,4,{skipWallet:true})));
  await check('D7V-08','Approval without notification denied',()=>assertFails(approve(admin,4,{skipNotice:true})));
  await check('D7V-09','Wallet and notice without record transition denied',()=>assertFails(approve(admin,4,{skipRecord:true})));
  await check('D7V-10','Wallet-only direct credit denied',async()=>{
    await assertFails(updateDoc(wallet(admin),credit(4,25,28)));
    await assertFails(updateDoc(wallet(alice),credit(4,25,28)));
  });
  await check('D7V-11','Wrong wallet owner denied',()=>assertFails(approve(admin,4,{walletUid:'bob'})));
  await check('D7V-12','Forged award or rate denied even with matching wallet delta',async()=>{
    await assertFails(approve(admin,4,{recordPatch:{awarded_points:100},award:100}));
    await assertFails(approve(admin,4,{recordPatch:{points_per_kg_at_verification:50,awarded_points:100},award:100}));
  });
  await check('D7V-13','Wrong wallet delta and spent counter modification denied',async()=>{
    await assertFails(approve(admin,4,{award:21}));
    await assertFails(approve(admin,4,{walletPatch:{spent_points:0}}));
  });
  await check('D7V-14','Original submission and evidence mutation denied',async()=>{
    await assertFails(approve(admin,4,{recordPatch:{submitted_weight_kg:99}}));
    await assertFails(approve(admin,4,{recordPatch:{evidence_path:'other.jpg'}}));
    await assertFails(approve(admin,4,{recordPatch:{user_id:'bob'}}));
  });
  await check('D7V-15','Forged verifier and notification fields denied',async()=>{
    await assertFails(approve(admin,4,{recordPatch:{verified_by:'admin-b'}}));
    await assertFails(approve(admin,4,{noticePatch:{recipient_uid:'bob'}}));
    await assertFails(approve(admin,4,{noticePatch:{created_by:'admin-b'}}));
    await assertFails(approve(admin,4,{noticePatch:{type:'rejected'}}));
  });
  await check('D7V-16','Inactive material and invalid weight denied',async()=>{
    await assertFails(approve(admin,4,{recordPatch:{verified_material_id:'MAT-002',verified_material_name:'Paper',points_per_kg_at_verification:5,awarded_points:10},award:10}));
    await assertFails(approve(admin,4,{recordPatch:{verified_weight_kg:0,awarded_points:0},award:0}));
  });
  await check('D7V-17','Rejection needs reason and matching notice, no credit allowed',async()=>{
    await assertFails(reject(admin,4,{recordPatch:{rejection_reason:' '}}));
    await assertFails(reject(admin,4,{skipNotice:true}));
    await assertFails(reject(admin,4,{noticePatch:{message:'Fake'}}));
    await assertFails(reject(admin,4,{withCredit:true}));
  });
  await check('D7V-18','Denied batches preserve record wallet and notice',async()=>{
    const r=(await getDocFromServer(record(alice,4))).data();
    assert.equal(r.status,'PENDING');assert.equal(r.awarded_points,0);
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,25);
    assert.equal((await getDocFromServer(notice(admin,4))).exists(),false);
  });
  await check('D7V-19','Staged record may be rejected but not credited',async()=>{
    await assertSucceeds(reject(admin,3));
    assert.equal((await getDocFromServer(record(alice,3))).data().status,'REJECTED');
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,25);
  });
  await check('D7V-20','Concurrent approval transactions credit only once',async()=>{
    // The SDK/emulator can reject the losing commit with permission-denied
    // rather than retrying it. Only an exact confirmed decision is success.
    const matches=(r,n,weight)=>r?.status==='APPROVED' &&
      r.is_deleted===false && r.points_credited===true &&
      r.last_operation_id===id(5) && r.verified_by==='admin-a' &&
      r.verified_material_id==='MAT-001' && r.verified_weight_kg===weight &&
      n?.type==='approved' && n.record_id===id(5) &&
      n.operation_id===id(5) && n.created_by==='admin-a' &&
      n.recipient_uid===r.user_id &&
      n.title==='Submission approved' &&
      n.message==='Your recycling submission has been approved.';
    const send=async(weight=2)=>{
      try{
        await runTransaction(admin,async tx=>{
          const role=await tx.get(doc(admin,'admins','admin-a'));
          assert.equal(role.data().is_active,true);
          const r=await tx.get(record(admin,5));
          const p=await tx.get(wallet(admin));
          const n=await tx.get(notice(admin,5));
          if(matches(r.data(),n.data(),weight))return;
          if(r.data().status!=='PENDING')throw new Error('Conflicting decision');
          const award=Math.round(weight*10);
          tx.update(record(admin,5),decision(5,{verified_weight_kg:weight,awarded_points:award}));
          tx.update(wallet(admin),credit(5,p.data().available_points,p.data().earned_points,award));
          tx.set(notice(admin,5),notification(5));
        });
      }catch(error){
        if(!['permission-denied','aborted'].includes(error.code))throw error;
        const role=await getDocFromServer(doc(admin,'admins','admin-a'));
        const r=await getDocFromServer(record(admin,5));
        const n=await getDocFromServer(notice(admin,5));
        const finalRole=await getDocFromServer(doc(admin,'admins','admin-a'));
        if(role.data().is_active!==true || finalRole.data().is_active!==true ||
            !matches(r.data(),n.data(),weight))throw error;
      }
    };
    const results=await Promise.allSettled([send(),send()]);
    for(const result of results)if(result.status==='rejected')throw result.reason;
    const r=(await getDocFromServer(record(alice,5))).data();
    const n=(await getDocFromServer(notice(alice,5))).data();
    assert.ok(matches(r,n,2));
    assert.equal(r.awarded_points,20);
    const p=(await getDocFromServer(wallet(alice))).data();
    assert.equal(p.available_points,45);
    assert.equal(p.earned_points,48);
    assert.equal(p.spent_points,3);
    assert.equal(p.last_operation_id,id(5));
    await assert.rejects(send(3));
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,45);
  });
  await check('D7V-21','Zero-rounded award still requires linked wallet transaction',async()=>{
    const opts={recordPatch:{verified_weight_kg:0.01,awarded_points:0},award:0};
    await assertFails(approve(admin,6,{...opts,skipWallet:true}));
    await assertSucceeds(approve(admin,6,opts));
    const p=(await getDocFromServer(wallet(alice))).data();
    assert.equal(p.available_points,45);assert.equal(p.last_operation_id,id(6));
  });
  await check('D7V-22','Current rate snapshot required after rate change',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'materials','MAT-001'),{points_per_kg:12}));
    await assertFails(approve(admin,7));
    await assertSucceeds(approve(admin,7,{recordPatch:{points_per_kg_at_verification:12,awarded_points:24},award:24}));
    assert.equal((await getDocFromServer(wallet(alice))).data().available_points,69);
  });
  await check('D7V-23','Revoked admin cannot decide',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>updateDoc(doc(ctx.firestore(),'admins','admin-a'),{is_active:false}));
    await assertFails(updateDoc(record(admin,8),decision(8)));
  });
  console.log('D7.5 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 23 total');
  if(failed||passed!==23)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
