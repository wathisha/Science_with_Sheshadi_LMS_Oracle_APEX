/**
 * Migrate Local JSON Data (assets/data/*.json) to Oracle Database / APEX Schema
 * Run: npm run migrate:oracle
 */
require('dotenv').config();
const fs = require('fs');
const path = require('path');
const db = require('./db');

const DATA_DIR = path.join(__dirname, 'assets', 'data');

function loadJson(filename, fallback) {
    const p = path.join(DATA_DIR, filename);
    if (!fs.existsSync(p)) return fallback;
    return JSON.parse(fs.readFileSync(p, 'utf8'));
}

(async () => {
    process.env.DB_TYPE = 'oracle';
    await db.init();

    const bundle = {
        users: loadJson('users.json', []),
        students: loadJson('students.json', []),
        config: loadJson('erp-config.json', {}),
        teacherDocs: loadJson('teacher-docs.json', []),
        activityLogs: loadJson('activity-logs.json', [])
    };

    console.log(`Migrating ${bundle.users.length} users, ${bundle.students.length} students, ${bundle.teacherDocs.length} docs, ${bundle.activityLogs.length} logs to Oracle...`);
    await db.importFullDb(bundle);
    console.log('✅ Oracle migration complete!');
    process.exit(0);
})().catch(err => {
    console.error('❌ Migration failed:', err);
    process.exit(1);
});
