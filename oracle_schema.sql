-- =============================================================================
-- Independent Collective School (ICS) ERP & LMS - Oracle Database & APEX Schema
-- =============================================================================
-- Compatibility: Oracle Database 19c, 21c, 23ai, Oracle Autonomous DB (ATP/ADW)
--                and Oracle APEX (apex.oracle.com / OCI APEX Service)
-- =============================================================================
-- Instructions:
--   1. Open Oracle APEX -> SQL Workshop -> SQL Scripts
--   2. Upload and Run this script (oracle_schema.sql)
--   3. Next, run oracle_seed.sql to load initial users, students & config
--   4. Next, run oracle_ords_api.sql to expose the REST APIs for the frontend
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Table: USERS (Multi-User Admin, Teacher & Staff Accounts with RBAC)
-- -----------------------------------------------------------------------------
CREATE TABLE users (
    id              VARCHAR2(64)    NOT NULL PRIMARY KEY,
    username        VARCHAR2(64)    NOT NULL UNIQUE,
    password        VARCHAR2(255)   NOT NULL,
    name            VARCHAR2(255)   NOT NULL,
    email           VARCHAR2(255)   DEFAULT NULL,
    phone           VARCHAR2(64)    DEFAULT NULL,
    role            VARCHAR2(64)    DEFAULT 'teacher' NOT NULL,
    role_name       VARCHAR2(128)   DEFAULT NULL,
    title           VARCHAR2(255)   DEFAULT NULL,
    avatar          CLOB            DEFAULT NULL,
    permissions     CLOB            DEFAULT NULL CHECK (permissions IS JSON),
    status          VARCHAR2(32)    DEFAULT 'active' NOT NULL,
    created_date    VARCHAR2(32)    DEFAULT NULL,
    last_login      VARCHAR2(64)    DEFAULT 'Never logged in',
    last_device     VARCHAR2(128)   DEFAULT 'None',
    device_sessions CLOB            DEFAULT NULL CHECK (device_sessions IS JSON),
    created_at      TIMESTAMP       DEFAULT SYSTIMESTAMP,
    updated_at      TIMESTAMP       DEFAULT SYSTIMESTAMP
);

CREATE INDEX idx_user_role ON users (role);
CREATE INDEX idx_user_status ON users (status);

CREATE OR REPLACE TRIGGER trg_users_updated_at
    BEFORE UPDATE ON users
    FOR EACH ROW
BEGIN
    :NEW.updated_at := SYSTIMESTAMP;
END;
/

-- -----------------------------------------------------------------------------
-- 2. Table: STUDENTS (Comprehensive Student Records, Progress, Marks & Analytics)
-- -----------------------------------------------------------------------------
CREATE TABLE students (
    student_id       VARCHAR2(64)   NOT NULL PRIMARY KEY,
    tab_name         VARCHAR2(128)  DEFAULT NULL,
    name             VARCHAR2(255)  NOT NULL,
    username         VARCHAR2(64)   DEFAULT NULL,
    password         VARCHAR2(255)  DEFAULT NULL,
    grade_class      VARCHAR2(64)   DEFAULT NULL,
    homeroom_teacher VARCHAR2(255)  DEFAULT NULL,
    parent_whatsapp  VARCHAR2(64)   DEFAULT NULL,
    student_info     CLOB           DEFAULT NULL CHECK (student_info IS JSON),
    weekly_progress  CLOB           DEFAULT NULL CHECK (weekly_progress IS JSON),
    monthly_progress CLOB           DEFAULT NULL CHECK (monthly_progress IS JSON),
    assessments      CLOB           DEFAULT NULL CHECK (assessments IS JSON),
    summary          CLOB           DEFAULT NULL CHECK (summary IS JSON),
    teacher_notes    CLOB           DEFAULT NULL,
    student_files    CLOB           DEFAULT NULL CHECK (student_files IS JSON),
    raw_data         CLOB           NOT NULL CHECK (raw_data IS JSON),
    created_at       TIMESTAMP      DEFAULT SYSTIMESTAMP,
    updated_at       TIMESTAMP      DEFAULT SYSTIMESTAMP
);

