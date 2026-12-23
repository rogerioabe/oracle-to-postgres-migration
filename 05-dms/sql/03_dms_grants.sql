-- Connect, read transactions, use LogMiner
GRANT CREATE SESSION         TO dms_user;
GRANT SELECT ANY TRANSACTION TO dms_user;
GRANT LOGMINING              TO dms_user;
GRANT EXECUTE ON rdsadmin.rdsadmin_util TO dms_user;

-- Only the tables being migrated (not SELECT ANY TABLE, not the temporary table)
GRANT SELECT ON helpdesk.customers       TO dms_user;
GRANT SELECT ON helpdesk.categories      TO dms_user;
GRANT SELECT ON helpdesk.agents          TO dms_user;
GRANT SELECT ON helpdesk.tickets         TO dms_user;
GRANT SELECT ON helpdesk.ticket_comments TO dms_user;
GRANT SELECT ON helpdesk.kb_articles     TO dms_user;
GRANT SELECT ON helpdesk.audit_log       TO dms_user;

-- SYS objects: on RDS only through rdsadmin (grantee in upper case)
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_VIEWS',             'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_TAB_PARTITIONS',    'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_INDEXES',           'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_OBJECTS',           'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_TABLES',            'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_USERS',             'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_CATALOG',           'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_CONSTRAINTS',       'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_CONS_COLUMNS',      'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_TAB_COLS',          'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_IND_COLUMNS',       'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_LOG_GROUPS',        'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('ALL_ENCRYPTED_COLUMNS', 'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('DBA_TABLESPACES',       'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('DBA_REGISTRY',          'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('OBJ$',                  'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('REGISTRY$SQLPATCH',     'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$ARCHIVED_LOG',       'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$LOG',                'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$LOGFILE',            'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$DATABASE',           'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$THREAD',             'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$PARAMETER',          'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$NLS_PARAMETERS',     'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$TIMEZONE_NAMES',     'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$TRANSACTION',        'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$CONTAINERS',         'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$LOGMNR_LOGS',        'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('V_$LOGMNR_CONTENTS',    'DMS_USER', 'SELECT');
exec rdsadmin.rdsadmin_util.grant_sys_object('DBMS_LOGMNR',           'DMS_USER', 'EXECUTE');

-- DMS data validation on tables with LOB columns (lesson 26c)
exec rdsadmin.rdsadmin_util.grant_sys_object('DBMS_CRYPTO',           'DMS_USER', 'EXECUTE');
