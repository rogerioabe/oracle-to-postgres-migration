# Replay report, run 20261230175704

50 executions per operation on each database, same inputs, same order.
Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).
Client time includes the SSM tunnel, so it is shown only as a reference.

| Operation | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) | Client p95 Oracle / PG (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: | ---: |
| get_ticket | 0.107 | 0.045 | 0.42 | 6.6 | 5.0 | faster | 72.3 / 71.2 | 78.3 / 83.6 |
| open_by_customer | 0.261 | 0.131 | 0.50 | 75.3 | 72.5 | faster | 144.3 / 74.4 | 158.6 / 95.9 |
| ticket_thread | 0.121 | 0.044 | 0.37 | 6.0 | 2.0 | faster | 72.2 / 70.2 | 90.4 / 80.4 |
| sla_breaches | 5.486 | 17.344 | 3.16 | 1004.0 | 3214.0 | SLOWER | 77.6 / 87.4 | 89.9 / 127.3 |
| status_dashboard | 8.658 | 13.055 | 1.51 | 577.0 | 166.0 | SLOWER | 153.4 / 84.3 | 161.7 / 109.7 |
| kb_search | 0.155 | 0.045 | 0.29 | 6.0 | 1.0 | faster | 72.7 / 70.8 | 85.4 / 78.8 |
| category_tree | 0.193 | 0.050 | 0.26 | 6.0 | 2.0 | faster | 143.5 / 70.3 | 151.9 / 84.7 |

## Plans: sla_breaches

Oracle (the cursor the replay used):

```
SQL_ID  3tsu44344c7u0, child number 0
-------------------------------------
SELECT COUNT(*) FROM helpdesk.tickets             WHERE status <> 
'CLOSED'               AND (SYSDATE - opened_at) * 24 > NVL(sla_hours, 
48) /* replay run=20261230175704 op=sla_breaches */
 
Plan hash value: 2870398729
 
------------------------------------------------------------------------------
| Id  | Operation          | Name    | Rows  | Bytes | Cost (%CPU)| Time     |
------------------------------------------------------------------------------
|   0 | SELECT STATEMENT   |         |       |       |   273 (100)|          |
|   1 |  SORT AGGREGATE    |         |     1 |    18 |            |          |
|*  2 |   TABLE ACCESS FULL| TICKETS |   107 |  1926 |   273   (1)| 00:00:01 |
------------------------------------------------------------------------------
 
Predicate Information (identified by operation id):
---------------------------------------------------
 
   2 - filter(("STATUS"<>'CLOSED' AND 
              (SYSDATE@!-"OPENED_AT")*24>NVL("SLA_HOURS",48)))
 
```

PostgreSQL (input: None):

```
Finalize Aggregate  (cost=5363.08..5363.09 rows=1 width=8) (actual time=15.086..16.465 rows=1.00 loops=1)
  Buffers: shared hit=3214
  ->  Gather  (cost=5362.86..5363.07 rows=2 width=8) (actual time=11.979..16.456 rows=3.00 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=3214
        ->  Partial Aggregate  (cost=4362.86..4362.87 rows=1 width=8) (actual time=5.722..5.722 rows=1.00 loops=3)
              Buffers: shared hit=3214
              ->  Parallel Seq Scan on tickets  (cost=0.00..4362.12 rows=295 width=0) (actual time=0.016..5.665 rows=709.33 loops=3)
                    Filter: (((status)::text <> 'CLOSED'::text) AND ((EXTRACT(epoch FROM (LOCALTIMESTAMP(0) - opened_at)) / '3600'::numeric) > (COALESCE(sla_hours, 48))::numeric))
                    Rows Removed by Filter: 32691
                    Buffers: shared hit=3214
Planning Time: 0.098 ms
Execution Time: 16.505 ms
```

## Plans: status_dashboard

Oracle (the cursor the replay used):

```
SQL_ID  9g4t9npnqvmdx, child number 0
-------------------------------------
SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status /* replay 
run=20261230175704 op=status_dashboard */
 
Plan hash value: 4156921903
 
-------------------------------------------------------------------------------------------
| Id  | Operation             | Name              | Rows  | Bytes | Cost (%CPU)| Time     |
-------------------------------------------------------------------------------------------
|   0 | SELECT STATEMENT      |                   |       |       |   145 (100)|          |
|   1 |  HASH GROUP BY        |                   |     3 |    21 |   145   (3)| 00:00:01 |
|   2 |   INDEX FAST FULL SCAN| TICKETS_STATUS_IX |   100K|   684K|   142   (0)| 00:00:01 |
-------------------------------------------------------------------------------------------
 
```

PostgreSQL (input: None):

```
GroupAggregate  (cost=0.29..2940.32 rows=3 width=14) (actual time=20.372..20.838 rows=3.00 loops=1)
  Group Key: status
  Buffers: shared hit=166
  ->  Index Only Scan using tickets_status_ix on tickets  (cost=0.29..2439.29 rows=100200 width=6) (actual time=0.025..10.108 rows=100200.00 loops=1)
        Heap Fetches: 0
        Index Searches: 1
        Buffers: shared hit=166
Planning Time: 0.090 ms
Execution Time: 20.873 ms
```
