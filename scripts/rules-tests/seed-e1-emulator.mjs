// Local synthetic fixtures only. No ADC, service accounts, or live endpoints.
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, runTransaction, serverTimestamp } from 'firebase/firestore';
const projectId='demo-cyclo-e1',host='127.0.0.1',port=8089,authPort=9099;
if(process.env.FIRESTORE_EMULATOR_HOST!==host+':'+port ||
    process.env.FIREBASE_AUTH_EMULATOR_HOST!==host+':'+authPort ||
    process.env.GCLOUD_PROJECT!==projectId){
  throw new Error('E1 emulator environment variables required. See integration plan.');
}
const email='admin-e1@example.test',password='Cyclo-E1-Local-2026!';
async function authCall(method){
  const response=await fetch('http://'+host+':'+authPort+
    '/identitytoolkit.googleapis.com/v1/accounts:'+method+'?key=demo-cyclo-e1-api-key',{
    method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({email,password,returnSecureToken:true}),
  });
  const body=await response.json();
  if(!response.ok) return {error:body.error?.message??'Auth emulator error'};
  if(typeof body.localId!=='string'||!body.localId)throw new Error('Missing emulator UID.');
  return {uid:body.localId};
}
let account=await authCall('signUp');
if(account.error==='EMAIL_EXISTS')account=await authCall('signInWithPassword');
if(account.error)throw new Error('Local admin provisioning failed: '+account.error);
const catalogue=JSON.parse(readFileSync(new URL('../catalogue.json',import.meta.url),'utf8'));
if(catalogue.length!==18 || catalogue.some(row=>!['materials','recycling_centres','vouchers'].includes(row.collection))){
  throw new Error('Unexpected catalogue manifest.');
}
const env=await initializeTestEnvironment({projectId,firestore:{host,port}});
let created=0,skipped=0;
try{
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    for(const row of catalogue){
      const ref=doc(db,row.collection,row.id);
      const added=await runTransaction(db,async tx=>{
        if((await tx.get(ref)).exists())return false;
        tx.set(ref,{...row.data,created_at:serverTimestamp(),updated_at:serverTimestamp()});
        return true;
      });
      if(added)created++;else skipped++;
    }
    const ref=doc(db,'admins',account.uid);
    const added=await runTransaction(db,async tx=>{
      const existing=await tx.get(ref);
      if(existing.exists()){
        if(existing.data().is_active!==true)throw new Error('Local admin role inactive; inspect emulator manually.');
        return false;
      }
      tx.set(ref,{username:'admin-e1',display_name:'E1 Local Administrator',is_active:true,
        created_at:serverTimestamp(),updated_at:serverTimestamp()});
      return true;
    });
    console.log('E1 admin role: '+(added?'created':'already exists'));
  });
  console.log('E1 LOCAL SEED: catalogue created='+created+' skipped='+skipped+' total='+catalogue.length);
  console.log('E1 demo admin email: '+email+' (local only)');
}finally{await env.cleanup();}
