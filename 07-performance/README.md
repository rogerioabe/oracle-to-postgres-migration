# 07 — Performance after the migration

The PostgreSQL planner chooses a plan from two things it knows about the data: **statistics** and **types**. A migration can leave both wrong without raising a single error. The data is correct (step 06 proved it), but the queries can still be slow.

This step has two parts:

| Part | Lesson | What it proves | Status |
| --- | --- | --- | --- |
| 1. Statistics and types | 26d | The planner has correct statistics, and no query loses its index to a type conversion | Done |
| 2. Workload replay | 26e | The same business operations, captured from Oracle, converted, proved and run on both databases: what got faster, what got slower, and the plan behind each regression | Done |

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
| `bloat_check.sql` | Measures, with pgstattuple, the live rows, dead rows and free space of the tables with LOB columns |
| `replay/scale_oracle.sql` | Adds 100,000 tickets on the Oracle source; CDC carries them to PostgreSQL |
| `replay/common.py` | Connections, secrets and the captured workload, shared by the scripts below |
| `replay/legacy_app.py` | Stage 1: stands in for production on Oracle |
| `replay/capture.py` | Stage 2: captures the application's statements and binds from `V$SQL` |
| `replay/convert.sh` | Stage 3: Ora2Pg drafts; reviewed files are kept |
| `replay/prove.py` | Stage 4: same binds on both databases, results compared |
| `replay/replay.py` | Stage 5: measures the proved statements and writes `report.md` |
| `replay/tuning.sql` | The partial index the replay showed was needed (applied at cutover) |
| `replay/capture/` | The captured and converted SQL, `workload.json` and `proof.json` (`binds.json` is git-ignored) |
| `replay/report_before_tuning.md`, `replay/report.md` | The first and the final replay reports |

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

## Part 2 results: capture, convert, prove and replay (31 Dec 2026)

The list of statements is not written by hand. It comes from what the application really runs on Oracle,
and no statement is measured before its conversion is proved.

| Stage | File | What it does |
| --- | --- | --- |
| 1. Load | `replay/legacy_app.py` | Stands in for production: 500 screen openings on Oracle with random inputs and different weights, identified by `module` and `action` |
| 2. Capture | `replay/capture.py` | Reads `V$SQL` for the application's module (top statements by total time, `MIN_EXECS`) and the bind values sampled in `V$SQL_BIND_CAPTURE` |
| 3. Convert | `replay/convert.sh` | Ora2Pg drafts each statement (`-t QUERY -i`, no Oracle connection); then a review, by a person with AI help. A reviewed file is never overwritten |
| 4. Prove | `replay/prove.py` | Runs each pair with the same captured binds and compares the results: only `match` goes on |
| 5. Replay | `replay/replay.py` | Runs each proved statement 50 times on both databases and compares the time measured inside each one |

### How to run

Prerequisites: the DMS full load and CDC done, the task stopped, both SSM tunnels open (1521 and 5432), and on the
ctl host Python 3 with `oracledb` and `psycopg`, the Oracle Instant Client (thick mode, required by NNE) and
Ora2Pg 25.0. The scripts read the passwords from Secrets Manager at run time; only the ARNs are passed.

```bash
# Once per environment: volume, statistics and the PostgreSQL extensions
orasql "$MASTER" 07-performance/replay/scale_oracle.sql
orasql "$MASTER" <<'SQL'
EXEC DBMS_STATS.GATHER_SCHEMA_STATS('HELPDESK')
SQL
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' -c 'VACUUM (ANALYZE) helpdesk.tickets'
pgrds "$PG_MASTER" helpdesk -c 'SET ROLE helpdesk_owner' \
  -c 'CREATE SCHEMA monitor' -c 'GRANT USAGE, CREATE ON SCHEMA monitor TO pgadmin'
pgrds "$PG_MASTER" helpdesk -c 'CREATE EXTENSION pg_stat_statements SCHEMA monitor' \
  -c 'CREATE EXTENSION pgstattuple SCHEMA monitor'

export ORA_SECRET="$MASTER" PG_SECRET="$PG_MASTER" PG_HOST PG_CA

# 1. Load: production on Oracle (in a real project, the users do this)
python3 07-performance/replay/legacy_app.py

# 2. Capture right after the load (the shared pool forgets)
MIN_EXECS=5 python3 07-performance/replay/capture.py

# 3. Convert: Ora2Pg drafts in capture/pg/ (files already there are kept)
07-performance/replay/convert.sh

# 4. Prove; fix every error or MISMATCH in capture/pg/ and prove again, until all match
python3 07-performance/replay/prove.py

# 5. Replay the proved statements; the report goes to replay/report.md
python3 07-performance/replay/replay.py

# Bloat of the LOB tables, before and after a fix
pgrds "$PG_MASTER" helpdesk -f 07-performance/bloat_check.sql
```

