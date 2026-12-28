-- Column fingerprints on the target. Same questions as 07_fingerprint_oracle.sql, same output format.
SELECT 'tickets.rows'              AS metric, COUNT(*)::text                      AS value FROM helpdesk.tickets
UNION ALL SELECT 'tickets.sum_cost',          to_char(SUM(cost), 'FM999999990.00')        FROM helpdesk.tickets
UNION ALL SELECT 'tickets.sum_sla_hours',     SUM(sla_hours)::text                        FROM helpdesk.tickets
UNION ALL SELECT 'tickets.null_closed_at',    (COUNT(*) - COUNT(closed_at))::text         FROM helpdesk.tickets
UNION ALL SELECT 'tickets.min_opened_at',     to_char(MIN(opened_at), 'YYYY-MM-DD HH24:MI:SS') FROM helpdesk.tickets
UNION ALL SELECT 'tickets.max_opened_at',     to_char(MAX(opened_at), 'YYYY-MM-DD HH24:MI:SS') FROM helpdesk.tickets
UNION ALL SELECT 'tickets.null_description',  (COUNT(*) - COUNT(description))::text       FROM helpdesk.tickets
UNION ALL SELECT 'tickets.max_len_description', MAX(length(description))::text            FROM helpdesk.tickets
UNION ALL SELECT 'kb_articles.max_len_body',  MAX(length(body))::text                     FROM helpdesk.kb_articles
UNION ALL SELECT 'comments.null_body',        (COUNT(*) - COUNT(body))::text              FROM helpdesk.ticket_comments
UNION ALL SELECT 'comments.max_len_body',     MAX(length(body))::text                     FROM helpdesk.ticket_comments
UNION ALL SELECT 'audit_log.rows',            COUNT(*)::text                              FROM helpdesk.audit_log
ORDER BY 1;
