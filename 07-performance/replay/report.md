# Replay report, run 20261230185637

50 executions per operation on each database, same inputs, same order.
Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).
Client time includes the SSM tunnel, so it is shown only as a reference.

| Operation | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) | Client p95 Oracle / PG (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: | ---: |
| get_ticket | 0.117 | 0.052 | 0.44 | 6.6 | 5.0 | faster | 72.1 / 70.9 | 80.5 / 90.7 |
| open_by_customer | 0.286 | 0.109 | 0.38 | 75.3 | 72.8 | faster | 145.0 / 73.9 | 158.6 / 88.0 |
| ticket_thread | 0.138 | 0.044 | 0.32 | 6.0 | 2.0 | faster | 72.3 / 70.1 | 91.2 / 75.9 |
| sla_breaches | 5.688 | 1.164 | 0.20 | 1004.0 | 9.0 | faster | 78.2 / 71.5 | 87.0 / 80.7 |
| status_dashboard | 8.836 | 12.801 | 1.45 | 577.0 | 126.0 | SLOWER | 153.1 / 84.4 | 160.7 / 104.6 |
| kb_search | 0.176 | 0.086 | 0.49 | 6.0 | 1.0 | faster | 73.1 / 70.6 | 80.1 / 80.8 |
| category_tree | 0.198 | 0.048 | 0.24 | 6.1 | 2.0 | faster | 144.9 / 70.6 | 159.4 / 85.2 |

## Plans: status_dashboard

Oracle (the cursor the replay used):

```
SQL_ID  cx0ba46zwtqf6, child number 0
-------------------------------------
SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status /* replay 
run=20261230185637 op=status_dashboard */
 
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
GroupAggregate  (cost=0.29..2508.32 rows=3 width=14) (actual time=20.024..20.482 rows=3.00 loops=1)
  Group Key: status
  Buffers: shared hit=126
  ->  Index Only Scan using tickets_status_ix on tickets  (cost=0.29..2007.29 rows=100200 width=6) (actual time=0.018..9.852 rows=100200.00 loops=1)
        Heap Fetches: 0
        Index Searches: 1
        Buffers: shared hit=126
Planning Time: 0.110 ms
Execution Time: 20.521 ms
```
