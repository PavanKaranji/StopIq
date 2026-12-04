// Legacy entry point retained; never provisions production ERP identities.
const {seed}=require('../functions/scripts/seed.cjs');
seed().then(()=>{console.log('Emulator transport fixtures seeded.');process.exit(0);}).catch(error=>{console.error(error.message);process.exit(1);});
