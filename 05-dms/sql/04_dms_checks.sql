PROMPT == Can read a migrated table (expected: 200) ==
SELECT COUNT(*) AS tickets FROM helpdesk.tickets;

PROMPT == Can read the redo metadata (expected: ARCHIVELOG) ==
SELECT log_mode FROM v$database;

PROMPT == Cannot change data (expected: ORA-01031) ==
UPDATE helpdesk.tickets SET status = 'OPEN' WHERE ticket_id = 1000;

PROMPT == Cannot read what is not migrated (expected: ORA-00942) ==
SELECT COUNT(*) FROM helpdesk.tmp_sla_report;
