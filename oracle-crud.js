/**
 * ============================================================================
 * Independent Collective School (ICS) ERP - Oracle Database CRUD Operations
 * Uses Oracle SQL / MERGE INTO (compatible with Oracle 19c/21c/23ai & APEX)
 * ============================================================================
 */

const oracleDb = require('./oracle-db');

async function getStatus() {
    try {
        const [u, s, d, l, c] = await Promise.all([
            oracleDb.query('SELECT COUNT(*) AS CNT FROM users'),
            oracleDb.query('SELECT COUNT(*) AS CNT FROM students'),
            oracleDb.query('SELECT COUNT(*) AS CNT FROM teacher_docs'),
            oracleDb.query('SELECT COUNT(*) AS CNT FROM activity_logs'),
            oracleDb.query('SELECT COUNT(*) AS CNT FROM erp_config')
        ]);

        return {
            engine: 'Oracle Database / APEX (Thin Mode)',
            connected: true,
            connectString: process.env.ORACLE_CONNECT_STRING,
            user: process.env.ORACLE_USER,
            ssl: true,
            stats: {
                usersCount: u.rows[0].CNT,
                studentsCount: s.rows[0].CNT,
                teacherDocsCount: d.rows[0].CNT,
                logsCount: l.rows[0].CNT,
                configLoaded: c.rows[0].CNT > 0
            }
        };
    } catch (e) {
        return {
            engine: 'Oracle Database (Degraded/Error)',
            connected: false,
            error: e.message
        };
    }
}

async function getUsers() {
    const res = await oracleDb.query('SELECT * FROM users ORDER BY created_at ASC');
    return res.rows.map(oracleDb.mapOracleUser);
}

async function getUserByUsername(username) {
    const cleanUser = (username || '').trim().toLowerCase();
    if (!cleanUser || cleanUser === 'admin') return null;

    const res = await oracleDb.query(
        'SELECT * FROM users WHERE LOWER(username) = :u FETCH FIRST 1 ROWS ONLY',
        { u: cleanUser }
    );
    if (res.rows.length === 0) return null;
    const mapped = oracleDb.mapOracleUser(res.rows[0]);
    if (mapped.password === 'password123') {
        mapped.password = 'admin@0305';
        oracleDb.query("UPDATE users SET password = 'admin@0305' WHERE id = :id", { id: mapped.id }).catch(() => {});
    }
    return mapped;
}

async function getUserById(id) {
    if (!id) return null;
    const res = await oracleDb.query(
        'SELECT * FROM users WHERE id = :id OR LOWER(username) = LOWER(:uname) FETCH FIRST 1 ROWS ONLY',
        { id, uname: id }
    );
    return res.rows.length > 0 ? oracleDb.mapOracleUser(res.rows[0]) : null;
}

async function createUser(user) {
    const id = user.id || ('USR-' + (Date.now().toString().slice(-4) + Math.floor(Math.random() * 100)));
    const cleanUser = (user.username || '').trim().toLowerCase();
    const permissions = JSON.stringify(user.permissions || ['grade_students', 'manage_content']);
    const deviceSessions = JSON.stringify(user.deviceSessions || []);

    const sql = `
        MERGE INTO users dst
        USING (SELECT :username AS username FROM dual) src
        ON (LOWER(dst.username) = src.username)
        WHEN MATCHED THEN UPDATE SET
            dst.password = :password,
            dst.name = :name,
            dst.email = :email,
            dst.phone = :phone,
            dst.role = :role,
            dst.role_name = :role_name,
            dst.title = :title,
            dst.avatar = :avatar,
            dst.permissions = :permissions,
            dst.status = :status
        WHEN NOT MATCHED THEN INSERT (
            id, username, password, name, email, phone, role, role_name, title, avatar,
            permissions, status, created_date, last_login, last_device, device_sessions
        ) VALUES (
            :id, :username, :password, :name, :email, :phone, :role, :role_name, :title, :avatar,
            :permissions, :status, :created_date, :last_login, :last_device, :device_sessions
        )
    `;

    await oracleDb.query(sql, {
        id,
        username: cleanUser,
        password: user.password || 'admin@0305',
        name: user.name || '',
        email: user.email || `${cleanUser}@scienceacademy.lk`,
        phone: user.phone || '071 781 2092',
        role: user.role || 'teacher',
        role_name: user.roleName || 'Science Teacher',
        title: user.title || 'Science Educator',
        avatar: user.avatar || `https://api.dicebear.com/7.x/avataaars/svg?seed=${encodeURIComponent(user.name || cleanUser)}`,
        permissions,
        status: user.status || 'active',
        created_date: user.createdDate || new Date().toISOString().split('T')[0],
        last_login: user.lastLogin || 'Never logged in',
        last_device: user.lastDevice || 'None',
        device_sessions: deviceSessions
    });

    return await getUserById(cleanUser);
}

