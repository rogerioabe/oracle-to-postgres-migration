-- Column fingerprints on the source. Same questions as 07_fingerprint_pg.sql, same output format.
set linesize 200 pagesize 100
column metric format a32
column value  format a40

SELECT 'tickets.rows'              AS metric, TO_CHAR(COUNT(*))                       AS value FROM helpdesk.tickets
UNION ALL SELECT 'tickets.sum_cost',          TO_CHAR(SUM(cost), 'FM999999990.00')         FROM helpdesk.tickets
UNION ALL SELECT 'tickets.sum_sla_hours',     TO_CHAR(SUM(sla_hours))                      FROM helpdesk.tickets
UNION ALL SELECT 'tickets.null_closed_at',    TO_CHAR(COUNT(*) - COUNT(closed_at))         FROM helpdesk.tickets
UNION ALL SELECT 'tickets.min_opened_at',     TO_CHAR(MIN(opened_at), 'YYYY-MM-DD HH24:MI:SS') FROM helpdesk.tickets
UNION ALL SELECT 'tickets.max_opened_at',     TO_CHAR(MAX(opened_at), 'YYYY-MM-DD HH24:MI:SS') FROM helpdesk.tickets
UNION ALL SELECT 'tickets.null_description',  TO_CHAR(SUM(CASE WHEN description IS NULL THEN 1 ELSE 0 END)) FROM helpdesk.tickets
UNION ALL SELECT 'tickets.max_len_description', TO_CHAR(MAX(DBMS_LOB.GETLENGTH(description))) FROM helpdesk.tickets
UNION ALL SELECT 'kb_articles.max_len_body',  TO_CHAR(MAX(DBMS_LOB.GETLENGTH(body)))       FROM helpdesk.kb_articles
UNION ALL SELECT 'comments.null_body',        TO_CHAR(COUNT(*) - COUNT(body))              FROM helpdesk.ticket_comments
UNION ALL SELECT 'comments.max_len_body',     TO_CHAR(MAX(LENGTH(body)))                   FROM helpdesk.ticket_comments
UNION ALL SELECT 'audit_log.rows',            TO_CHAR(COUNT(*))                            FROM helpdesk.audit_log
ORDER BY 1;
