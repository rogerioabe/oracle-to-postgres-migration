-- DMS target user: writes only the migrated tables, plus its own control schema.
-- Run in database helpdesk as helpdesk_owner.
GRANT CONNECT ON DATABASE helpdesk TO dms_target;
GRANT USAGE ON SCHEMA helpdesk TO dms_target;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA helpdesk TO dms_target;

-- DMS writes its apply exceptions here, not in public or in the application schema
CREATE SCHEMA dms_control;
GRANT USAGE, CREATE ON SCHEMA dms_control TO dms_target;
