-- When were the migrated tables last analyzed, and how much changed since?
SELECT relname,
       n_live_tup,
       n_mod_since_analyze,
       last_analyze,
       last_autoanalyze
  FROM pg_stat_user_tables
 WHERE schemaname = 'helpdesk'
 ORDER BY relname;

-- How many columns have planner statistics, per table?
SELECT tablename, count(*) AS columns_with_stats
  FROM pg_stats
 WHERE schemaname = 'helpdesk'
 GROUP BY tablename
 ORDER BY tablename;
