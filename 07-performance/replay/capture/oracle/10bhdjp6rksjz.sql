SELECT category_id, LPAD(' ', 2 * (LEVEL - 1)) || name AS name_path, LEVEL AS lvl
                           FROM helpdesk.categories
                          START WITH parent_id IS NULL
                        CONNECT BY PRIOR category_id = parent_id;
