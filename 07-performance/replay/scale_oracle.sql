-- Adds 100,000 tickets on the Oracle source, so the replay runs on a realistic volume.
-- CDC carries them to PostgreSQL. Run as the RDS master user (orasql "$MASTER").
-- Distribution: 1% OPEN, 1% PENDING, 98% CLOSED; opened in the last 365 days.
INSERT INTO helpdesk.tickets
  (ticket_id, customer_id, category_id, agent_id, subject, status, priority,
   opened_at, closed_at, sla_hours, cost)
SELECT 100000 + LEVEL,
       MOD(LEVEL, 3) + 1,
       MOD(LEVEL, 5) + 1,
       CASE WHEN MOD(LEVEL, 4) = 0 THEN NULL ELSE MOD(LEVEL, 2) + 1 END,
       'Load ticket ' || LEVEL,
       CASE MOD(LEVEL, 100) WHEN 0 THEN 'OPEN' WHEN 1 THEN 'PENDING' ELSE 'CLOSED' END,
       MOD(LEVEL, 3) + 1,
       SYSDATE - 1 - MOD(LEVEL, 365) - MOD(LEVEL, 24) / 24,
       CASE WHEN MOD(LEVEL, 100) > 1
            THEN SYSDATE - 1 - MOD(LEVEL, 365) - MOD(LEVEL, 24) / 24 + 0.5 END,
       24,
       ROUND(10 + MOD(LEVEL, 49000) / 100, 2)
  FROM dual
CONNECT BY LEVEL <= 100000;
COMMIT;

SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status ORDER BY status;
