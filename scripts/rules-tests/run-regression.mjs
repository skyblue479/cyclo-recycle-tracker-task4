// Run every rules suite serially against the designated isolated emulator.
// Each child owns its fixture setup and cleanup. Never run suites in parallel.
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8088'){
  throw new Error('Use firebase emulators:exec --config firebase.c8.json --project demo-cyclo-c8 --only firestore.');
}
const suites=[
  ['C8','auth-rules.mjs',20],
  ['D5','user-read-rules.mjs',16],
  ['D6','admin-read-rules.mjs',16],
  ['D7.1','notification-write-rules.mjs',16],
  ['D7.2','catalogue-write-rules.mjs',20],
  ['D7.3','announcement-write-rules.mjs',16],
  ['D7.4','submission-create-rules.mjs',18],
  ['D7.5','verification-write-rules.mjs',23],
  ['D7.6','adjustment-write-rules.mjs',22],
  ['D7.7','redemption-write-rules.mjs',20],
  ['D7.8','transaction-integrity-rules.mjs',17],
];
let passed=0,confirmedCases=0;
const failures=[];
for(const [label,file,count] of suites){
  console.log('\n========== '+label+' | '+file+' ==========');
  const child=spawnSync(process.execPath,[fileURLToPath(new URL(file,import.meta.url))],{
    stdio:'inherit',env:process.env,
  });
  if(child.status===0&&!child.error){
    passed++;confirmedCases+=count;console.log('SUITE PASS '+label+' ('+count+' cases)');
  }else{
    failures.push(label);console.error('SUITE FAIL '+label+' status='+child.status+
      (child.error?' error='+child.error.message:''));
  }
}
const totalCases=suites.reduce((n,s)=>n+s[2],0);
console.log('\nRULES REGRESSION SUMMARY: '+passed+'/'+suites.length+' suites passed');
console.log('Confirmed cases in passing suites: '+confirmedCases+'/'+totalCases);
if(failures.length){console.error('Failed suites: '+failures.join(', '));process.exitCode=1;}
