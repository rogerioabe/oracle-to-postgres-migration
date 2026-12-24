-- Target database for the DMS steps. Run as the RDS master user, connected to postgres.
CREATE ROLE helpdesk_owner NOLOGIN;
GRANT helpdesk_owner TO pgadmin WITH INHERIT FALSE, SET TRUE;  -- SET ROLE only, no inherited rights

CREATE DATABASE helpdesk OWNER helpdesk_owner;
REVOKE ALL ON DATABASE helpdesk FROM PUBLIC;  -- no default CONNECT or TEMP for everyone
GRANT CONNECT ON DATABASE helpdesk TO pgadmin;
