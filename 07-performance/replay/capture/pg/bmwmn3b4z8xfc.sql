SELECT comment_id, author, body, created_at
                           FROM helpdesk.ticket_comments
                          WHERE ticket_id = $1
                          ORDER BY created_at;