A fix (an index, a `VACUUM FULL`) needs only step 5 again. A change in a reviewed SQL file needs steps 4 and 5.
A new capture needs steps 2 to 5.

Setup: 100,200 tickets on both databases (counts by status equal), DMS task stopped, `DBMS_STATS` on Oracle and
`VACUUM (ANALYZE)` on PostgreSQL. Instances: Oracle on `db.t3.small` (2 vCPU, 2 GiB), PostgreSQL on
`db.t4g.micro` (2 vCPU Graviton, 1 GiB): PostgreSQL had half the memory. The source is Standard Edition 2,
so AWR and SQL Tuning Sets are not available: the capture uses `V$SQL`.

### Conversion and proof

| Statement | Production executions | Ora2Pg draft | Proof | Review |
| --- | ---: | --- | --- | --- |
| get_ticket | 191 | `(+)` → `LEFT OUTER JOIN` | match | none |
| ticket_thread | 111 | unchanged | match | none |
| open_by_customer | 106 | `ROWNUM` → `LIMIT` | match | none |
| status_dashboard | 30 | unchanged | match | none |
| kb_search | 30 | `:1` → `$1` | match | none |
| category_tree | 33 | `CONNECT BY` → `WITH RECURSIVE` | `error`: `column reference "category_id" is ambiguous` | Rewritten: table aliases, the level from the CTE column, `parent_id IS NULL` instead of `coalesce(parent_id::text, '') = ''` |
| sla_breaches | 22 | `SYSDATE - opened_at` → `statement_timestamp() - opened_at` | `error`: `operator does not exist: interval > integer` | Rewritten: `extract(epoch FROM localtimestamp(0) - opened_at) / 3600` |

Ora2Pg got 5 of 7 right. The 2 it got wrong depend on meaning, not syntax: date arithmetic, and `LEVEL` in a
hierarchy. The proof caught both before any timing.

### Final report

The first run, before any fix, is in [`replay/report_before_tuning.md`](replay/report_before_tuning.md).

| Operation | Production executions | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| status_dashboard | 30 | 8.889 | 13.464 | 1.51 | 577.3 | 126.0 | slower, accepted |
| sla_breaches | 22 | 8.566 | 1.307 | 0.15 | 1004.0 | 9.0 | faster (after the fixes) |
| open_by_customer | 106 | 0.358 | 0.192 | 0.54 | 138.1 | 129.0 | faster |
| get_ticket | 191 | 0.117 | 0.045 | 0.38 | 7.0 | 5.0 | faster |
| ticket_thread | 111 | 0.130 | 0.047 | 0.36 | 6.0 | 2.0 | faster |
| kb_search | 30 | 0.122 | 0.033 | 0.27 | 6.2 | 1.0 | faster |
| category_tree | 33 | 0.186 | 0.095 | 0.51 | 6.0 | 2.0 | faster |

### How each regression was found and fixed

