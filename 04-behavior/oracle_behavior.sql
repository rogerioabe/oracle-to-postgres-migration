-- Behavior tests on Oracle. Run as SYSTEM in FREEPDB1.
-- Every test that writes data ends with ROLLBACK.
SET SERVEROUTPUT ON

PROMPT === 1. Empty string ===
SELECT CASE WHEN '' IS NULL THEN 'NULL' ELSE 'NOT NULL' END AS empty_string FROM dual;

PROMPT === 2. Empty string in a NOT NULL column ===
INSERT INTO helpdesk.agents (agent_id, email, full_name) VALUES (99, 'test@helpdesk.example', '');
ROLLBACK;

PROMPT === 3. Concatenation with NULL ===
SELECT 'ticket ' || NULL || '1001' AS concat_result FROM dual;

PROMPT === 4. Integer division ===
SELECT 7/2 AS division FROM dual;

PROMPT === 5. Date plus a number ===
SELECT opened_at, opened_at + 1 AS next_day FROM helpdesk.tickets WHERE ticket_id = 1002;

PROMPT === 6. Current time inside a transaction ===
DECLARE
  t1 DATE;
  t2 DATE;
BEGIN
  t1 := SYSDATE;
  DBMS_SESSION.SLEEP(2);
  t2 := SYSDATE;
  DBMS_OUTPUT.PUT_LINE('seconds between the two SYSDATE calls: ' || ROUND((t2 - t1) * 86400));
END;
/

PROMPT === 7. Statement after an error in the same transaction ===
INSERT INTO helpdesk.tickets (customer_id, subject) VALUES (999, 'no such customer');
SELECT COUNT(*) AS still_works FROM helpdesk.tickets;
ROLLBACK;

PROMPT === 8. FROM dual ===
SELECT 1 AS from_dual FROM dual;
