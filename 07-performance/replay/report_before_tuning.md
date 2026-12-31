# Replay report, run 20261231141751

Statements captured from the application on Oracle (`V$SQL`), converted and proved equal, then run 50 times each on both databases with the captured binds.
Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).
Client time includes the SSM tunnel, so it is shown only as a reference.

| Operation | Production executions | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| status_dashboard | 30 | 10.684 | 13.460 | 1.26 | 577.0 | 158.0 | SLOWER | 151.2 / 84.6 |
| sla_breaches | 22 | 5.495 | 56.971 | 10.37 | 1004.0 | 3214.0 | SLOWER | 76.2 / 112.5 |
| open_by_customer | 106 | 0.336 | 0.205 | 0.61 | 138.1 | 129.0 | faster | 141.3 / 73.3 |
| get_ticket | 191 | 0.111 | 0.043 | 0.39 | 7.0 | 5.0 | faster | 70.3 / 70.0 |
| ticket_thread | 111 | 0.139 | 0.055 | 0.40 | 6.0 | 2.0 | faster | 71.0 / 72.2 |
| kb_search | 30 | 0.116 | 0.052 | 0.45 | 6.0 | 1.0 | faster | 70.5 / 70.8 |
| category_tree | 33 | 0.189 | 0.083 | 0.44 | 6.0 | 2.0 | faster | 142.7 / 70.8 |

## Plans: status_dashboard

Oracle (the cursor the replay used):

```
SQL_ID  30sabpx8dph9s, child number 0
-------------------------------------
SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status /* replay 
run=20261231141751 op=status_dashboard */
 
Plan hash value: 4156921903
 
-------------------------------------------------------------------------------------------
| Id  | Operation             | Name              | Rows  | Bytes | Cost (%CPU)| Time     |
-------------------------------------------------------------------------------------------
|   0 | SELECT STATEMENT      |                   |       |       |   146 (100)|          |
|   1 |  HASH GROUP BY        |                   |     3 |    21 |   146   (3)| 00:00:01 |
|   2 |   INDEX FAST FULL SCAN| TICKETS_STATUS_IX |   100K|   684K|   143   (0)| 00:00:01 |
-------------------------------------------------------------------------------------------
 
```

PostgreSQL (binds: []):

```
GroupAggregate  (cost=0.29..2636.32 rows=3 width=14) (actual time=27.001..27.465 rows=3.00 loops=1)
  Group Key: status
  Buffers: shared hit=158
  ->  Index Only Scan using tickets_status_ix on tickets  (cost=0.29..2135.29 rows=100200 width=6) (actual time=0.025..13.093 rows=100200.00 loops=1)
        Heap Fetches: 0
        Index Searches: 1
        Buffers: shared hit=158
Planning Time: 0.111 ms
Execution Time: 27.505 ms
```

## Plans: sla_breaches

Oracle (the cursor the replay used):

```
SQL_ID  0bx9g67w7c4xw, child number 0
-------------------------------------
SELECT COUNT(*) FROM helpdesk.tickets                          WHERE 
status <> 'CLOSED'                            AND (SYSDATE - opened_at) 
* 24 > NVL(sla_hours, 48) /* replay run=20261231141751 op=sla_breaches 
*/
 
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

PostgreSQL (binds: []):

```
Finalize Aggregate  (cost=5363.10..5363.11 rows=1 width=8) (actual time=43.997..44.182 rows=1.00 loops=1)
  Buffers: shared hit=3214
  ->  Gather  (cost=5362.89..5363.10 rows=2 width=8) (actual time=16.091..44.171 rows=3.00 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=3214
        ->  Partial Aggregate  (cost=4362.89..4362.90 rows=1 width=8) (actual time=5.273..5.273 rows=1.00 loops=3)
              Buffers: shared hit=3214
              ->  Parallel Seq Scan on tickets  (cost=0.00..4362.12 rows=305 width=0) (actual time=0.007..5.217 rows=711.00 loops=3)
                    Filter: (((status)::text <> 'CLOSED'::text) AND ((EXTRACT(epoch FROM (LOCALTIMESTAMP(0) - opened_at)) / '3600'::numeric) > (COALESCE(sla_hours, 48))::numeric))
                    Rows Removed by Filter: 32689
                    Buffers: shared hit=3214
Planning Time: 0.096 ms
Execution Time: 44.220 ms
```
