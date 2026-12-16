/**
 * Test Oracle Database / Autonomous DB Connection (Thin Mode)
 * Run: npm run test:oracle
 */
require('dotenv').config();
const db = require('./db');

(async () => {
    console.log('Testing Oracle Database connection...');
    process.env.DB_TYPE = 'oracle';
    await db.init();
    const status = await db.getStatus();
    console.log(JSON.stringify(status, null, 2));
    process.exit(status.connected ? 0 : 1);
})().catch(err => {
    console.error('❌ Connection test failed:', err.message);
    process.exit(1);
});
