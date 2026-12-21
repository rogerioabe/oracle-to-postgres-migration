# 04 — Behavior tests: what converts but behaves differently

Behavior differences do not raise errors at conversion or load time; they return different results later.
The same eight tests ran on Oracle and on PostgreSQL, every one of them behaved differently, and each one
has a fix proven on PostgreSQL.

| File | What it shows |
|---|---|
| `oracle_behavior.sql`, `oracle_results.txt` | The eight tests on Oracle AI Database 26ai Free and their output |
| `pg_behavior.sql`, `pg_results.txt` | The same tests on PostgreSQL 18 and their output, followed by the fixes |
| `not_empty_checks.sql` | `CHECK (col <> '')` on every required text column of the schema |

Every test that writes data runs inside a transaction and ends with `ROLLBACK`.

## Behavior matrix

| # | Test | Oracle | PostgreSQL | Fix | Where |
|---|---|---|---|---|---|
| 1 | `'' IS NULL` | `NULL` | `NOT NULL` | Review `IS NULL` checks on text; `nullif(col, '')` where needed | Application |
| 2 | `''` into a `NOT NULL` column | `ORA-01400`, row rejected | Row stored with an empty name (`length` 0) | `CHECK (col <> '')` | Database |
| 3 | `'ticket ' \|\| NULL \|\| '1001'` | `ticket 1001` | `NULL`: the whole message disappears | `concat()` ignores NULL → `ticket 1001` | Code |
| 4 | `7/2` | `3.5` | `3` (integer division) | `7::numeric / 2` → `3.5` | Code |
| 5 | Date plus `1` | Next day | `operator does not exist: timestamp + integer` | `+ interval '1 day'` → next day | Code |
| 6 | Current time, 2 s apart, same transaction | `SYSDATE` advanced 2 s | `now()` unchanged; `clock_timestamp()` advanced 2 s | Choose on purpose: `now()` for one moment per transaction, `clock_timestamp()` for the wall clock | Code |
| 7 | Statement after a failed one | `ORA-02291`, then the next `SELECT` works | `current transaction is aborted` until `ROLLBACK` | Savepoint + `ROLLBACK TO SAVEPOINT`: the next `SELECT` works | Application / PL/pgSQL |
| 8 | `SELECT 1 FROM dual` | `1` | `relation "dual" does not exist` | `SELECT 1` without `FROM` | Code |

Related differences from earlier steps: `NUMBER` without precision mapped to `bigint` (02-schema),
`SELECT INTO` returning NULL without `STRICT` (03-code), and row order after `CONNECT BY` (02-schema).

## Fix for test 2: required text columns

`not_empty_checks.sql` adds `CHECK (col <> '')` to the ten required text columns. The existing data
passed every check. After the fix, the same insert fails again, as on Oracle, but with a different code:

```
ERROR:  new row for relation "agents" violates check constraint "agents_full_name_not_empty"
SQLSTATE 23514 (check_violation)   -- Oracle: ORA-01400
```

The application has to handle `23514` instead of `ORA-01400`. Nullable text columns (`tickets.description`,
`ticket_comments.body`) were left without the check: there, an empty string and NULL stay different values,
and the application decides which one it writes.

## Scan of the converted code

`03-code/api.sql` was scanned for the risky patterns (`= ''`, `||`, integer division, date `+ 1`, `FROM dual`,
`ROWNUM`, `SYSDATE`, `now()`):

- `'ticket ' || p_ticket_id` in `open_ticket` and `close_ticket`: not affected, the ID is never NULL there.
- `extract(epoch FROM ...) / 3600` in `hours_open`: not affected, `extract` returns `numeric`.
- No `FROM dual`, `ROWNUM`, `SYSDATE` or date `+ 1`: all replaced in the PL/SQL conversion.

## Finding: system-generated constraint names

Test 7 shows the foreign key on PostgreSQL as `sys_c008940`: Ora2Pg kept the name that Oracle generated
for an unnamed constraint. Error messages and monitoring now point to a meaningless name.
Unnamed Oracle constraints should be renamed during the conversion, for example
`tickets_customer_id_fkey`.