CREATE INDEX idx_student_name ON students (name);
CREATE INDEX idx_student_grade ON students (grade_class);
CREATE INDEX idx_student_username ON students (username);

CREATE OR REPLACE TRIGGER trg_students_updated_at
    BEFORE UPDATE ON students
    FOR EACH ROW
BEGIN
    :NEW.updated_at := SYSTIMESTAMP;
END;
/

-- -----------------------------------------------------------------------------
-- 3. Table: ERP_CONFIG (Global System Settings, Grading Scale, Batches, Zoom)
-- -----------------------------------------------------------------------------
CREATE TABLE erp_config (
    config_key  VARCHAR2(64) NOT NULL PRIMARY KEY,
    config_data CLOB         NOT NULL CHECK (config_data IS JSON),
    created_at  TIMESTAMP    DEFAULT SYSTIMESTAMP,
    updated_at  TIMESTAMP    DEFAULT SYSTIMESTAMP
);

CREATE OR REPLACE TRIGGER trg_erp_config_updated_at
    BEFORE UPDATE ON erp_config
    FOR EACH ROW
BEGIN
    :NEW.updated_at := SYSTIMESTAMP;
END;
/

-- -----------------------------------------------------------------------------
-- 4. Table: TEACHER_DOCS (Confidential Teacher Vault Documents & Resources)
-- -----------------------------------------------------------------------------
CREATE TABLE teacher_docs (
    id          VARCHAR2(64)  NOT NULL PRIMARY KEY,
    title       VARCHAR2(255) NOT NULL,
    grade       VARCHAR2(64)  DEFAULT NULL,
    category    VARCHAR2(64)  DEFAULT NULL,
    file_url    CLOB          DEFAULT NULL,
    file_size   VARCHAR2(64)  DEFAULT NULL,
    upload_date VARCHAR2(32)  DEFAULT NULL,
    uploaded_by VARCHAR2(255) DEFAULT NULL,
    description CLOB          DEFAULT NULL,
    raw_data    CLOB          DEFAULT NULL CHECK (raw_data IS JSON),
    created_at  TIMESTAMP     DEFAULT SYSTIMESTAMP,
    updated_at  TIMESTAMP     DEFAULT SYSTIMESTAMP
);

CREATE INDEX idx_doc_grade ON teacher_docs (grade);
CREATE INDEX idx_doc_category ON teacher_docs (category);

CREATE OR REPLACE TRIGGER trg_teacher_docs_updated_at
    BEFORE UPDATE ON teacher_docs
    FOR EACH ROW
BEGIN
    :NEW.updated_at := SYSTIMESTAMP;
END;
/

-- -----------------------------------------------------------------------------
-- 5. Table: ACTIVITY_LOGS (Audit Trail, Multi-Device Logs & Security Events)
-- -----------------------------------------------------------------------------
CREATE TABLE activity_logs (
    id             VARCHAR2(64)  NOT NULL PRIMARY KEY,
    timestamp      VARCHAR2(64)  NOT NULL,
    username       VARCHAR2(64)  DEFAULT NULL,
    user_full_name VARCHAR2(255) DEFAULT NULL,
    role           VARCHAR2(64)  DEFAULT NULL,
    action         VARCHAR2(64)  NOT NULL,
    device_type    VARCHAR2(128) DEFAULT NULL,
    device_detail  VARCHAR2(255) DEFAULT NULL,
    ip             VARCHAR2(64)  DEFAULT NULL,
    details        CLOB          DEFAULT NULL,
    created_at     TIMESTAMP     DEFAULT SYSTIMESTAMP
);

CREATE INDEX idx_log_timestamp ON activity_logs (timestamp);
CREATE INDEX idx_log_action ON activity_logs (action);
CREATE INDEX idx_log_username ON activity_logs (username);
