/**
 * ============================================================================
 * Independent Collective School (ICS) ERP - Oracle Database & APEX ORDS Adapter
 * Supports:
 *   1. Direct Oracle Database / Autonomous DB (oracledb Thin Mode - no Instant Client needed)
 *   2. Oracle APEX ORDS REST API Proxy (ORACLE_ORDS_URL)
 * ============================================================================
 */

const fs = require('fs');
const path = require('path');

let oracledb = null;
try {
    oracledb = require('oracledb');
    // Fetch CLOBs automatically as strings
    oracledb.fetchAsString = [oracledb.CLOB];
    oracledb.outFormat = oracledb.OUT_FORMAT_OBJECT;
} catch (err) {
    // oracledb not installed yet
}

let oraclePool = null;

async function initOraclePool() {
    if (oraclePool) return oraclePool;
    if (!oracledb) {
        throw new Error('oracledb package not installed. Run `npm install oracledb`.');
    }

    const user = process.env.ORACLE_USER;
    const password = process.env.ORACLE_PASSWORD;
    const connectString = process.env.ORACLE_CONNECT_STRING;
    const walletDir = process.env.ORACLE_WALLET_DIR;
    const walletPassword = process.env.ORACLE_WALLET_PASSWORD;

    if (!user || !password || !connectString) {
        throw new Error('Missing ORACLE_USER, ORACLE_PASSWORD, or ORACLE_CONNECT_STRING in .env');
    }

    const poolConfig = {
        user,
        password,
        connectString,
        poolMin: parseInt(process.env.DB_POOL_MIN || '1', 10),
        poolMax: parseInt(process.env.DB_CONNECTION_LIMIT || '10', 10),
        poolIncrement: 1
    };

    if (walletDir && fs.existsSync(walletDir)) {
        poolConfig.configDir = walletDir;
        poolConfig.walletLocation = walletDir;
        if (walletPassword) {
            poolConfig.walletPassword = walletPassword;
        }
    }

    oraclePool = await oracledb.createPool(poolConfig);
    console.log(`✅ [Oracle Database] Connected in Thin Mode to ${connectString}`);
    return oraclePool;
}

async function ensureOracleTables() {
    const pool = await initOraclePool();
    const conn = await pool.getConnection();
    try {
        const ddlStatements = [
            `CREATE TABLE users (
                id VARCHAR2(64) NOT NULL PRIMARY KEY,
                username VARCHAR2(64) NOT NULL UNIQUE,
                password VARCHAR2(255) NOT NULL,
                name VARCHAR2(255) NOT NULL,
                email VARCHAR2(255) DEFAULT NULL,
                phone VARCHAR2(64) DEFAULT NULL,
                role VARCHAR2(64) DEFAULT 'teacher' NOT NULL,
                role_name VARCHAR2(128) DEFAULT NULL,
                title VARCHAR2(255) DEFAULT NULL,
                avatar CLOB DEFAULT NULL,
                permissions CLOB DEFAULT NULL CHECK (permissions IS JSON),
                status VARCHAR2(32) DEFAULT 'active' NOT NULL,
                created_date VARCHAR2(32) DEFAULT NULL,
                last_login VARCHAR2(64) DEFAULT 'Never logged in',
                last_device VARCHAR2(128) DEFAULT 'None',
                device_sessions CLOB DEFAULT NULL CHECK (device_sessions IS JSON),
                created_at TIMESTAMP DEFAULT SYSTIMESTAMP,
                updated_at TIMESTAMP DEFAULT SYSTIMESTAMP
            )`,
            `CREATE TABLE students (
                student_id VARCHAR2(64) NOT NULL PRIMARY KEY,
                tab_name VARCHAR2(128) DEFAULT NULL,
                name VARCHAR2(255) NOT NULL,
                username VARCHAR2(64) DEFAULT NULL,
                password VARCHAR2(255) DEFAULT NULL,
                grade_class VARCHAR2(64) DEFAULT NULL,
                homeroom_teacher VARCHAR2(255) DEFAULT NULL,
                parent_whatsapp VARCHAR2(64) DEFAULT NULL,
                student_info CLOB DEFAULT NULL CHECK (student_info IS JSON),
                weekly_progress CLOB DEFAULT NULL CHECK (weekly_progress IS JSON),
                monthly_progress CLOB DEFAULT NULL CHECK (monthly_progress IS JSON),
                assessments CLOB DEFAULT NULL CHECK (assessments IS JSON),
                summary CLOB DEFAULT NULL CHECK (summary IS JSON),
                teacher_notes CLOB DEFAULT NULL,
                student_files CLOB DEFAULT NULL CHECK (student_files IS JSON),
                raw_data CLOB NOT NULL CHECK (raw_data IS JSON),
                created_at TIMESTAMP DEFAULT SYSTIMESTAMP,
                updated_at TIMESTAMP DEFAULT SYSTIMESTAMP
            )`,
            `CREATE TABLE erp_config (
                config_key VARCHAR2(64) NOT NULL PRIMARY KEY,
                config_data CLOB NOT NULL CHECK (config_data IS JSON),
                created_at TIMESTAMP DEFAULT SYSTIMESTAMP,
                updated_at TIMESTAMP DEFAULT SYSTIMESTAMP
            )`,
            `CREATE TABLE teacher_docs (
                id VARCHAR2(64) NOT NULL PRIMARY KEY,
                title VARCHAR2(255) NOT NULL,
                grade VARCHAR2(64) DEFAULT NULL,
                category VARCHAR2(64) DEFAULT NULL,
                file_url CLOB DEFAULT NULL,
                file_size VARCHAR2(64) DEFAULT NULL,
                upload_date VARCHAR2(32) DEFAULT NULL,
                uploaded_by VARCHAR2(255) DEFAULT NULL,
                description CLOB DEFAULT NULL,
                raw_data CLOB DEFAULT NULL CHECK (raw_data IS JSON),
                created_at TIMESTAMP DEFAULT SYSTIMESTAMP,
                updated_at TIMESTAMP DEFAULT SYSTIMESTAMP
            )`,
            `CREATE TABLE activity_logs (
                id VARCHAR2(64) NOT NULL PRIMARY KEY,
                timestamp VARCHAR2(64) NOT NULL,
                username VARCHAR2(64) DEFAULT NULL,
                user_full_name VARCHAR2(255) DEFAULT NULL,
                role VARCHAR2(64) DEFAULT NULL,
                action VARCHAR2(64) NOT NULL,
                device_type VARCHAR2(128) DEFAULT NULL,
                device_detail VARCHAR2(255) DEFAULT NULL,
                ip VARCHAR2(64) DEFAULT NULL,
                details CLOB DEFAULT NULL,
                created_at TIMESTAMP DEFAULT SYSTIMESTAMP
            )`
        ];

        for (const ddl of ddlStatements) {
            try {
                await conn.execute(ddl);
            } catch (err) {
                // ORA-00955: name is already used by an existing object
                if (err.errorNum !== 955) {
                    console.warn('Oracle DDL notice:', err.message);
                }
            }
        }
        await conn.commit();
    } finally {
        await conn.close();
    }
}

