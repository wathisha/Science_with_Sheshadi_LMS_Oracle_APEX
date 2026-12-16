# Oracle APEX & Oracle Database Setup Guide

This project has been updated to work with **Oracle APEX** and **Oracle Database / Autonomous Database** in two ways:

---

## Option A: 100% Native Oracle APEX + ORDS (No Node.js Server Required)

Use this option if you want Oracle APEX / ORDS to serve both the database and all REST APIs (`/api/*`).

### Step 1: Create the Tables
1. Log in to your **Oracle APEX Workspace** (e.g., `apex.oracle.com` or your OCI APEX Service).
2. Go to **SQL Workshop → SQL Scripts → Upload**.
3. Upload **`oracle_schema.sql`** and click **Run**.
   - Creates `USERS`, `STUDENTS`, `ERP_CONFIG`, `TEACHER_DOCS`, and `ACTIVITY_LOGS` with JSON check constraints, indexes, and `UPDATED_AT` triggers.

### Step 2: Load Initial Data
1. In **SQL Workshop → SQL Scripts → Upload**, upload **`oracle_seed.sql`** and click **Run**.
   - Loads your existing users, student records, ERP config, teacher documents, and activity logs using `MERGE INTO`.

### Step 3: Publish the ORDS REST API
1. In **SQL Workshop → SQL Scripts → Upload**, upload **`oracle_ords_api.sql`** and click **Run**.
   - Enables ORDS on your schema, compiles `ICS_LMS_API_PKG`, and publishes all endpoints under `/ords/<your_schema>/api/`:
     - `GET /api/status`
     - `POST /api/auth/login`
     - `GET / POST /api/users`, `PUT / DELETE /api/users/:id`
     - `GET / POST /api/students`, `GET /api/students/:id`
     - `GET / POST /api/config`
     - `GET / POST /api/documents`
     - `GET / POST /api/logs`
     - `GET /api/db/export`

### Step 4: Connect the Frontend
- **If hosting HTML/JS inside Oracle APEX Static Application Files** (under `/ords/<schema>/...`): `assets/js/lms-core.js` automatically detects `/ords/<schema>` from `window.location.pathname`!
- **If hosting HTML/JS externally** (e.g., Vercel, GitHub Pages, or local browser): Set `oracleApexOrdsUrl` in `assets/js/lms-core.js` (`DEFAULT_CLOUD_CONFIG.oracleApexOrdsUrl`) or in browser `localStorage` (`lms_cloud_config`) to:
  ```
  https://<your-apex-host>/ords/<your_schema_alias>
  ```

---

## Option B: Node.js Backend Connected to Oracle Database (Thin Mode)

Use this option if you want to run `server.js` locally or on Render/Railway while storing all data in **Oracle Autonomous Database / Oracle DB**:

1. Copy `env.example` to `.env` and set:
   ```env
   DB_TYPE=oracle
   ORACLE_USER=your_schema_user
   ORACLE_PASSWORD=your_password
   ORACLE_CONNECT_STRING=your_tns_or_easy_connect
   # ORACLE_WALLET_DIR=./wallet
   ```
2. Install dependencies (uses `oracledb` Thin Mode — no Oracle Instant Client required):
   ```bash
   npm install
   ```
3. Test connection & migrate JSON data:
   ```bash
   npm run test:oracle
   npm run migrate:oracle
   ```
4. Start the server:
   ```bash
   npm start
   ```
