// D7.7: emulator-only voucher redemption, exact debit and concurrent spending.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, collection, query, where, getDocsFromServer, getDocFromServer, setDoc, updateDoc, deleteDoc, serverTimestamp, Timestamp, writeBatch, runTransaction } from 'firebase/firestore';
const host='127.0.0.1',port=8088,projectId='demo-cyclo-c8';
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port)throw new Error('Local emulator required.');
const env=await initializeTestEnvironment({
  projectId,firestore:{host,port,rules:readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8')},
});
const dbFor=uid=>env.authenticatedContext(uid,{email:uid+'@example.com'}).firestore();
const alice=dbFor('alice'),bob=dbFor('bob'),carol=dbFor('carol'),admin=dbFor('admin-a'),anon=env.unauthenticatedContext().firestore();
const id=n=>'RDM-'+n.toString(16).padStart(32,'0');
const redemption=(db,n)=>doc(db,'redemptions',id(n));
const wallet=(db,uid)=>doc(db,'users',uid);
const voucher=(db,v)=>doc(db,'vouchers',v);
const expiry=()=>Timestamp.fromMillis(Date.now()+30*86400000);
const fixtureTime=Timestamp.fromMillis(1798156800000);
const data=(n,uid='alice',patch={})=>({
  user_id:uid,voucher_id:'VCH-001',voucher_name:'Demo voucher',
  merchant:'Demo merchant',points_spent:200,code:id(n),
  redeemed_at:serverTimestamp(),expires_at:expiry(),operation_id:id(n),...patch,
});
const debit=(p,n,cost,patch={})=>({
  available_points:p.available_points-cost,spent_points:p.spent_points+cost,
  last_operation_id:id(n),updated_at:serverTimestamp(),...patch,
});
const readWallet=async(uid)=>(await getDocFromServer(wallet(admin,uid))).data();
async function spend(db,n,{uid='alice',redemptionPatch={},walletPatch={},walletUid=uid,
    cost=200,skipWallet=false,skipRedemption=false}={}){
  const p=await readWallet(walletUid);
  const batch=writeBatch(db);
  if(!skipWallet)batch.update(wallet(db,walletUid),debit(p,n,cost,walletPatch));
  if(!skipRedemption)batch.set(redemption(db,n),data(n,uid,redemptionPatch));
  return batch.commit();
}
async function send(db,n,uid,voucherId='VCH-001',expectedCost=200){
  try{
    await runTransaction(db,async tx=>{
      const v=(await tx.get(voucher(db,voucherId))).data();
      const p=(await tx.get(wallet(db,uid))).data();
      if(!v?.is_active||v.points_cost!==expectedCost)throw new Error('Voucher unavailable or price changed');
      if(p.available_points<expectedCost||p.last_operation_id===id(n))throw new Error('Insufficient points or prior operation');
      tx.update(wallet(db,uid),debit(p,n,expectedCost));
      tx.set(redemption(db,n),data(n,uid,{
        voucher_id:voucherId,voucher_name:v.name,merchant:v.merchant,points_spent:expectedCost,
      }));
    });
  }catch(error){
    // Do not retry the debit on an uncertain result; only confirm matching
    // committed history belonging to this authenticated user.
    let confirmed=false;
    try{
      const snap=await getDocFromServer(redemption(db,n)),d=snap.data();
      confirmed=snap.exists()&&d.user_id===uid&&d.voucher_id===voucherId&&
        d.operation_id===id(n)&&d.code===id(n)&&d.points_spent===expectedCost;
    }catch{/* Missing/foreign record stays a failure. */}
    if(!confirmed)throw error;
  }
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
    for(const [uid,available,earned,spent] of [['alice',500,600,100],['bob',250,250,0],['carol',200,200,0]]){
      await setDoc(wallet(db,uid),{full_name:uid,available_points:available,earned_points:earned,
        spent_points:spent,last_operation_id:null,created_at:fixtureTime,updated_at:fixtureTime});
    }
    await setDoc(doc(db,'admins','admin-a'),{is_active:true,display_name:'Admin'});
    for(const [v,name,cost,active] of [['VCH-001','Demo voucher',200,true],
        ['VCH-002','Exact balance voucher',300,true],['VCH-003','Inactive voucher',100,false]]){
      await setDoc(voucher(db,v),{name,merchant:'Demo merchant',points_cost:cost,is_active:active});
    }
  });
  await check('D7R-01','Atomic redemption creates receipt and exact wallet debit',async()=>{
    await assertSucceeds(spend(alice,1));
    const p=await readWallet('alice'),d=(await getDocFromServer(redemption(alice,1))).data();
    assert.equal(p.available_points,300);assert.equal(p.earned_points,600);assert.equal(p.spent_points,300);
    assert.equal(p.last_operation_id,id(1));assert.equal(d.operation_id,id(1));
    assert.equal(d.code,id(1));assert.equal(d.points_spent,200);
    assert.ok(Math.abs(d.expires_at.toMillis()-d.redeemed_at.toMillis()-30*86400000)<=5*60000);
  });
  await check('D7R-02','Owner/admin read and owner query; foreign and anonymous denied',async()=>{
    await assertSucceeds(getDocFromServer(redemption(admin,1)));
    await assertFails(getDocFromServer(redemption(bob,1)));
    await assertFails(getDocFromServer(redemption(anon,1)));
    const result=await assertSucceeds(getDocsFromServer(query(collection(alice,'redemptions'),where('user_id','==','alice'))));
    assert.equal(result.size,1);
  });
  await check('D7R-03','Standalone redemption creation and wallet debit denied',async()=>{
    await assertFails(spend(alice,2,{skipWallet:true}));
    await assertFails(spend(alice,2,{skipRedemption:true}));
  });
  await check('D7R-04','Foreign wallet, forged owner and anonymous writes denied',async()=>{
    await assertFails(spend(bob,2));
    await assertFails(spend(alice,2,{walletUid:'bob'}));
    await assertFails(spend(anon,2));
    await assertFails(spend(admin,2)); // admin cannot debit on behalf of alice
  });
  await check('D7R-05','Wrong cost and matching illicit debit rejected',async()=>{
    await assertFails(spend(alice,2,{cost:100,redemptionPatch:{points_spent:100}}));
    await assertFails(spend(alice,2,{cost:0,redemptionPatch:{points_spent:0}}));
    await assertFails(spend(alice,2,{cost:-100,redemptionPatch:{points_spent:-100}}));
  });
  await check('D7R-06','Wrong debit and earned counter modification rejected',async()=>{
    await assertFails(spend(alice,2,{cost:201}));
    await assertFails(spend(alice,2,{walletPatch:{spent_points:299}}));
    await assertFails(spend(alice,2,{walletPatch:{earned_points:800}}));
  });
  await check('D7R-07','Inactive or missing voucher denied',async()=>{
    await assertFails(spend(alice,2,{cost:100,redemptionPatch:{voucher_id:'VCH-003',voucher_name:'Inactive voucher',points_spent:100}}));
    await assertFails(spend(alice,2,{redemptionPatch:{voucher_id:'VCH-MISSING'}}));
  });
  await check('D7R-08','Forged voucher name or merchant denied',async()=>{
    await assertFails(spend(alice,2,{redemptionPatch:{voucher_name:'Fake'}}));
    await assertFails(spend(alice,2,{redemptionPatch:{merchant:'Fake'}}));
  });
  await check('D7R-09','Forged operation or prototype code denied',async()=>{
    await assertFails(spend(alice,2,{redemptionPatch:{operation_id:id(3)}}));
    await assertFails(spend(alice,2,{redemptionPatch:{code:'FAKE'}}));
  });
  await check('D7R-10','Expiry and redemption timestamps bounded by server time',async()=>{
    for(const patch of [{expires_at:Timestamp.fromMillis(Date.now())},
      {expires_at:Timestamp.fromMillis(Date.now()+31*86400000)},
      {expires_at:Timestamp.fromMillis(Date.now()+29*86400000)},
      {expires_at:'tomorrow'},{redeemed_at:fixtureTime}]){
      await assertFails(spend(alice,2,{redemptionPatch:patch}));
    }
  });
  await check('D7R-11','Unexpected fields and missing fields denied',async()=>{
    await assertFails(spend(alice,2,{redemptionPatch:{extra:true}}));
    const batch=writeBatch(alice),d=data(2);delete d.merchant;
    batch.set(redemption(alice,2),d);
    batch.update(wallet(alice,'alice'),debit(await readWallet('alice'),2,200));
    await assertFails(batch.commit());
  });
  await check('D7R-12','Receipt is immutable even for admin',async()=>{
    await assertFails(updateDoc(redemption(alice,1),{points_spent:1}));
    await assertFails(updateDoc(redemption(admin,1),{points_spent:1}));
    await assertFails(deleteDoc(redemption(alice,1)));
    await assertFails(deleteDoc(redemption(admin,1)));
  });
  await check('D7R-13','Existing operation cannot debit again',async()=>{
    await assertFails(spend(alice,1));
    await assertFails(spend(alice,1,{skipRedemption:true}));
    await assertSucceeds(send(alice,1,'alice'));
    assert.equal((await readWallet('alice')).available_points,300);
  });
  await check('D7R-14','Operation ID cannot be reused by a different owner',async()=>{
    await assertFails(spend(bob,1,{uid:'bob'}));
    assert.equal((await readWallet('bob')).available_points,250);
  });
  await check('D7R-15','Failed operations leave wallet and receipt unchanged',async()=>{
    const p=await readWallet('alice');
    assert.equal(p.available_points,300);assert.equal(p.earned_points,600);assert.equal(p.spent_points,300);
    assert.equal((await getDocFromServer(redemption(admin,2))).exists(),false);
  });
  await check('D7R-16','Exact balance redemption reaches zero',async()=>{
    await assertSucceeds(spend(alice,3,{cost:300,redemptionPatch:{
      voucher_id:'VCH-002',voucher_name:'Exact balance voucher',points_spent:300,
    }}));
    const p=await readWallet('alice');assert.equal(p.available_points,0);
    assert.equal(p.earned_points,600);assert.equal(p.spent_points,600);
  });
  await check('D7R-17','Insufficient funds rejected atomically',async()=>{
    await assertFails(spend(alice,4));
    assert.equal((await readWallet('alice')).available_points,0);
    assert.equal((await getDocFromServer(redemption(admin,4))).exists(),false);
  });
  await check('D7R-18','Concurrent different purchases cannot overspend',async()=>{
    const results=await Promise.allSettled([send(bob,5,'bob'),send(bob,6,'bob')]);
    assert.equal(results.filter(x=>x.status==='fulfilled').length,1);
    assert.equal(results.filter(x=>x.status==='rejected').length,1);
    const p=await readWallet('bob');assert.equal(p.available_points,50);
    assert.equal(p.spent_points,200);
    const records=await getDocsFromServer(query(collection(bob,'redemptions'),where('user_id','==','bob')));
    assert.equal(records.size,1);
  });
  await check('D7R-19','Concurrent same-operation retries debit exactly once',async()=>{
    const results=await Promise.allSettled([send(carol,7,'carol'),send(carol,7,'carol')]);
    for(const result of results)if(result.status==='rejected')throw result.reason;
    const p=await readWallet('carol');assert.equal(p.available_points,0);
    assert.equal(p.earned_points,200);assert.equal(p.spent_points,200);
    const records=await getDocsFromServer(query(collection(carol,'redemptions'),where('user_id','==','carol')));
    assert.equal(records.size,1);assert.equal(records.docs[0].id,id(7));
    await assert.rejects(send(carol,7,'carol','VCH-002',300));
  });
  await check('D7R-20','Catalogue price change rejects stale cost; old receipt remains immutable',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      await updateDoc(voucher(db,'VCH-001'),{points_cost:250});
      await updateDoc(wallet(db,'bob'),{available_points:300,earned_points:500});
    });
    await assertFails(spend(bob,8,{uid:'bob'}));
    await assertSucceeds(spend(bob,8,{uid:'bob',cost:250,redemptionPatch:{points_spent:250}}));
    assert.equal((await readWallet('bob')).available_points,50);
    assert.equal((await getDocFromServer(redemption(alice,1))).data().points_spent,200);
    assert.equal((await getDocFromServer(redemption(bob,8))).data().points_spent,250);
  });
  console.log('D7.7 RULES SUMMARY: '+passed+' passed, '+failed+' failed, 20 total');
  if(failed||passed!==20)process.exitCode=1;
}finally{try{await env.clearFirestore();}finally{await env.cleanup();}}
