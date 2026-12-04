// ERP owns production Auth claims. This helper is intentionally emulator-only.
const {assertEmulators}=require('../functions/scripts/seed.cjs');
assertEmulators();
const {initializeApp}=require('../functions/node_modules/firebase-admin/app');
const {getAuth}=require('../functions/node_modules/firebase-admin/auth');
const {scopeSchema}=require('../functions/lib/transport');
const [uid,tenantId,branchId,role]=process.argv.slice(2);
const claims=scopeSchema.parse({tenantId,branchId,role});
initializeApp({projectId:'demo-stopiq'});
getAuth().getUser(uid).then(user=>getAuth().setCustomUserClaims(uid,{...user.customClaims,...claims})).then(()=>console.log('Emulator claims updated; unrelated claims preserved.')).catch(e=>{console.error(e.message);process.exitCode=1;});
