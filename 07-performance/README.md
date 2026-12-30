# 07 — Performance after the migration

The PostgreSQL planner chooses a plan from two things it knows about the data: **statistics** and **types**. A migration can leave both wrong without raising a single error. The data is correct (step 06 proved it), but the queries can still be slow.

This step has two parts:

| Part | Lesson | What it proves | Status |
| --- | --- | --- | --- |
| 1. Statistics and types | 26d | The planner has correct statistics, and no query loses its index to a type conversion | Done |
| 2. Workload replay | 26e | The same business operations, run on Oracle and on PostgreSQL, compared one by one: what got faster, what got slower, and the plan behind each regression | Done |

## Files

| File | What it does |
| --- | --- |
| `stats_check.sql` | Shows, for each `helpdesk` table, the live rows, the rows changed since the last analyze, when it was analyzed, and how many columns have statistics |
| `perf_stats_demo.sql` | Builds `perf.tickets_big` (1 million rows, 99% `CLOSED`), runs the same query before and after `ANALYZE`, and shows the plan change |
| `implicit_cast_demo.sql` | Runs a primary-key lookup with the value in four types (bigint, untyped literal, numeric, text), and then the fix |
| `type_mismatch_check.sql` | Lists every foreign key with the types of both sides, and every column name that has different types in different tables |
| `replay/scale_oracle.sql` | Adds 100,000 tickets on the Oracle source (1% `OPEN`, 1% `PENDING`); CDC carries them to PostgreSQL |
| `replay/replay.py` | Runs 7 business operations on both databases (legacy Oracle SQL and converted PostgreSQL SQL, same inputs, same order), reads the server time from `V$SQL` and `pg_stat_statements`, and writes `report.md` with the plans of each regression |
| `replay/tuning.sql` | The partial index the replay showed was needed (applied at cutover) |
| `replay/report_before_tuning.md` | The first replay report, before any fix: `sla_breaches` 3.2× slower on a bloated table |
| `replay/report.md` | The final replay report, after the fixes |

## How to run

```bash
# Statistics on the migrated schema
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -f 07-performance/stats_check.sql

# Analyze the 7 tables, then run stats_check.sql again
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -c '
ANALYZE helpdesk.customers;
ANALYZE helpdesk.categories;
ANALYZE helpdesk.agents;
ANALYZE helpdesk.kb_articles;
ANALYZE helpdesk.tickets;
ANALYZE helpdesk.ticket_comments;
ANALYZE helpdesk.audit_log;'

# The two demos (they use their own schema, perf)
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -f 07-performance/perf_stats_demo.sql
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -f 07-performance/implicit_cast_demo.sql

# Type check on the migrated schema
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -f 07-performance/type_mismatch_check.sql

# Clean up the demo schema
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -c 'DROP SCHEMA perf CASCADE'
```

## Results (RDS for PostgreSQL 18, 29 Dec 2026)

### 1. Statistics after the DMS load

DMS copies rows, not statistics. Right after the full load and CDC, `stats_check.sql` showed:

| Table | Rows | Autoanalyzed? | Columns with statistics (before → after `ANALYZE`) |
| --- | --- | --- | --- |
| agents | 2 | No | 0 → 3 |
| categories | 5 | No | 0 → 3 |
| customers | 3 | No | 0 → 3 |
| kb_articles | 3 | No | 0 → 5 |
| tickets | 200 | Yes | 12 → 12 |
| ticket_comments | 200 | Yes | 5 → 5 |
| audit_log | 266 | Yes | 4 → 4 |

**Finding:** autovacuum analyzes a table only after `50 + 10% of its rows` have changed. The three larger tables passed that line during the load. The four small ones (2 to 5 rows) can never reach 50 changes from a load, so they stayed with no statistics at all, until the manual `ANALYZE`. After it, all 7 tables had statistics and `n_mod_since_analyze = 0`.

**Rule:** run `ANALYZE` on every migrated table right after the full load, before any user query. Don't wait for autovacuum.

### 2. What missing statistics cost

`perf_stats_demo.sql`, query `WHERE status = 'CLOSED'` on 1 million rows (99% of them `CLOSED`):

