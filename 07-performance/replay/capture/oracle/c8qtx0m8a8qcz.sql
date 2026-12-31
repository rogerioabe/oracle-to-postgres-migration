SELECT COUNT(*) FROM helpdesk.tickets
                         WHERE status <> 'CLOSED'
                           AND (SYSDATE - opened_at) * 24 > NVL(sla_hours, 48);
