# 06 — Validation: prove that what arrived is what left

A green migration task and equal row counts prove that no row was lost. They don't prove that the values arrived
intact: a rounded number, a cut text or a value changed on the target after the load all pass a row count.
This step validates the migration on both databases, in three layers.

| Layer | What it compares | Tells you | Cost |
|---|---|---|---|
| Row counts | rows per table | rows lost or duplicated | almost none |
| Column fingerprints | sums, longest text, `NULL` counts, first and last date | **which column** changed | low: one query per table, on each side |
| DMS validation | each row against the row with the same key | **which row** changed | high: reads both tables in full |

## Files

| File | What it does |
|---|---|
| `fingerprint_oracle.sql` | 12 column fingerprints on the Oracle source |
| `fingerprint_pg.sql` | the same 12 questions on PostgreSQL, same output format |

DMS validation itself is a task setting, in [`05-dms/terraform/task-settings.json`](../05-dms/terraform/task-settings.json)
(`ValidationSettings.EnableValidation = true`).

### Rules for comparing two different databases

- Numbers: compare `SUM` and `COUNT`, printed with the same number of decimals on both sides.
- Texts and LOBs: compare lengths in **characters** (`DBMS_LOB.GETLENGTH`/`LENGTH` and `length`), not bytes.
- `NULL`s: `COUNT(*) - COUNT(col)`. Oracle's `COUNT()` doesn't accept a `CLOB` (`ORA-00932`), so the source
  counts them with `SUM(CASE WHEN col IS NULL THEN 1 ELSE 0 END)`: same question, different SQL.
- Dates: `MIN` and `MAX` printed as `YYYY-MM-DD HH24:MI:SS` on both sides; a time zone shift shows at once.

## Results

The environment was rebuilt from code for this step (network, RDS PostgreSQL, RDS for Oracle, DMS), and the task
ran with validation on.

- DMS validation after the full load: all 7 tables `Validated`, 0 pending, 0 failed.
- Column fingerprints, identical on both databases:

  | Metric | Oracle | PostgreSQL |
  |---|---:|---:|
  | `tickets.rows` | 200 | 200 |
  | `tickets.sum_cost` | 52572.50 | 52572.50 |
  | `tickets.sum_sla_hours` | 4128 | 4128 |
  | `tickets.null_closed_at` | 134 | 134 |
  | `tickets.min_opened_at` | 2026-11-28 17:19:46 | 2026-11-28 17:19:46 |
  | `tickets.max_opened_at` | 2026-12-28 16:04:06 | 2026-12-28 16:04:06 |
  | `tickets.null_description` | 0 | 0 |
  | `tickets.max_len_description` | 25 | 25 |
  | `kb_articles.max_len_body` | 53 | 53 |
  | `comments.null_body` | 20 | 20 |
  | `comments.max_len_body` | 13 | 13 |
  | `audit_log.rows` | 266 | 266 |

  `sum_cost` equal to the cent proves that the Oracle `NUMBER`, carried by DMS with scale 10, was not rounded.
  Equal dates prove there was no time zone shift.

### Planted drift: proving the checks can fail

A check that never failed proves nothing. One cent was changed directly on the target (`ticket_id = 1005`),
outside DMS:

| Check | Result |
|---|---|
| Row counts | still equal |
| DMS validation | still `Validated`: it only checks what the task moves |
| Column fingerprint | `tickets.sum_cost` = `52572.51` on PostgreSQL: **which column** |
| DMS revalidation (`reload-tables --reload-option validate-only`) | `Mismatched records`, 1 failure: key `1005`, `[{'COST': '320.22'}, {'cost': '320.23'}]`: **which row** |

After the change was undone and the table revalidated, it went back to `Validated`.

## Findings

- The failures table is `awsdms_validation_failures_v2` (the documentation names `_v1`). It is created in the
  control schema (`dms_control`) as soon as validation starts, owned by the DMS user. Read it with the DMS account:
  the application owner gets `permission denied`, by design.
- The failures table is a **history**: the row stays after the data is fixed and revalidated. The current state is
  `ValidationState` in the table statistics. A validation report shows both: what was found, when, and the state now.
- A mismatch first shows as `Pending records`: DMS waits and compares again before declaring a failure, because
  during CDC a difference can be a change still on its way.
- DMS validation only checks what the task moves. A change made directly on the target is found only by a
  revalidation or by the fingerprints.
- `information_schema.tables` hides tables the current role has no privilege on; `pg_tables` shows them all.

## Reproduce

With the DMS task running (see [`05-dms`](../05-dms/)) and the tunnels open:

```bash
orasql "$MASTER" 06-validation/fingerprint_oracle.sql
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -f 06-validation/fingerprint_pg.sql

aws dms describe-table-statistics --profile lab --no-cli-pager --replication-task-arn "$TASK" \
  --query 'TableStatistics[].[TableName,FullLoadRows,ValidationState,ValidationPendingRecords,ValidationFailedRecords]' \
  --output table
```
