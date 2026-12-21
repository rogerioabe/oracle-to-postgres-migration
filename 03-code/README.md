# 03 — PL/SQL conversion: the helpdesk_api package

Converts the Oracle package `HELPDESK.HELPDESK_API` to PL/pgSQL and redesigns what has no PostgreSQL
equivalent: package state, autonomous transaction, global temporary table and scheduler job.
Every decision that changes behavior is proven by a test.

| File | What it shows |
|---|---|
| `package_ora2pg.sql` | Ora2Pg draft of the package, kept as a reference; not loaded |
| `api.sql` | Final PL/pgSQL version: schema `helpdesk_api`, definer rights, fixed `search_path` |
| `grants.sql` | Application role `helpdesk_app`: executes the public API only; `PUBLIC` executes nothing |
| `tests.sh` | Five behavior tests with the expected result of each block |
| `search_path_attack.sql` | Self-contained demo: a SECURITY DEFINER routine without a pinned search_path, hijacked with temporary tables, and the fix |

## Decisions

| Oracle | PostgreSQL | Why |
|---|---|---|
| Package `helpdesk_api` | Schema `helpdesk_api`, one routine per procedure or function | No packages in PostgreSQL; calls keep the same qualified names |
| Private routine `log_action` | Function without `EXECUTE` for the application | Every new function is executable by `PUBLIC` until revoked |
| `AUTHID DEFINER` (default) | `SECURITY DEFINER` + `SET search_path = helpdesk, pg_temp` | PostgreSQL runs as the caller by default; the fixed path blocks object hijacking |
| Package variable `g_calls` | Session setting (`set_config` / `current_setting`) | Text only, and rolled back with the transaction, unlike Oracle |
| `PRAGMA AUTONOMOUS_TRANSACTION` in `log_action` | Plain `INSERT` in the caller's transaction | It is a business log: if the change is rolled back, the log must not claim it happened |
| `RAISE_APPLICATION_ERROR(-20001)` | `RAISE EXCEPTION ... USING ERRCODE = 'HD001'` | The application now checks the SQLSTATE instead of the ORA code |
| `SELECT ... INTO` (raises `NO_DATA_FOUND`) | `SELECT ... INTO STRICT` | Without `STRICT`, PostgreSQL returns NULL silently |
| `(d2 - d1) * 24` on `DATE` | `extract(epoch FROM d2 - d1) / 3600` | Timestamp minus timestamp is an interval, not days |
| `SYSDATE` | `localtimestamp(0)` | Same type as the converted `DATE` columns |
| `build_sla_report` + global temporary table | Function `sla_report()` returning rows | The temporary table only carried the result; a set-returning function needs no table |
| `DBMS_SCHEDULER` job `SLA_REPORT_JOB` | Not migrated | It filled a session-level table that no other session could read: dead code |

## Tests

| # | Test | Proves |
|---|---|---|
| 1 | Open two tickets as `helpdesk_app` | New IDs from the identity; the session counter reaches 2, like `g_calls` |
| 2 | Close the same ticket twice | Second call fails with SQLSTATE `HD001` |
| 3 | `hours_open` for a missing ticket | Fails with `P0002` (`no_data_found`), as in Oracle |
| 4 | Read a table and call `log_action` as `helpdesk_app` | Both denied: the application sees only the API |
| 5 | Open a ticket and roll back | Audit row and session counter are rolled back too: the intended change from the autonomous transaction |

## What the Ora2Pg draft did

The draft compiles, but several routines would fail or misbehave at run time.
It was used as a reference, not loaded.

| Item | Ora2Pg draft | Final version |
|---|---|---|
| Package | Flat functions named `helpdesk_api_<routine>` | Schema `helpdesk_api`, so the application keeps calling `helpdesk_api.open_ticket` |
| Autonomous transaction | `dblink` wrapper around `log_action`, with a connection string to edit | Plain `INSERT` (business log); no extra connection per call |
| `g_calls` | `set_config` + `current_setting` without the missing-ok flag, so the first call of a session can fail | `current_setting(..., true)` with `nullif` and a default of 0 |
| `SQL%ROWCOUNT` | `GET DIAGNOSTICS ... = ROW_COUNT` (correct) | `IF NOT FOUND` (simpler) |
| `RAISE_APPLICATION_ERROR(-20001)` | `RAISE EXCEPTION` with SQLSTATE `45001` | SQLSTATE `HD001`, chosen for the application |
| `SELECT ... INTO` | `INTO STRICT` (correct) | Same |
| `DATE` arithmetic | Kept `(... - opened_at) * 24`: in PostgreSQL that is an interval, not a number of hours | `extract(epoch FROM ...) / 3600` |
| `SYSDATE` | `clock_timestamp()` (a `timestamptz`, mixed with `timestamp` columns) | `localtimestamp(0)` |
| Global temporary table | Kept `DELETE`/`INSERT` on `tmp_sla_report`, a table that was never exported | Function `sla_report()` returning rows |
| Definer rights | `SECURITY DEFINER` on every routine, but only a file-level `SET search_path`, which does not stay with each function | Same, plus `SET search_path = helpdesk, pg_temp` on every routine |

## Comparison with Oracle

Same data on both sides; test tickets created in PostgreSQL are excluded (`ticket_id < 1200`).

| Check | Oracle | PostgreSQL | OK? |
|---|---|---|---|
| `hours_open`, ticket 1002 | 483.6 | 483.6 | Yes |
| `hours_open`, ticket 1005 | 56.1 | 56.1 | Yes |
| `hours_open`, ticket 1008 | 8.6 | 8.6 | Yes |
| `hours_open`, ticket 1011 | 451 | 451.0 | Yes: same value; `numeric` shows the scale, Oracle `NUMBER` drops the trailing zero |
| `hours_open`, ticket 1014 | 119.8 | 119.8 | Yes |
| SLA report: open tickets | 134 | 134 | Yes (200 loaded, 66 closed) |
| SLA report: breached | 134 | 134 | Yes |

The `DATE` arithmetic (`(d2 - d1) * 24`) and its replacement (`extract(epoch FROM d2 - d1) / 3600`)
give the same hours, and `sla_report()` returns what `build_sla_report` wrote to the temporary table.
