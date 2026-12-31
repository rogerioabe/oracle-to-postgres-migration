-- reviewed: WITH RECURSIVE rewritten (ambiguous columns, c.level does not exist, parent_id IS NULL)
WITH RECURSIVE tree AS (
  SELECT category_id, name::text AS name_path, 1 AS lvl
    FROM helpdesk.categories
   WHERE parent_id IS NULL
  UNION ALL
  SELECT c.category_id, repeat(' ', 2 * t.lvl) || c.name, t.lvl + 1
    FROM helpdesk.categories c
    JOIN tree t ON c.parent_id = t.category_id)
SELECT * FROM tree;
