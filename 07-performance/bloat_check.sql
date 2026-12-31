-- Bloat of the migrated tables with LOB columns, measured exactly (pgstattuple reads the whole table).
-- After a CDC load, DMS writes each LOB row twice (INSERT, then UPDATE): expect free_percent near 50%.
-- Needs: CREATE EXTENSION pgstattuple SCHEMA monitor (as the RDS master user).
SELECT relname AS table_name,
       s.table_len / 8192 AS pages,
       s.tuple_percent,
       s.dead_tuple_percent,
       s.free_percent
  FROM (VALUES ('helpdesk.tickets'), ('helpdesk.kb_articles')) AS t(relname),
       LATERAL monitor.pgstattuple(t.relname) AS s;