async function updateUser(targetIdOrUser, updates) {
    const existing = await getUserById(targetIdOrUser);
    if (!existing) return null;

    const merged = { ...existing, ...updates };
    const sql = `
        UPDATE users SET
            name = :name,
            password = :password,
            email = :email,
            phone = :phone,
            role = :role,
            role_name = :role_name,
            title = :title,
            avatar = :avatar,
            permissions = :permissions,
            status = :status,
            last_login = :last_login,
            last_device = :last_device,
            device_sessions = :device_sessions
        WHERE id = :id
    `;

    await oracleDb.query(sql, {
        name: merged.name,
        password: merged.password,
        email: merged.email,
        phone: merged.phone,
        role: merged.role,
        role_name: merged.roleName,
        title: merged.title,
        avatar: merged.avatar,
        permissions: JSON.stringify(merged.permissions || []),
        status: merged.status,
        last_login: merged.lastLogin,
        last_device: merged.lastDevice,
        device_sessions: JSON.stringify(merged.deviceSessions || []),
        id: existing.id
    });

    return await getUserById(existing.id);
}

async function deleteUser(targetIdOrUser) {
    const existing = await getUserById(targetIdOrUser);
    if (!existing) return false;
    await oracleDb.query('DELETE FROM users WHERE id = :id', { id: existing.id });
    return true;
}

async function getStudents() {
    const res = await oracleDb.query('SELECT * FROM students ORDER BY student_id ASC');
    return res.rows.map(oracleDb.mapOracleStudent);
}

async function getStudentById(id) {
    const cleanId = (id || '').trim();
    if (!cleanId) return null;
    const res = await oracleDb.query(
        'SELECT * FROM students WHERE LOWER(student_id) = LOWER(:id) FETCH FIRST 1 ROWS ONLY',
        { id: cleanId }
    );
    return res.rows.length > 0 ? oracleDb.mapOracleStudent(res.rows[0]) : null;
}

async function createStudent(s, conn = null) {
    const sInfo = s.student_info || {};
    const studentId = sInfo.student_id || s.tab_name || ('ST-' + Math.floor(10000 + Math.random() * 90000));
    const name = sInfo.name || s.tab_name || 'Unknown Student';

    const sql = `
        MERGE INTO students dst
        USING (SELECT :student_id AS student_id FROM dual) src
        ON (dst.student_id = src.student_id)
        WHEN MATCHED THEN UPDATE SET
            dst.tab_name = :tab_name,
            dst.name = :name,
            dst.username = :username,
            dst.password = :password,
            dst.grade_class = :grade_class,
            dst.homeroom_teacher = :homeroom_teacher,
            dst.parent_whatsapp = :parent_whatsapp,
            dst.student_info = :student_info,
            dst.weekly_progress = :weekly_progress,
            dst.monthly_progress = :monthly_progress,
            dst.assessments = :assessments,
            dst.summary = :summary,
            dst.teacher_notes = :teacher_notes,
            dst.student_files = :student_files,
            dst.raw_data = :raw_data
        WHEN NOT MATCHED THEN INSERT (
            student_id, tab_name, name, username, password, grade_class,
            homeroom_teacher, parent_whatsapp, student_info, weekly_progress,
            monthly_progress, assessments, summary, teacher_notes, student_files, raw_data
        ) VALUES (
            :student_id, :tab_name, :name, :username, :password, :grade_class,
            :homeroom_teacher, :parent_whatsapp, :student_info, :weekly_progress,
            :monthly_progress, :assessments, :summary, :teacher_notes, :student_files, :raw_data
        )
    `;

    const binds = {
        student_id: studentId,
        tab_name: s.tab_name || '',
        name,
        username: sInfo.username || '',
        password: sInfo.password || '',
        grade_class: sInfo.grade_class || '',
        homeroom_teacher: sInfo.homeroom_teacher || '',
        parent_whatsapp: sInfo.parent_whatsapp || '',
        student_info: JSON.stringify(s.student_info || {}),
        weekly_progress: JSON.stringify(s.weekly_progress || []),
        monthly_progress: JSON.stringify(s.monthly_progress || {}),
        assessments: JSON.stringify(s.assessments || []),
        summary: JSON.stringify(s.summary || {}),
        teacher_notes: JSON.stringify(s.teacher_notes || ''),
        student_files: JSON.stringify(s.student_files || []),
        raw_data: JSON.stringify(s)
    };

    if (conn) {
        await conn.execute(sql, binds, { autoCommit: false });
    } else {
        await oracleDb.query(sql, binds);
    }
    return s;
}