| | No statistics | After `ANALYZE` |
| --- | --- | --- |
| Estimated rows | 3,051 | about 990,000 (412,264 per worker × 2.4) |
| Actual rows | 990,000 | 990,000 |
| Plan | Bitmap Index Scan on `tickets_big_status` | Parallel Seq Scan |
| Execution time | 287 ms | 175 ms |

Without statistics, the planner used a default selectivity and was wrong by more than 300 times. It chose the index for a query that reads almost the whole table. After `ANALYZE`, `pg_stats` showed `CLOSED` at 0.989 and `OPEN` at 0.011, and the planner switched to a full scan.

**About the time:** the table was in cache in both runs (`shared hit=7353`). Only the first run read the index from disk (836 blocks, about 9 ms of I/O), so the cache explains about 9 ms of the 112 ms difference. The rest comes from the plan. For a fair timing in general, run each query a few times and compare the warm runs. Part 2 (the replay) does this.

PostgreSQL 18 details seen in this output: `EXPLAIN ANALYZE` shows buffers by default, `actual rows` has two decimal places, and `Index Searches` is a new line.

### 3. An index lost to an implicit cast

`implicit_cast_demo.sql`, lookup on the primary key `ticket_id` (bigint) of `perf.tickets_big`:

| Value sent | What PostgreSQL did | Plan | Time |
| --- | --- | --- | --- |
| `500000` (bigint) | Nothing to convert | Index Scan on the primary key | 0.12 ms |
| `'500000'` (untyped literal) | Took the column type: `'500000'::bigint` | Index Scan on the primary key | 0.03 ms |
| `500000::numeric` | Converted the **column**: `(ticket_id)::numeric` | Parallel Seq Scan, 1 million rows read | 148 ms |
| `'500000'::text` | Error: `operator does not exist: bigint = text` | — | — |
| `(500000::numeric)::bigint` (the fix) | Converted the **value** | Index Scan on the primary key | 0.81 ms |

**Finding:** the `numeric` case is the dangerous one. It returns the right row and raises no error, but it reads the whole table and is more than 1,000 times slower. This is what happens when an application written for Oracle binds a `NUMBER` as a decimal (for example JDBC `setBigDecimal`) against a column that became `bigint`. The `text` case is safe, because it fails at once.

**Rule:** in a filter, always cast the value, never the column itself. In the application, bind integer keys as integers (`setLong`, not `setBigDecimal`).

### 4. Type check on the migrated schema

`type_mismatch_check.sql` on `helpdesk`:

- **Foreign keys:** 6 of 6 have the same type on both sides (`bigint = bigint`). No join pays for a conversion.
- **Same column name, different types:** one case, `body`, which is `character varying` in one table and `text` in the other. They came from different Oracle types, and `body` is never a join or filter key, so no change is needed.

The types chosen from the real data in step 02 held: every key is `bigint` on both ends.

## Part 2 results: workload replay (30 Dec 2026)

Setup: 100,200 tickets on both databases (counts by status equal), DMS task stopped, `DBMS_STATS` on Oracle and
`VACUUM (ANALYZE)` on PostgreSQL, a warm-up round, then 50 executions per operation on each database.
Instances: Oracle on `db.t3.small` (2 vCPU, 2 GiB), PostgreSQL on `db.t4g.micro` (2 vCPU Graviton, 1 GiB):
PostgreSQL had half the memory.

### Final report

The first run, before any fix, is in [`replay/report_before_tuning.md`](replay/report_before_tuning.md).

| Operation | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| get_ticket | 0.113 | 0.052 | 0.46 | 6.6 | 5.0 | faster |
| open_by_customer | 0.269 | 0.110 | 0.41 | 75.3 | 72.8 | faster |
| ticket_thread | 0.127 | 0.043 | 0.34 | 6.0 | 2.0 | faster |
| sla_breaches | 5.709 | 1.355 | 0.24 | 1004.0 | 9.0 | faster (after the fix) |
| status_dashboard | 9.603 | 12.682 | 1.32 | 577.0 | 126.0 | slower, accepted |
| kb_search | 0.196 | 0.091 | 0.46 | 6.0 | 1.0 | faster |
| category_tree | 0.195 | 0.050 | 0.26 | 6.0 | 2.0 | faster |

