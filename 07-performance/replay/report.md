# Replay report, run 20261231143638

Statements captured from the application on Oracle (`V$SQL`), converted and proved equal, then run 50 times each on both databases with the captured binds.
Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).
Client time includes the SSM tunnel, so it is shown only as a reference.

| Operation | Production executions | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec | PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| status_dashboard | 30 | 8.889 | 13.464 | 1.51 | 577.3 | 126.0 | SLOWER | 150.3 / 84.5 |
| sla_breaches | 22 | 8.566 | 1.307 | 0.15 | 1004.0 | 9.0 | faster | 77.9 / 71.6 |
| open_by_customer | 106 | 0.358 | 0.192 | 0.54 | 138.1 | 129.0 | faster | 143.0 / 73.4 |
| get_ticket | 191 | 0.117 | 0.045 | 0.38 | 7.0 | 5.0 | faster | 71.3 / 70.1 |
| ticket_thread | 111 | 0.130 | 0.047 | 0.36 | 6.0 | 2.0 | faster | 71.4 / 70.6 |
| kb_search | 30 | 0.122 | 0.033 | 0.27 | 6.2 | 1.0 | faster | 70.4 / 70.8 |
| category_tree | 33 | 0.186 | 0.095 | 0.51 | 6.0 | 2.0 | faster | 141.7 / 69.9 |

## Plans: status_dashboard

Oracle (the cursor the replay used):

```
SQL_ID  6956r555nxz4a, child number 0
-------------------------------------
SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status /* replay 
run=20261231143638 op=status_dashboard */
 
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
GroupAggregate  (cost=0.29..2508.32 rows=3 width=14) (actual time=22.868..23.447 rows=3.00 loops=1)
  Group Key: status
  Buffers: shared hit=126
  ->  Index Only Scan using tickets_status_ix on tickets  (cost=0.29..2007.29 rows=100200 width=6) (actual time=0.618..11.689 rows=100200.00 loops=1)
        Heap Fetches: 0
        Index Searches: 1
        Buffers: shared hit=126
Planning Time: 0.916 ms
Execution Time: 24.215 ms
```
