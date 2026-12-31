-- reviewed: interval arithmetic rewritten (SYSDATE - date is days in Oracle, an interval in PostgreSQL)
SELECT COUNT(*) FROM helpdesk.tickets
 WHERE status <> 'CLOSED'
   AND extract(epoch FROM localtimestamp(0) - opened_at) / 3600 > coalesce(sla_hours, 48);
