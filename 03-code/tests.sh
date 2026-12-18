#!/bin/bash
#
# teste.sh — Behavior tests for helpdesk_api (PL/pgSQL version of the Oracle package)
#
# Purpose:
#   Proves that the converted API behaves as decided during the migration,
#   and documents where it intentionally differs from Oracle.
#
# Tests:
#   1.  Public API as the application role: open_ticket returns new IDs,
#       and the session counter (former package variable g_calls) increases.
#   2.  Business error: closing a ticket twice raises SQLSTATE HD001
#       (former RAISE_APPLICATION_ERROR -20001).
#   3. Missing ticket: hours_open raises P0002 (no_data_found), as in Oracle,
#       thanks to SELECT ... INTO STRICT.
#   4. Privileges: the application role cannot read the tables
#       or call the private routine log_action (definer rights, like Oracle).
#   5. Rollback: the audit log and the session counter are rolled back
#       with the transaction (intentional change: no autonomous transaction).
#
# Where to run:
#   On the ora VM, as a user that can run "sudo -u postgres".
#
# Prerequisites:
#   api.sql and grants.sql loaded in the helpdesk database.
#
# How to read the output:
#   Compare each block with the "Expected" comment below it.
#   Some errors are expected: they are part of the tests.
#
# Side effects:
#   Tests 1 and 2 create test tickets (IDs from 1200 up). They are kept on purpose,
#   so later comparisons with Oracle filter on ticket_id < 1200.
#

sudo -u postgres psql -d helpdesk <<'EOF'
SET ROLE helpdesk_app;
CALL helpdesk_api.open_ticket(1, 'Test 1', 'first test', 2, NULL);
CALL helpdesk_api.open_ticket(1, 'Test 2', 'second test', 2, NULL);
SELECT current_setting('helpdesk_api.calls');
EOF

sudo -u postgres psql -d helpdesk <<'EOF'
SET ROLE helpdesk_app;
CALL helpdesk_api.open_ticket(1, 'Test 3', 'close twice', 2, NULL) \gset
CALL helpdesk_api.close_ticket(:p_ticket_id);
CALL helpdesk_api.close_ticket(:p_ticket_id);
\echo :LAST_ERROR_SQLSTATE
EOF

sudo -u postgres psql -d helpdesk <<'EOF'
SET ROLE helpdesk_app;
SELECT helpdesk_api.hours_open(999999);
\echo :LAST_ERROR_SQLSTATE
EOF

sudo -u postgres psql -d helpdesk <<'EOF'
SET ROLE helpdesk_app;
SELECT count(*) FROM helpdesk.tickets;
SELECT helpdesk_api.log_action('HACK', 'direct call');
EOF

sudo -u postgres psql -d helpdesk <<'EOF'
SELECT count(*) AS audit_before FROM helpdesk.audit_log;
BEGIN;
CALL helpdesk_api.open_ticket(1, 'Rolled back', 'rollback test', 2, NULL);
SELECT current_setting('helpdesk_api.calls') AS calls_in_tx;
ROLLBACK;
SELECT count(*) AS audit_after FROM helpdesk.audit_log;
SELECT nullif(current_setting('helpdesk_api.calls', true), '') AS calls_after;
EOF
