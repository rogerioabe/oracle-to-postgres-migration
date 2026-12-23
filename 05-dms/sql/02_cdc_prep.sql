set serveroutput on

PROMPT == Before ==
SELECT log_mode, supplemental_log_data_min AS supp_min, supplemental_log_data_pk AS supp_pk
  FROM v$database;

PROMPT == Keep archived redo for 24 hours (room for a stopped DMS task) ==
exec rdsadmin.rdsadmin_util.set_configuration('archivelog retention hours', 24);
commit;
exec rdsadmin.rdsadmin_util.show_configuration;

PROMPT == Supplemental logging: minimal + primary key columns ==
exec rdsadmin.rdsadmin_util.alter_supplemental_logging('ADD');
exec rdsadmin.rdsadmin_util.alter_supplemental_logging('ADD', 'PRIMARY KEY');

PROMPT == After ==
SELECT log_mode, supplemental_log_data_min AS supp_min, supplemental_log_data_pk AS supp_pk
  FROM v$database;

PROMPT == Permanent tables DMS could not track by key (expected: no rows) ==
SELECT t.table_name
  FROM dba_tables t
 WHERE t.owner = 'HELPDESK'
   AND t.temporary = 'N'
   AND NOT EXISTS (SELECT 1
                     FROM dba_constraints c
                    WHERE c.owner = t.owner
                      AND c.table_name = t.table_name
                      AND c.constraint_type IN ('P', 'U'));

PROMPT == Temporary tables: left out of the migration ==
SELECT table_name FROM dba_tables WHERE owner = 'HELPDESK' AND temporary = 'Y';
