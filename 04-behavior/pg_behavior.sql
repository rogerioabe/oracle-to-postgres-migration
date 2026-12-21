-- Behavior tests on PostgreSQL, the same cases as oracle_behavior.sql.
-- Every test that writes data ends with ROLLBACK.

\echo === 1. Empty string ===
SELECT CASE WHEN '' IS NULL THEN 'NULL' ELSE 'NOT NULL' END AS empty_string;

\echo === 2. Empty string in a NOT NULL column ===
BEGIN;
INSERT INTO helpdesk.agents (agent_id, email, full_name) VALUES (99, 'test@helpdesk.example', '');
SELECT agent_id, full_name, length(full_name) FROM helpdesk.agents WHERE agent_id = 99;
ROLLBACK;

\echo === 3. Concatenation with NULL ===
SELECT 'ticket ' || NULL || '1001' AS concat_result;

\echo === 4. Integer division ===
SELECT 7/2 AS division;

\echo === 5. Timestamp plus a number ===
SELECT opened_at, opened_at + 1 AS next_day FROM helpdesk.tickets WHERE ticket_id = 1002;

\echo === 6. Current time inside a transaction ===
BEGIN;
SELECT now() AS now_1, clock_timestamp() AS clock_1;
SELECT pg_sleep(2);
SELECT now() AS now_2, clock_timestamp() AS clock_2;
COMMIT;

\echo === 7. Statement after an error in the same transaction ===
BEGIN;
INSERT INTO helpdesk.tickets (customer_id, subject) VALUES (999, 'no such customer');
SELECT count(*) AS still_works FROM helpdesk.tickets;
ROLLBACK;

\echo === 8. FROM dual ===
SELECT 1 AS from_dual FROM dual;