### How each regression was found and fixed

| Round | What the report showed | Cause | Fix |
| --- | --- | --- | --- |
| 1 | `sla_breaches` 3.2× slower; PostgreSQL read 3,214 blocks against 1,004 | The table was twice its size: in CDC, DMS writes each row and then its LOB column (`description`) with a separate UPDATE, so every row left one dead version. `VACUUM` frees dead rows but does not give pages back | `VACUUM (FULL, ANALYZE)`: 3,214 → 1,615 pages |
| 2 | `status_dashboard` went from an index-only scan to a full table scan | `VACUUM FULL` writes a new table with an empty visibility map, so an index-only scan would visit the table for every row | A plain `VACUUM (ANALYZE)` after the `VACUUM FULL` |
| 2 | `get_ticket` 6× slower, with the same plan as before | Cold cache: the rewritten table was read from disk for the first time | Nothing: gone in the next round |
| 3 | Six of seven operations slower at once, same plans | Spikes during the run: minimum times were normal, maximums up to 245 ms, standard deviation larger than the mean. CPU credits were not the cause (balance about 9, RDS T classes run unlimited) | Run again; the script now says `noisy` instead of `SLOWER` when the standard deviation is larger than the mean |
| 4 | `sla_breaches` still about 2× slower | The report reads 100,000 rows to find the 2% that are not closed, and each PostgreSQL row is larger (about 24 bytes of header) | Partial index `(opened_at, sla_hours) WHERE status <> 'CLOSED'` (`tuning.sql`): index-only scan, 1,615 → 9 blocks, 5.7 ms on Oracle → 1.4 ms on PostgreSQL |
| 5 | `status_dashboard` 1.3× slower, stable in every round | PostgreSQL reads fewer blocks (126 against 577) but aggregates 100,000 rows one by one in the executor | Accepted: 3 ms more on a dashboard changes nothing for the user. If it were called thousands of times a minute, the fix would be pre-computed totals |

### Findings

- **Compare operations, not SQL.** The SQL captured on Oracle does not run on PostgreSQL, so each business
  operation is written twice and gets the same inputs in the same order.
- **Measure inside the database.** Through the SSM tunnel, the client saw about 70 ms per round trip for every
  operation on both sides; the server time showed the real differences.
- **`pg_stat_statements` drops a comment placed before the statement.** The tag that identifies each operation goes
  at the end of the SQL; it also ignores comments when it groups, so the statistics are reset before each run.
- **A large CDC load leaves a LOB table bloated.** Plan a `VACUUM FULL` (or `pg_repack`) before the application
  is opened, followed by a plain `VACUUM` for the visibility map.
- **One run is not a verdict.** One of five rounds was spikes from a small burstable instance. The verdict needs
  stable rounds, and real performance tests run on fixed-CPU instances at production size.
- **Not every regression needs a fix.** The decision depends on what the operation costs the user.
- **The fix can beat the source.** The partial index has no direct Oracle equivalent and made the slowest report
  4 times faster than on Oracle.
- **Client side, Oracle needed two round trips for results over 2 rows.** The driver prefetches only 2 rows with
  the execution (`prefetchrows = 2`); with a 70 ms tunnel, `open_by_customer`, `status_dashboard` and
  `category_tree` took about 145 ms against 72 ms. Negligible in a data center, visible over a long distance.
- **DMS validation gave up on a 100,000-row transaction.** `TICKETS` went to `Table error` with 1,000 failures
  counted and none recorded in the failures table: the validator could not compare in time. Row counts by status
  proved the data equal on both sides.

## Checklist carried to the cutover (step 08)

- Run `ANALYZE` on all migrated tables after the full load, and check with `stats_check.sql` that every table has statistics.
- Run `type_mismatch_check.sql`: every foreign key must have the same type on both sides.
- Check that the application binds integer keys as integers.
- After the CDC load, check the size of tables with LOB columns; if bloated, run `VACUUM FULL` (or `pg_repack`), then a plain `VACUUM (ANALYZE)`.
- Apply `replay/tuning.sql` (partial index for the SLA report).
- Run the replay again on the final environment and keep the report.