function mapOracleUser(row) {
    if (!row) return null;
    let permissions = row.PERMISSIONS;
    if (typeof permissions === 'string') {
        try { permissions = JSON.parse(permissions); } catch (e) { permissions = []; }
    }
    let deviceSessions = row.DEVICE_SESSIONS;
    if (typeof deviceSessions === 'string') {
        try { deviceSessions = JSON.parse(deviceSessions); } catch (e) { deviceSessions = []; }
    }
    return {
        id: row.ID,
        username: row.USERNAME,
        password: row.PASSWORD,
        name: row.NAME,
        email: row.EMAIL,
        phone: row.PHONE,
        role: row.ROLE,
        roleName: row.ROLE_NAME,
        title: row.TITLE,
        avatar: row.AVATAR,
        permissions: Array.isArray(permissions) ? permissions : [],
        status: row.STATUS,
        createdDate: row.CREATED_DATE,
        lastLogin: row.LAST_LOGIN,
        lastDevice: row.LAST_DEVICE,
        deviceSessions: Array.isArray(deviceSessions) ? deviceSessions : []
    };
}

function mapOracleStudent(row) {
    if (!row) return null;
    if (row.RAW_DATA) {
        try { return JSON.parse(row.RAW_DATA); } catch (e) {}
    }
    return {
        tab_name: row.TAB_NAME,
        student_info: row.STUDENT_INFO ? JSON.parse(row.STUDENT_INFO) : {},
        weekly_progress: row.WEEKLY_PROGRESS ? JSON.parse(row.WEEKLY_PROGRESS) : [],
        monthly_progress: row.MONTHLY_PROGRESS ? JSON.parse(row.MONTHLY_PROGRESS) : {},
        assessments: row.ASSESSMENTS ? JSON.parse(row.ASSESSMENTS) : [],
        summary: row.SUMMARY ? JSON.parse(row.SUMMARY) : {},
        teacher_notes: row.TEACHER_NOTES ? JSON.parse(row.TEACHER_NOTES) : '',
        student_files: row.STUDENT_FILES ? JSON.parse(row.STUDENT_FILES) : []
    };
}

function mapOracleDoc(row) {
    if (!row) return null;
    if (row.RAW_DATA) {
        try { return JSON.parse(row.RAW_DATA); } catch (e) {}
    }
    return {
        id: row.ID,
        title: row.TITLE,
        grade: row.GRADE,
        category: row.CATEGORY,
        fileUrl: row.FILE_URL,
        fileSize: row.FILE_SIZE,
        uploadDate: row.UPLOAD_DATE,
        uploadedBy: row.UPLOADED_BY,
        description: row.DESCRIPTION
    };
}

function mapOracleLog(row) {
    if (!row) return null;
    return {
        id: row.ID,
        timestamp: row.TIMESTAMP,
        username: row.USERNAME,
        userFullName: row.USER_FULL_NAME,
        role: row.ROLE,
        action: row.ACTION,
        deviceType: row.DEVICE_TYPE,
        deviceDetail: row.DEVICE_DETAIL,
        ip: row.IP,
        details: row.DETAILS
    };
}

async function query(sql, binds = [], options = { autoCommit: true }) {
    const pool = await initOraclePool();
    const conn = await pool.getConnection();
    try {
        return await conn.execute(sql, binds, options);
    } finally {
        await conn.close();
    }
}

module.exports = {
    isAvailable: () => !!oracledb,
    getPool: () => oraclePool,
    initOraclePool,
    ensureOracleTables,
    query,
    mapOracleUser,
    mapOracleStudent,
    mapOracleDoc,
    mapOracleLog
};
