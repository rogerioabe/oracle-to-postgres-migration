# 07 — Performance after the migration

The PostgreSQL planner chooses a plan from two things it knows about the data: **statistics** and **types**. A migration can leave both wrong without raising a single error. The data is correct (step 06 proved it), but the queries can still be slow.

This step has two parts:

| Part | Lesson | What it proves | Status |
| --- | --- | --- | --- |
| 1. Statistics and types | 26d | The planner has correct statistics, and no query loses its index to a type conversion | Done |
| 2. Workload replay | 26e | The same business operations, run on Oracle and on PostgreSQL, compared one by one: what got faster, what got slower, and the plan behind each regression | Planned |

## Files

| File | What it does |
| --- | --- |
| `stats_check.sql` | Shows, for each `helpdesk` table, the live rows, the rows changed since the last analyze, when it was analyzed, and how many columns have statistics |
| `perf_stats_demo.sql` | Builds `perf.tickets_big` (1 million rows, 99% `CLOSED`), runs the same query before and after `ANALYZE`, and shows the plan change |
| `implicit_cast_demo.sql` | Runs a primary-key lookup with the value in four types (bigint, untyped literal, numeric, text), and then the fix |
| `type_mismatch_check.sql` | Lists every foreign key with the types of both sides, and every column name that has different types in different tables |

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

## Checklist carried to the cutover (step 08)

- Run `ANALYZE` on all migrated tables after the full load, and check with `stats_check.sql` that every table has statistics.
- Run `type_mismatch_check.sql`: every foreign key must have the same type on both sides.
- Check that the application binds integer keys as integers.