| Step | What showed it | Cause | Fix |
| --- | --- | --- | --- |
| 1 | `sla_breaches` 10× slower; PostgreSQL read 3,214 blocks against 1,004 | `n_tup_upd` = 100,000 for 100,000 tickets loaded by CDC: DMS writes each row of a LOB table twice (INSERT, then the LOB with an UPDATE). Autovacuum cleaned the dead rows on its own, but `pgstattuple` still showed 48.8% free space: `VACUUM` does not give pages back | `VACUUM (FULL, ANALYZE)`: 3,214 → 1,615 pages, free space 48.8% → 1.4% |
| 2 | (yesterday) `status_dashboard` switched from an index-only scan to a full scan after the `VACUUM FULL` | `VACUUM FULL` writes a new table with an empty visibility map | A plain `VACUUM (ANALYZE)` right after it |
| 3 | `sla_breaches` still about 2× slower on the compacted table | The report reads 100,000 rows to find the 2% that are not closed | Partial index `(opened_at, sla_hours) WHERE status <> 'CLOSED'` (`tuning.sql`): index-only scan, 9 blocks, 8.6 ms on Oracle → 1.3 ms on PostgreSQL |
| 4 | `status_dashboard` 1.3× to 1.5× slower in every run | PostgreSQL reads fewer blocks (126 against 577) but aggregates 100,000 rows one by one | Accepted: 30 executions, a few ms on a dashboard. If it ran thousands of times a minute, the fix would be pre-computed totals |

### Findings

- **The list comes from the database, not from the DBA.** On SE2, `V$SQL` only holds what is still in the shared
  pool: an hour after the load, the application's cursors had gone (200 executions became 3). Capture right after
  the period that matters, and more than once.
- **The capture finds what nobody would list.** It picked up the application's start-up query (all 100,200 tickets,
  run once), which would have made the replay take an hour through the tunnel. `MIN_EXECS` keeps one-off loads out;
  a rare but important report is captured in its own window.
- **The tools must not touch the capture.** `prove.py` runs the application's exact text, so it added executions to
  the application's cursors; a `/* prove */` comment gives it its own `sql_id`.
- **Ora2Pg does the mechanics, the proof does the trust.** AI help in the review is fine with two rules: only the
  SQL text and the error go to it, never bind values; and nothing is accepted without a `match`.
- **`binds.json` is not committed:** in a real project, bind values are production data.
- **Measure inside the database.** Through the SSM tunnel, every operation cost about 70 ms per round trip on both
  sides on the client; the server time showed the real differences.
- **`pg_stat_statements` drops a comment placed before the statement** and ignores comments when it groups: the tag
  goes at the end of the SQL, and the statistics are reset after the warm-up.
- **Plan a bloat check after CDC on LOB tables.** `bloat_check.sql` (pgstattuple) measures it exactly; autovacuum
  being on is not enough. The cutover needs `VACUUM FULL` (or `pg_repack`) and then a plain `VACUUM`.
- **A tiny table always looks empty:** `kb_articles` shows 95% free space because its 3 rows use one page. Read
  `free_percent` together with the number of pages.
- **One run is not a verdict.** Yesterday, one of five runs was spikes from the small burstable instance; the script
  says `noisy` when the standard deviation is larger than the mean.
- **The fix can beat the source:** the partial index has no direct Oracle equivalent and made the slowest report
  6 times faster than on Oracle.
- **Client side, Oracle needed two round trips for results over 2 rows** (`prefetchrows = 2`): with a 70 ms tunnel,
  `open_by_customer`, `status_dashboard` and `category_tree` took about 145 ms against 72 ms.
- **DMS validation gave up on the 100,000-row transaction** (`Table error`, 1,000 failures counted, none recorded);
  row counts by status proved the data equal.

## Checklist carried to the cutover (step 08)

- Run `ANALYZE` on all migrated tables after the full load, and check with `stats_check.sql` that every table has statistics.
- Run `type_mismatch_check.sql`: every foreign key must have the same type on both sides.
- Check that the application binds integer keys as integers.
- After the CDC load, check the size of tables with LOB columns; if bloated, run `VACUUM FULL` (or `pg_repack`), then a plain `VACUUM (ANALYZE)`.
- Apply `replay/tuning.sql` (partial index for the SLA report).
- Run the replay again on the final environment and keep the report.
- After the CDC load, run `bloat_check.sql`; if a LOB table shows about 50% free space, run `VACUUM FULL` (or `pg_repack`), then a plain `VACUUM (ANALYZE)`.
- Apply `replay/tuning.sql` (partial index for the SLA report).
- Capture again from production close to the cutover, prove, and run the replay on the final environment.
