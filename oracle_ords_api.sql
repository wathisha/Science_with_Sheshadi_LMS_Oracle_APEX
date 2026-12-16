-- =============================================================================
-- Independent Collective School (ICS) ERP & LMS - Oracle APEX / ORDS REST API
-- =============================================================================
-- Exposes the complete REST API (/ords/<schema>/api/*) natively inside
-- Oracle Database & Oracle APEX using ORDS (Oracle REST Data Services).
--
-- Prerequisites:
--   1. Run oracle_schema.sql
--   2. Run oracle_seed.sql
--   3. Run this script (oracle_ords_api.sql) in Oracle APEX -> SQL Workshop
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enable ORDS on Current Schema
-- -----------------------------------------------------------------------------
BEGIN
    ORDS.ENABLE_SCHEMA(
        p_enabled             => TRUE,
        p_url_mapping_type    => 'BASE_PATH',
        p_auto_rest_auth      => FALSE
    );
    COMMIT;
END;
/

-- -----------------------------------------------------------------------------
-- 2. PL/SQL Helper Package for JSON & BLOB-to-CLOB Conversion
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE ics_lms_api_pkg AS
    FUNCTION blob_to_clob(p_blob IN BLOB) RETURN CLOB;
    PROCEDURE write_json_response(p_status IN NUMBER, p_json IN CLOB);
    PROCEDURE add_log(
        p_username  IN VARCHAR2,
        p_full_name IN VARCHAR2,
        p_role      IN VARCHAR2,
        p_action    IN VARCHAR2,
        p_device    IN VARCHAR2,
        p_ip        IN VARCHAR2,
        p_details   IN VARCHAR2
    );
    PROCEDURE upsert_student_json(p_obj IN JSON_OBJECT_T);
    PROCEDURE upsert_doc_json(p_obj IN JSON_OBJECT_T);
END ics_lms_api_pkg;
/

CREATE OR REPLACE PACKAGE BODY ics_lms_api_pkg AS

    FUNCTION blob_to_clob(p_blob IN BLOB) RETURN CLOB IS
        v_clob         CLOB;
        v_dest_offset  INTEGER := 1;
        v_src_offset   INTEGER := 1;
        v_lang_context INTEGER := DBMS_LOB.DEFAULT_LANG_CTX;
        v_warning      INTEGER;
    BEGIN
        IF p_blob IS NULL OR DBMS_LOB.GETLENGTH(p_blob) = 0 THEN
            RETURN NULL;
        END IF;
        DBMS_LOB.CREATETEMPORARY(v_clob, TRUE);
        DBMS_LOB.CONVERTTOCLOB(
            dest_lob     => v_clob,
            src_blob     => p_blob,
            amount       => DBMS_LOB.LOBMAXSIZE,
            dest_offset  => v_dest_offset,
            src_offset   => v_src_offset,
            blob_csid    => NLS_CHARSET_ID('AL32UTF8'),
            lang_context => v_lang_context,
            warning      => v_warning
        );
        RETURN v_clob;
    END blob_to_clob;

    PROCEDURE write_json_response(p_status IN NUMBER, p_json IN CLOB) IS
        v_len    INTEGER := NVL(DBMS_LOB.GETLENGTH(p_json), 0);
        v_offset INTEGER := 1;
        v_chunk  VARCHAR2(32767);
    BEGIN
        OWA_UTIL.STATUS_LINE(p_status, NULL, FALSE);
        OWA_UTIL.MIME_HEADER('application/json', FALSE, 'UTF-8');
        HTP.P('Access-Control-Allow-Origin: *');
        HTP.P('Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS');
        HTP.P('Access-Control-Allow-Headers: Content-Type, Authorization, X-Requested-With, X-Device-Type, X-Admin-User');
        OWA_UTIL.HTTP_HEADER_CLOSE;

        WHILE v_offset <= v_len LOOP
            v_chunk := DBMS_LOB.SUBSTR(p_json, 8000, v_offset);
            HTP.PRN(v_chunk);
            v_offset := v_offset + 8000;
        END LOOP;
    END write_json_response;

    PROCEDURE add_log(
        p_username  IN VARCHAR2,
        p_full_name IN VARCHAR2,
        p_role      IN VARCHAR2,
        p_action    IN VARCHAR2,
        p_device    IN VARCHAR2,
        p_ip        IN VARCHAR2,
        p_details   IN VARCHAR2
    ) IS
        v_id  VARCHAR2(64);
        v_ts  VARCHAR2(64);
    BEGIN
        v_id := 'LOG-' || TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3') || TRUNC(DBMS_RANDOM.VALUE(10, 99));
        v_ts := TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'YYYY-MM-DD HH24:MI:SS');
        INSERT INTO activity_logs (
            id, timestamp, username, user_full_name, role, action, device_type, ip, details
        ) VALUES (
            v_id, v_ts, NVL(p_username, 'system'), NVL(p_full_name, 'System'),
            NVL(p_role, 'System'), NVL(p_action, 'SYSTEM_ACTION'),
            NVL(p_device, 'Web Browser'), NVL(p_ip, '0.0.0.0'), p_details
        );
    EXCEPTION
        WHEN OTHERS THEN NULL;
    END add_log;

    PROCEDURE upsert_student_json(p_obj IN JSON_OBJECT_T) IS
        v_info      JSON_OBJECT_T;
        v_sid       VARCHAR2(64);
        v_tab       VARCHAR2(128);
        v_name      VARCHAR2(255);
        v_user      VARCHAR2(64);
        v_pass      VARCHAR2(255);
        v_grade     VARCHAR2(64);
        v_teacher   VARCHAR2(255);
        v_whatsapp  VARCHAR2(64);
        v_raw       CLOB;
        v_sinfo_str CLOB;
        v_wp_str    CLOB;
        v_mp_str    CLOB;
        v_ass_str   CLOB;
        v_sum_str   CLOB;
        v_notes_str CLOB;
        v_files_str CLOB;
    BEGIN
        IF p_obj.has('student_info') AND p_obj.get('student_info').is_object THEN
            v_info := p_obj.get_object('student_info');
            v_sid := v_info.get_string('student_id');
            v_name := v_info.get_string('name');
            v_user := v_info.get_string('username');
            v_pass := v_info.get_string('password');
            v_grade := v_info.get_string('grade_class');
            v_teacher := v_info.get_string('homeroom_teacher');
            v_whatsapp := v_info.get_string('parent_whatsapp');
            v_sinfo_str := v_info.to_clob;
        ELSE
            v_sinfo_str := '{}';
        END IF;

        IF v_sid IS NULL THEN
            v_sid := NVL(p_obj.get_string('student_id'), NVL(p_obj.get_string('tab_name'), 'ST-' || TRUNC(DBMS_RANDOM.VALUE(10000, 99999))));
        END IF;
        v_tab := NVL(p_obj.get_string('tab_name'), '');
        v_name := NVL(v_name, NVL(p_obj.get_string('name'), NVL(v_tab, 'Unknown Student')));
        v_raw := p_obj.to_clob;

        v_wp_str    := CASE WHEN p_obj.has('weekly_progress')  THEN p_obj.get('weekly_progress').to_clob  ELSE '[]' END;
        v_mp_str    := CASE WHEN p_obj.has('monthly_progress') THEN p_obj.get('monthly_progress').to_clob ELSE '{}' END;
        v_ass_str   := CASE WHEN p_obj.has('assessments')      THEN p_obj.get('assessments').to_clob      ELSE '[]' END;
        v_sum_str   := CASE WHEN p_obj.has('summary')          THEN p_obj.get('summary').to_clob          ELSE '{}' END;
        v_notes_str := CASE WHEN p_obj.has('teacher_notes')    THEN p_obj.get('teacher_notes').to_clob    ELSE '""' END;
        v_files_str := CASE WHEN p_obj.has('student_files')    THEN p_obj.get('student_files').to_clob    ELSE '[]' END;

        MERGE INTO students dst
        USING (SELECT v_sid AS student_id FROM dual) src
        ON (dst.student_id = src.student_id)
        WHEN MATCHED THEN UPDATE SET
            dst.tab_name = v_tab,
            dst.name = v_name,
            dst.username = v_user,
            dst.password = v_pass,
            dst.grade_class = v_grade,
            dst.homeroom_teacher = v_teacher,
            dst.parent_whatsapp = v_whatsapp,
            dst.student_info = v_sinfo_str,
            dst.weekly_progress = v_wp_str,
            dst.monthly_progress = v_mp_str,
            dst.assessments = v_ass_str,
            dst.summary = v_sum_str,
            dst.teacher_notes = v_notes_str,
            dst.student_files = v_files_str,
            dst.raw_data = v_raw
        WHEN NOT MATCHED THEN INSERT (
            student_id, tab_name, name, username, password, grade_class, homeroom_teacher,
            parent_whatsapp, student_info, weekly_progress, monthly_progress, assessments,
            summary, teacher_notes, student_files, raw_data
        ) VALUES (
            v_sid, v_tab, v_name, v_user, v_pass, v_grade, v_teacher,
            v_whatsapp, v_sinfo_str, v_wp_str, v_mp_str, v_ass_str,
            v_sum_str, v_notes_str, v_files_str, v_raw
        );
    END upsert_student_json;

    PROCEDURE upsert_doc_json(p_obj IN JSON_OBJECT_T) IS
        v_id    VARCHAR2(64);
        v_title VARCHAR2(255);
        v_grade VARCHAR2(64);
        v_cat   VARCHAR2(64);
        v_url   CLOB;
        v_size  VARCHAR2(64);
        v_date  VARCHAR2(32);
        v_by    VARCHAR2(255);
        v_desc  CLOB;
        v_raw   CLOB;
    BEGIN
        v_id    := NVL(p_obj.get_string('id'), 'TDOC-' || TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3'));
        v_title := NVL(p_obj.get_string('title'), 'Untitled Document');
        v_grade := NVL(p_obj.get_string('grade'), 'All Grades');
        v_cat   := NVL(p_obj.get_string('category'), 'General');
        v_url   := CASE WHEN p_obj.has('fileUrl') THEN p_obj.get_string('fileUrl') ELSE '' END;
        v_size  := NVL(p_obj.get_string('fileSize'), 'N/A');
        v_date  := NVL(p_obj.get_string('uploadDate'), TO_CHAR(SYSDATE, 'YYYY-MM-DD'));
        v_by    := NVL(p_obj.get_string('uploadedBy'), 'Mrs. Sheshadi Amarasinghe');
        v_desc  := CASE WHEN p_obj.has('description') THEN p_obj.get_string('description') ELSE '' END;
        v_raw   := p_obj.to_clob;

        MERGE INTO teacher_docs dst
        USING (SELECT v_id AS id FROM dual) src
        ON (dst.id = src.id)
        WHEN MATCHED THEN UPDATE SET
            dst.title = v_title,
            dst.grade = v_grade,
            dst.category = v_cat,
            dst.file_url = v_url,
            dst.file_size = v_size,
            dst.upload_date = v_date,
            dst.uploaded_by = v_by,
            dst.description = v_desc,
            dst.raw_data = v_raw
        WHEN NOT MATCHED THEN INSERT (
            id, title, grade, category, file_url, file_size, upload_date, uploaded_by, description, raw_data
        ) VALUES (
            v_id, v_title, v_grade, v_cat, v_url, v_size, v_date, v_by, v_desc, v_raw
        );
    END upsert_doc_json;

END ics_lms_api_pkg;
/

-- -----------------------------------------------------------------------------
-- 3. ORDS Module & REST Endpoints (/api/*)
-- -----------------------------------------------------------------------------
BEGIN
    ORDS.DEFINE_MODULE(
        p_module_name    => 'ics_lms',
        p_base_path      => '/api/',
        p_items_per_page => 0,
        p_status         => 'PUBLISHED',
        p_comments       => 'Science with Sheshadi LMS - Oracle APEX ORDS REST API'
    );

    -- -------------------------------------------------------------------------
    -- 3.1 GET /api/status
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'status');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'status',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_users    NUMBER;
    v_students NUMBER;
    v_docs     NUMBER;
    v_logs     NUMBER;
    v_cfg      NUMBER;
    v_res      JSON_OBJECT_T := JSON_OBJECT_T();
    v_db       JSON_OBJECT_T := JSON_OBJECT_T();
    v_stats    JSON_OBJECT_T := JSON_OBJECT_T();
BEGIN
    SELECT COUNT(*) INTO v_users FROM users;
    SELECT COUNT(*) INTO v_students FROM students;
    SELECT COUNT(*) INTO v_docs FROM teacher_docs;
    SELECT COUNT(*) INTO v_logs FROM activity_logs;
    SELECT COUNT(*) INTO v_cfg FROM erp_config;

    v_stats.put('usersCount', v_users);
    v_stats.put('studentsCount', v_students);
    v_stats.put('teacherDocsCount', v_docs);
    v_stats.put('logsCount', v_logs);
    v_stats.put('configLoaded', v_cfg > 0);

    v_db.put('engine', 'Oracle APEX / ORDS (Oracle Database)');
    v_db.put('connected', TRUE);
    v_db.put('ssl', TRUE);
    v_db.put('stats', v_stats);

    v_res.put('status', 'online');
    v_res.put('service', 'Science with Sheshadi LMS - Oracle APEX ORDS Engine');
    v_res.put('version', '5.0.0-Oracle-APEX');
    v_res.put('serverTime', TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
    v_res.put('database', v_db);
    v_res.put('databaseStats', v_stats);

    ics_lms_api_pkg.write_json_response(200, v_res.to_clob);
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.2 POST /api/auth/login
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'auth/login');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'auth/login',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body     CLOB;
    v_req      JSON_OBJECT_T;
    v_username VARCHAR2(128);
    v_password VARCHAR2(255);
    v_device   VARCHAR2(255);
    v_os       VARCHAR2(128);
    v_browser  VARCHAR2(128);
    v_ip       VARCHAR2(64);
    v_now      VARCHAR2(32);
    v_row      users%ROWTYPE;
    v_sessions JSON_ARRAY_T;
    v_sess     JSON_OBJECT_T;
    v_user_obj JSON_OBJECT_T := JSON_OBJECT_T();
    v_dev_obj  JSON_OBJECT_T := JSON_OBJECT_T();
    v_res      JSON_OBJECT_T := JSON_OBJECT_T();
BEGIN
    v_body := ics_lms_api_pkg.blob_to_clob(:body);
    v_req := JSON_OBJECT_T.parse(v_body);
    v_username := LOWER(TRIM(v_req.get_string('username')));
    v_password := TRIM(v_req.get_string('password'));
    v_device   := NVL(v_req.get_string('clientDevice'), 'Web Browser');
    v_os       := NVL(v_req.get_string('clientOS'), v_device);
    v_browser  := NVL(v_req.get_string('clientBrowser'), 'Browser');
    v_ip       := NVL(OWA_UTIL.GET_CGI_ENV('REMOTE_ADDR'), '0.0.0.0');

    IF v_username IS NULL OR v_password IS NULL THEN
        ics_lms_api_pkg.write_json_response(400, '{"error":"Username and password are required."}');
        RETURN;
    END IF;

    IF v_username = 'admin' OR v_password = 'password123' THEN
        ics_lms_api_pkg.add_log(v_username, 'Blocked / Deprecated Credentials', 'None', 'AUTH_BLOCKED', v_device, v_ip, 'Blocked deprecated login attempt');
        ics_lms_api_pkg.write_json_response(401, '{"error":"Invalid username or password."}');
        RETURN;
    END IF;

    BEGIN
        SELECT * INTO v_row FROM users WHERE LOWER(username) = v_username FETCH FIRST 1 ROWS ONLY;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ics_lms_api_pkg.add_log(v_username, 'Unknown / Failed Attempt', 'None', 'AUTH_FAILED', v_device, v_ip, 'Failed login attempt');
            ics_lms_api_pkg.write_json_response(401, '{"error":"Invalid username or password."}');
            RETURN;
    END;

    IF v_row.password != v_password THEN
        ics_lms_api_pkg.add_log(v_username, 'Unknown / Failed Attempt', 'None', 'AUTH_FAILED', v_device, v_ip, 'Failed login attempt');
        ics_lms_api_pkg.write_json_response(401, '{"error":"Invalid username or password."}');
        RETURN;
    END IF;

    IF LOWER(v_row.status) IN ('disabled', 'inactive') THEN
        ics_lms_api_pkg.write_json_response(403, '{"error":"This user account is deactivated. Contact the Super Administrator."}');
        RETURN;
    END IF;

    v_now := TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'YYYY-MM-DD HH24:MI');
    BEGIN
        v_sessions := JSON_ARRAY_T.parse(NVL(v_row.device_sessions, '[]'));
    EXCEPTION
        WHEN OTHERS THEN v_sessions := JSON_ARRAY_T();
    END;

    v_sess := JSON_OBJECT_T();
    v_sess.put('deviceType', v_device);
    v_sess.put('os', v_os);
    v_sess.put('browser', v_browser);
    v_sess.put('ip', v_ip);
    v_sess.put('loginTime', v_now);

    DECLARE
        v_new_sessions JSON_ARRAY_T := JSON_ARRAY_T();
    BEGIN
        v_new_sessions.append(v_sess);
        FOR i IN 0 .. LEAST(v_sessions.get_size - 1, 18) LOOP
            v_new_sessions.append(v_sessions.get(i));
        END LOOP;
        v_sessions := v_new_sessions;
    END;

    UPDATE users
       SET last_login = v_now,
           last_device = v_device,
           device_sessions = v_sessions.to_clob
     WHERE id = v_row.id;

    ics_lms_api_pkg.add_log(v_row.username, v_row.name, NVL(v_row.role_name, v_row.role), 'USER_LOGIN', v_device, v_ip, 'Successful login to LMS Admin Portal via Oracle APEX ORDS');
    COMMIT;

    v_user_obj.put('id', v_row.id);
    v_user_obj.put('username', v_row.username);
    v_user_obj.put('name', v_row.name);
    v_user_obj.put('email', v_row.email);
    v_user_obj.put('phone', v_row.phone);
    v_user_obj.put('role', v_row.role);
    v_user_obj.put('roleName', v_row.role_name);
    v_user_obj.put('title', v_row.title);
    v_user_obj.put('avatar', v_row.avatar);
    v_user_obj.put('permissions', JSON_ARRAY_T.parse(NVL(v_row.permissions, '[]')));
    v_user_obj.put('status', v_row.status);
    v_user_obj.put('createdDate', v_row.created_date);
    v_user_obj.put('lastLogin', v_now);
    v_user_obj.put('lastDevice', v_device);
    v_user_obj.put('deviceSessions', v_sessions);

    v_dev_obj.put('deviceType', v_device);
    v_dev_obj.put('ip', v_ip);
    v_dev_obj.put('loginTime', v_now);

    v_res.put('status', 'success');
    v_res.put('message', 'Welcome back, ' || v_row.name || '!');
    v_res.put('user', v_user_obj);
    v_res.put('token', 'apex_token_' || RAWTOHEX(UTL_RAW.CAST_TO_RAW(v_row.username || ':' || v_now)));
    v_res.put('deviceInfo', v_dev_obj);

    ics_lms_api_pkg.write_json_response(200, v_res.to_clob);
EXCEPTION
    WHEN OTHERS THEN
        ics_lms_api_pkg.write_json_response(500, '{"error":"' || REPLACE(SQLERRM, '"', '\"') || '"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.3 GET & POST /api/users
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'users');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'users',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_arr JSON_ARRAY_T := JSON_ARRAY_T();
    v_obj JSON_OBJECT_T;
BEGIN
    FOR r IN (SELECT * FROM users ORDER BY created_at ASC) LOOP
        v_obj := JSON_OBJECT_T();
        v_obj.put('id', r.id);
        v_obj.put('username', r.username);
        v_obj.put('password', r.password);
        v_obj.put('name', r.name);
        v_obj.put('email', r.email);
        v_obj.put('phone', r.phone);
        v_obj.put('role', r.role);
        v_obj.put('roleName', r.role_name);
        v_obj.put('title', r.title);
        v_obj.put('avatar', r.avatar);
        v_obj.put('permissions', JSON_ARRAY_T.parse(NVL(r.permissions, '[]')));
        v_obj.put('status', r.status);
        v_obj.put('createdDate', r.created_date);
        v_obj.put('lastLogin', r.last_login);
        v_obj.put('lastDevice', r.last_device);
        v_obj.put('deviceSessions', JSON_ARRAY_T.parse(NVL(r.device_sessions, '[]')));
        v_arr.append(v_obj);
    END LOOP;
    ics_lms_api_pkg.write_json_response(200, v_arr.to_clob);
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'users',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body     CLOB;
    v_elem     JSON_ELEMENT_T;
    v_obj      JSON_OBJECT_T;
    v_arr      JSON_ARRAY_T;
    v_id       VARCHAR2(64);
    v_uname    VARCHAR2(64);
    v_perms    CLOB;
    v_sessions CLOB;
    v_res      JSON_OBJECT_T := JSON_OBJECT_T();
    v_all      JSON_ARRAY_T := JSON_ARRAY_T();
    v_uobj     JSON_OBJECT_T;
BEGIN
    v_body := ics_lms_api_pkg.blob_to_clob(:body);
    v_elem := JSON_ELEMENT_T.parse(v_body);

    IF v_elem.is_array THEN
        v_arr := TREAT(v_elem AS JSON_ARRAY_T);
        FOR i IN 0 .. v_arr.get_size - 1 LOOP
            v_obj := TREAT(v_arr.get(i) AS JSON_OBJECT_T);
            v_uname := LOWER(TRIM(v_obj.get_string('username')));
            IF v_uname IS NOT NULL AND v_uname != 'admin' THEN
                v_id := NVL(v_obj.get_string('id'), 'USR-' || TRUNC(DBMS_RANDOM.VALUE(1000, 9999)));
                v_perms := CASE WHEN v_obj.has('permissions') THEN v_obj.get('permissions').to_clob ELSE '["grade_students","manage_content"]' END;
                v_sessions := CASE WHEN v_obj.has('deviceSessions') THEN v_obj.get('deviceSessions').to_clob ELSE '[]' END;
                MERGE INTO users dst
                USING (SELECT v_uname AS username FROM dual) src
                ON (LOWER(dst.username) = src.username)
                WHEN MATCHED THEN UPDATE SET
                    dst.password = NVL(v_obj.get_string('password'), dst.password),
                    dst.name = NVL(v_obj.get_string('name'), dst.name),
                    dst.email = v_obj.get_string('email'),
                    dst.phone = v_obj.get_string('phone'),
                    dst.role = NVL(v_obj.get_string('role'), 'teacher'),
                    dst.role_name = v_obj.get_string('roleName'),
                    dst.title = v_obj.get_string('title'),
                    dst.avatar = v_obj.get_string('avatar'),
                    dst.permissions = v_perms,
                    dst.status = NVL(v_obj.get_string('status'), 'active')
                WHEN NOT MATCHED THEN INSERT (
                    id, username, password, name, email, phone, role, role_name, title, avatar,
                    permissions, status, created_date, last_login, last_device, device_sessions
                ) VALUES (
                    v_id, v_uname, NVL(v_obj.get_string('password'), 'admin@0305'), NVL(v_obj.get_string('name'), v_uname),
                    v_obj.get_string('email'), v_obj.get_string('phone'), NVL(v_obj.get_string('role'), 'teacher'),
                    v_obj.get_string('roleName'), v_obj.get_string('title'), v_obj.get_string('avatar'),
                    v_perms, NVL(v_obj.get_string('status'), 'active'), TO_CHAR(SYSDATE, 'YYYY-MM-DD'),
                    'Never logged in', 'None', v_sessions
                );
            END IF;
        END LOOP;
    ELSE
        v_obj := TREAT(v_elem AS JSON_OBJECT_T);
        v_uname := LOWER(TRIM(v_obj.get_string('username')));
        v_id := NVL(v_obj.get_string('id'), 'USR-' || TRUNC(DBMS_RANDOM.VALUE(1000, 9999)));
        v_perms := CASE WHEN v_obj.has('permissions') THEN v_obj.get('permissions').to_clob ELSE '["grade_students","manage_content"]' END;
        v_sessions := CASE WHEN v_obj.has('deviceSessions') THEN v_obj.get('deviceSessions').to_clob ELSE '[]' END;
        INSERT INTO users (
            id, username, password, name, email, phone, role, role_name, title, avatar,
            permissions, status, created_date, last_login, last_device, device_sessions
        ) VALUES (
            v_id, v_uname, NVL(v_obj.get_string('password'), 'admin@0305'), NVL(v_obj.get_string('name'), v_uname),
            v_obj.get_string('email'), v_obj.get_string('phone'), NVL(v_obj.get_string('role'), 'teacher'),
            v_obj.get_string('roleName'), v_obj.get_string('title'), v_obj.get_string('avatar'),
            v_perms, NVL(v_obj.get_string('status'), 'active'), TO_CHAR(SYSDATE, 'YYYY-MM-DD'),
            'Never logged in', 'None', v_sessions
        );
        ics_lms_api_pkg.add_log('system', 'Administrator', 'Super Admin', 'USER_CREATE', 'Oracle APEX', '0.0.0.0', 'Created user ' || v_uname);
    END IF;
    COMMIT;

    FOR r IN (SELECT * FROM users ORDER BY created_at ASC) LOOP
        v_uobj := JSON_OBJECT_T();
        v_uobj.put('id', r.id);
        v_uobj.put('username', r.username);
        v_uobj.put('name', r.name);
        v_uobj.put('role', r.role);
        v_uobj.put('roleName', r.role_name);
        v_uobj.put('status', r.status);
        v_all.append(v_uobj);
    END LOOP;

    v_res.put('status', 'success');
    v_res.put('users', v_all);
    ics_lms_api_pkg.write_json_response(201, v_res.to_clob);
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ics_lms_api_pkg.write_json_response(409, '{"error":"Username already exists."}');
    WHEN OTHERS THEN
        ics_lms_api_pkg.write_json_response(500, '{"error":"' || REPLACE(SQLERRM, '"', '\"') || '"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.4 PUT & DELETE /api/users/:id
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'users/:id');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'users/:id',
        p_method      => 'PUT',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body CLOB;
    v_req  JSON_OBJECT_T;
    v_id   VARCHAR2(64) := :id;
    v_cnt  NUMBER;
BEGIN
    v_body := ics_lms_api_pkg.blob_to_clob(:body);
    v_req := JSON_OBJECT_T.parse(v_body);

    UPDATE users
       SET name        = NVL(v_req.get_string('name'), name),
           password    = NVL(v_req.get_string('password'), password),
           email       = NVL(v_req.get_string('email'), email),
           phone       = NVL(v_req.get_string('phone'), phone),
           role        = NVL(v_req.get_string('role'), role),
           role_name   = NVL(v_req.get_string('roleName'), role_name),
           title       = NVL(v_req.get_string('title'), title),
           status      = NVL(v_req.get_string('status'), status),
           permissions = CASE WHEN v_req.has('permissions') THEN v_req.get('permissions').to_clob ELSE permissions END
     WHERE id = v_id OR LOWER(username) = LOWER(v_id);

    v_cnt := SQL%ROWCOUNT;
    IF v_cnt = 0 THEN
        ics_lms_api_pkg.write_json_response(404, '{"error":"User not found."}');
        RETURN;
    END IF;
    COMMIT;
    ics_lms_api_pkg.write_json_response(200, '{"status":"success"}');
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'users/:id',
        p_method      => 'DELETE',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_id    VARCHAR2(64) := :id;
    v_uname VARCHAR2(64);
BEGIN
    BEGIN
        SELECT username INTO v_uname FROM users WHERE id = v_id OR LOWER(username) = LOWER(v_id) FETCH FIRST 1 ROWS ONLY;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ics_lms_api_pkg.write_json_response(404, '{"error":"User not found."}');
            RETURN;
    END;

    IF LOWER(v_uname) IN ('sheshadi', 'wathisha') THEN
        ics_lms_api_pkg.write_json_response(403, '{"error":"Cannot delete primary owner/super-administrator account."}');
        RETURN;
    END IF;

    DELETE FROM users WHERE id = v_id OR LOWER(username) = LOWER(v_id);
    ics_lms_api_pkg.add_log('system', 'Administrator', 'Super Admin', 'USER_DELETE', 'Oracle APEX', '0.0.0.0', 'Deleted user ' || v_uname);
    COMMIT;
    ics_lms_api_pkg.write_json_response(200, '{"status":"success","message":"User deleted"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.5 GET & POST /api/students
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'students');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'students',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_clob CLOB := TO_CLOB('[');
    v_first BOOLEAN := TRUE;
BEGIN
    FOR r IN (SELECT raw_data FROM students ORDER BY student_id ASC) LOOP
        IF NOT v_first THEN
            DBMS_LOB.APPEND(v_clob, ',');
        END IF;
        DBMS_LOB.APPEND(v_clob, r.raw_data);
        v_first := FALSE;
    END LOOP;
    DBMS_LOB.APPEND(v_clob, ']');
    ics_lms_api_pkg.write_json_response(200, v_clob);
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'students',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body  CLOB;
    v_elem  JSON_ELEMENT_T;
    v_arr   JSON_ARRAY_T;
    v_obj   JSON_OBJECT_T;
    v_count NUMBER := 0;
BEGIN
    v_body := ics_lms_api_pkg.blob_to_clob(:body);
    v_elem := JSON_ELEMENT_T.parse(v_body);

    IF v_elem.is_array THEN
        v_arr := TREAT(v_elem AS JSON_ARRAY_T);
        v_count := v_arr.get_size;
        FOR i IN 0 .. v_count - 1 LOOP
            v_obj := TREAT(v_arr.get(i) AS JSON_OBJECT_T);
            ics_lms_api_pkg.upsert_student_json(v_obj);
        END LOOP;
        ics_lms_api_pkg.add_log('system', 'Teacher / Admin', 'Educator', 'STUDENTS_SYNC', 'Oracle APEX', '0.0.0.0', 'Synchronized ' || v_count || ' student records in Oracle Database.');
        COMMIT;
        ics_lms_api_pkg.write_json_response(200, '{"status":"success","message":"Students database updated in Oracle APEX!","count":' || v_count || '}');
    ELSIF v_elem.is_object THEN
        v_obj := TREAT(v_elem AS JSON_OBJECT_T);
        ics_lms_api_pkg.upsert_student_json(v_obj);
        ics_lms_api_pkg.add_log('system', 'Teacher / Admin', 'Educator', 'STUDENT_REGISTER', 'Oracle APEX', '0.0.0.0', 'Registered/updated student in Oracle Database.');
        COMMIT;
        ics_lms_api_pkg.write_json_response(200, '{"status":"success","message":"Student saved successfully in Oracle APEX!"}');
    ELSE
        ics_lms_api_pkg.write_json_response(400, '{"error":"Payload must be an array of students or a single student object."}');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        ics_lms_api_pkg.write_json_response(500, '{"error":"' || REPLACE(SQLERRM, '"', '\"') || '"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.6 GET /api/students/:id
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'students/:id');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'students/:id',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_raw CLOB;
BEGIN
    SELECT raw_data INTO v_raw
      FROM students
     WHERE LOWER(student_id) = LOWER(:id)
     FETCH FIRST 1 ROWS ONLY;
    ics_lms_api_pkg.write_json_response(200, v_raw);
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ics_lms_api_pkg.write_json_response(404, '{"error":"Student not found."}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.7 GET & POST /api/config
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'config');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'config',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_cfg CLOB;
BEGIN
    SELECT config_data INTO v_cfg FROM erp_config WHERE config_key = 'master_config' FETCH FIRST 1 ROWS ONLY;
    ics_lms_api_pkg.write_json_response(200, v_cfg);
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        ics_lms_api_pkg.write_json_response(200, '{}');
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'config',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body CLOB := ics_lms_api_pkg.blob_to_clob(:body);
BEGIN
    MERGE INTO erp_config dst
    USING (SELECT 'master_config' AS config_key FROM dual) src
    ON (dst.config_key = src.config_key)
    WHEN MATCHED THEN UPDATE SET dst.config_data = v_body
    WHEN NOT MATCHED THEN INSERT (config_key, config_data) VALUES ('master_config', v_body);

    ics_lms_api_pkg.add_log('system', 'Teacher / Admin', 'Super Admin', 'CONFIG_UPDATE', 'Oracle APEX', '0.0.0.0', 'Updated global LMS ERP configuration.');
    COMMIT;
    ics_lms_api_pkg.write_json_response(200, '{"status":"success","message":"ERP Configuration updated successfully!"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.8 GET & POST /api/documents
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'documents');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'documents',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_clob  CLOB := TO_CLOB('[');
    v_first BOOLEAN := TRUE;
BEGIN
    FOR r IN (SELECT raw_data FROM teacher_docs ORDER BY id DESC) LOOP
        IF NOT v_first THEN
            DBMS_LOB.APPEND(v_clob, ',');
        END IF;
        DBMS_LOB.APPEND(v_clob, r.raw_data);
        v_first := FALSE;
    END LOOP;
    DBMS_LOB.APPEND(v_clob, ']');
    ics_lms_api_pkg.write_json_response(200, v_clob);
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'documents',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body CLOB := ics_lms_api_pkg.blob_to_clob(:body);
    v_elem JSON_ELEMENT_T;
    v_arr  JSON_ARRAY_T;
    v_obj  JSON_OBJECT_T;
BEGIN
    v_elem := JSON_ELEMENT_T.parse(v_body);
    IF v_elem.is_array THEN
        v_arr := TREAT(v_elem AS JSON_ARRAY_T);
        FOR i IN 0 .. v_arr.get_size - 1 LOOP
            v_obj := TREAT(v_arr.get(i) AS JSON_OBJECT_T);
            ics_lms_api_pkg.upsert_doc_json(v_obj);
        END LOOP;
    ELSIF v_elem.is_object THEN
        v_obj := TREAT(v_elem AS JSON_OBJECT_T);
        ics_lms_api_pkg.upsert_doc_json(v_obj);
    END IF;
    ics_lms_api_pkg.add_log('teacher', 'Educator', 'Teacher', 'DOCUMENT_UPLOAD', 'Oracle APEX', '0.0.0.0', 'Uploaded / updated teacher confidential vault document.');
    COMMIT;
    ics_lms_api_pkg.write_json_response(200, '{"status":"success"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.9 GET & POST /api/logs
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'logs');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'logs',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_arr JSON_ARRAY_T := JSON_ARRAY_T();
    v_obj JSON_OBJECT_T;
BEGIN
    FOR r IN (SELECT * FROM activity_logs ORDER BY id DESC FETCH FIRST 500 ROWS ONLY) LOOP
        v_obj := JSON_OBJECT_T();
        v_obj.put('id', r.id);
        v_obj.put('timestamp', r.timestamp);
        v_obj.put('username', r.username);
        v_obj.put('userFullName', r.user_full_name);
        v_obj.put('role', r.role);
        v_obj.put('action', r.action);
        v_obj.put('deviceType', r.device_type);
        v_obj.put('deviceDetail', r.device_detail);
        v_obj.put('ip', r.ip);
        v_obj.put('details', r.details);
        v_arr.append(v_obj);
    END LOOP;
    ics_lms_api_pkg.write_json_response(200, v_arr.to_clob);
END;
]');

    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'logs',
        p_method      => 'POST',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_body CLOB := ics_lms_api_pkg.blob_to_clob(:body);
    v_req  JSON_OBJECT_T := JSON_OBJECT_T.parse(v_body);
BEGIN
    ics_lms_api_pkg.add_log(
        v_req.get_string('username'),
        v_req.get_string('userFullName'),
        v_req.get_string('role'),
        v_req.get_string('action'),
        v_req.get_string('deviceType'),
        NVL(v_req.get_string('ip'), OWA_UTIL.GET_CGI_ENV('REMOTE_ADDR')),
        v_req.get_string('details')
    );
    COMMIT;
    ics_lms_api_pkg.write_json_response(201, '{"status":"success"}');
END;
]');

    -- -------------------------------------------------------------------------
    -- 3.10 GET /api/db/export
    -- -------------------------------------------------------------------------
    ORDS.DEFINE_TEMPLATE(p_module_name => 'ics_lms', p_pattern => 'db/export');
    ORDS.DEFINE_HANDLER(
        p_module_name => 'ics_lms',
        p_pattern     => 'db/export',
        p_method      => 'GET',
        p_source_type => 'plsql/block',
        p_source      => q'[
DECLARE
    v_clob  CLOB := TO_CLOB('{');
    v_cfg   CLOB := '{}';
    v_first BOOLEAN;
BEGIN
    BEGIN
        SELECT config_data INTO v_cfg FROM erp_config WHERE config_key = 'master_config' FETCH FIRST 1 ROWS ONLY;
    EXCEPTION WHEN NO_DATA_FOUND THEN v_cfg := '{}';
    END;

    DBMS_LOB.APPEND(v_clob, '"exportTimestamp":"' || TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'YYYY-MM-DD"T"HH24:MI:SS"Z"') || '",');
    DBMS_LOB.APPEND(v_clob, '"academy":"Sathsarani Science Academy LMS",');
    DBMS_LOB.APPEND(v_clob, '"databaseEngine":"Oracle APEX / ORDS",');
    DBMS_LOB.APPEND(v_clob, '"config":' || v_cfg || ',');

    DBMS_LOB.APPEND(v_clob, '"students":[');
    v_first := TRUE;
    FOR r IN (SELECT raw_data FROM students ORDER BY student_id ASC) LOOP
        IF NOT v_first THEN DBMS_LOB.APPEND(v_clob, ','); END IF;
        DBMS_LOB.APPEND(v_clob, r.raw_data);
        v_first := FALSE;
    END LOOP;
    DBMS_LOB.APPEND(v_clob, '],');

    DBMS_LOB.APPEND(v_clob, '"teacherDocs":[');
    v_first := TRUE;
    FOR r IN (SELECT raw_data FROM teacher_docs ORDER BY id DESC) LOOP
        IF NOT v_first THEN DBMS_LOB.APPEND(v_clob, ','); END IF;
        DBMS_LOB.APPEND(v_clob, r.raw_data);
        v_first := FALSE;
    END LOOP;
    DBMS_LOB.APPEND(v_clob, ']}');

    ics_lms_api_pkg.write_json_response(200, v_clob);
END;
]');

    COMMIT;
END;
/