async function saveStudents(studentsArray) {
    const pool = await oracleDb.initOraclePool();
    const conn = await pool.getConnection();
    try {
        for (const s of studentsArray) {
            await createStudent(s, conn);
        }
        await conn.commit();
        return true;
    } catch (err) {
        await conn.rollback();
        throw err;
    } finally {
        await conn.close();
    }
}

async function getConfig() {
    const res = await oracleDb.query(
        "SELECT config_data FROM erp_config WHERE config_key = 'master_config' FETCH FIRST 1 ROWS ONLY"
    );
    if (res.rows.length > 0 && res.rows[0].CONFIG_DATA) {
        try { return JSON.parse(res.rows[0].CONFIG_DATA); } catch (e) { return {}; }
    }
    return null;
}

async function saveConfig(configData) {
    const sql = `
        MERGE INTO erp_config dst
        USING (SELECT 'master_config' AS config_key FROM dual) src
        ON (dst.config_key = src.config_key)
        WHEN MATCHED THEN UPDATE SET dst.config_data = :config_data
        WHEN NOT MATCHED THEN INSERT (config_key, config_data) VALUES ('master_config', :config_data)
    `;
    await oracleDb.query(sql, { config_data: JSON.stringify(configData) });
    return true;
}

async function getDocuments() {
    const res = await oracleDb.query('SELECT * FROM teacher_docs ORDER BY id DESC');
    return res.rows.map(oracleDb.mapOracleDoc);
}

async function saveDocument(doc) {
    const newDoc = {
        id: doc.id || ('TDOC-' + Date.now()),
        uploadDate: doc.uploadDate || new Date().toISOString().split('T')[0],
        ...doc
    };
    const sql = `
        MERGE INTO teacher_docs dst
        USING (SELECT :id AS id FROM dual) src
        ON (dst.id = src.id)
        WHEN MATCHED THEN UPDATE SET
            dst.title = :title,
            dst.grade = :grade,
            dst.category = :category,
            dst.file_url = :file_url,
            dst.file_size = :file_size,
            dst.upload_date = :upload_date,
            dst.uploaded_by = :uploaded_by,
            dst.description = :description,
            dst.raw_data = :raw_data
        WHEN NOT MATCHED THEN INSERT (
            id, title, grade, category, file_url, file_size, upload_date, uploaded_by, description, raw_data
        ) VALUES (
            :id, :title, :grade, :category, :file_url, :file_size, :upload_date, :uploaded_by, :description, :raw_data
        )
    `;
    await oracleDb.query(sql, {
        id: newDoc.id,
        title: newDoc.title || 'Untitled Document',
        grade: newDoc.grade || 'All Grades',
        category: newDoc.category || 'General',
        file_url: newDoc.fileUrl || '',
        file_size: newDoc.fileSize || 'N/A',
        upload_date: newDoc.uploadDate,
        uploaded_by: newDoc.uploadedBy || 'Mrs. Sheshadi Amarasinghe',
        description: newDoc.description || '',
        raw_data: JSON.stringify(newDoc)
    });
    return newDoc;
}

async function saveDocuments(docsArray) {
    for (const doc of docsArray) {
        await saveDocument(doc);
    }
    return true;
}

async function getLogs() {
    const res = await oracleDb.query('SELECT * FROM activity_logs ORDER BY id DESC FETCH FIRST 500 ROWS ONLY');
    return res.rows.map(oracleDb.mapOracleLog);
}

async function addLog(newLog) {
    const sql = `
        INSERT INTO activity_logs (id, timestamp, username, user_full_name, role, action, device_type, device_detail, ip, details)
        VALUES (:id, :timestamp, :username, :user_full_name, :role, :action, :device_type, :device_detail, :ip, :details)
    `;
    try {
        await oracleDb.query(sql, {
            id: newLog.id,
            timestamp: newLog.timestamp,
            username: newLog.username,
            user_full_name: newLog.userFullName,
            role: newLog.role,
            action: newLog.action,
            device_type: newLog.deviceType,
            device_detail: newLog.deviceDetail,
            ip: newLog.ip,
            details: newLog.details
        });
    } catch (e) {
        console.error('Error logging to Oracle:', e.message);
    }
    return newLog;
}

module.exports = {
    getStatus,
    getUsers,
    getUserByUsername,
    getUserById,
    createUser,
    updateUser,
    deleteUser,
    getStudents,
    getStudentById,
    createStudent,
    saveStudents,
    getConfig,
    saveConfig,
    getDocuments,
    saveDocument,
    saveDocuments,
    getLogs,
    addLog
};
