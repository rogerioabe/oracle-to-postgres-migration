-- Every foreign key, with the types on both sides. same_type = false deserves a look.
SELECT c.conrelid::regclass  AS child_table,
       a.attname             AS child_column,
       format_type(a.atttypid, a.atttypmod)   AS child_type,
       c.confrelid::regclass AS parent_table,
       pa.attname            AS parent_column,
       format_type(pa.atttypid, pa.atttypmod) AS parent_type,
       a.atttypid = pa.atttypid AS same_type
  FROM pg_constraint c
  CROSS JOIN LATERAL unnest(c.conkey, c.confkey) AS k(child_attnum, parent_attnum)
  JOIN pg_attribute a  ON a.attrelid  = c.conrelid  AND a.attnum  = k.child_attnum
  JOIN pg_attribute pa ON pa.attrelid = c.confrelid AND pa.attnum = k.parent_attnum
 WHERE c.contype = 'f'
   AND c.connamespace = 'helpdesk'::regnamespace
 ORDER BY same_type, child_table;

-- The same column name with different types in different tables.
SELECT column_name, string_agg(DISTINCT data_type, ', ') AS types
  FROM information_schema.columns
 WHERE table_schema = 'helpdesk'
 GROUP BY column_name
HAVING count(DISTINCT data_type) > 1;
