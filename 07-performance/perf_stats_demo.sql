-- Lab table: 1 million tickets, 99% CLOSED and 1% OPEN.
-- Autovacuum off on this table only, so we decide when statistics exist.
CREATE SCHEMA perf;

CREATE TABLE perf.tickets_big (
  ticket_id   bigint PRIMARY KEY,
  customer_id bigint NOT NULL,
  status      varchar(10) NOT NULL,
  cost        numeric(10,2)
) WITH (autovacuum_enabled = false);

INSERT INTO perf.tickets_big
SELECT g,
       1 + g % 1000,
       CASE WHEN g % 100 = 0 THEN 'OPEN' ELSE 'CLOSED' END,
       round((random() * 500)::numeric, 2)
  FROM generate_series(1, 1000000) AS g;

CREATE INDEX tickets_big_status ON perf.tickets_big (status);

\echo == No statistics yet ==
SELECT count(*) AS columns_with_stats FROM pg_stats WHERE schemaname = 'perf';
EXPLAIN (ANALYZE, TIMING OFF) SELECT sum(cost) FROM perf.tickets_big WHERE status = 'CLOSED';

ANALYZE perf.tickets_big;

\echo == After ANALYZE ==
SELECT most_common_vals, most_common_freqs
  FROM pg_stats WHERE schemaname = 'perf' AND attname = 'status';
EXPLAIN (ANALYZE, TIMING OFF) SELECT sum(cost) FROM perf.tickets_big WHERE status = 'CLOSED';
