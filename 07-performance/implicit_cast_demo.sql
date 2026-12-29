-- The same lookup, with the parameter sent in four different types.
\echo == 1. bigint literal: index ==
EXPLAIN (ANALYZE) SELECT * FROM perf.tickets_big WHERE ticket_id = 500000;

\echo == 2. untyped quoted literal: becomes bigint, index ==
EXPLAIN (ANALYZE) SELECT * FROM perf.tickets_big WHERE ticket_id = '500000';

\echo == 3. numeric, as a driver sends an Oracle NUMBER: the COLUMN is cast, no index ==
EXPLAIN (ANALYZE) SELECT * FROM perf.tickets_big WHERE ticket_id = 500000::numeric;

\echo == 4. text: error, no implicit conversion ==
SELECT * FROM perf.tickets_big WHERE ticket_id = '500000'::text;

\echo == The fix: cast the VALUE to the column type, never the column ==
EXPLAIN (ANALYZE) SELECT * FROM perf.tickets_big WHERE ticket_id = (500000::numeric)::bigint;
