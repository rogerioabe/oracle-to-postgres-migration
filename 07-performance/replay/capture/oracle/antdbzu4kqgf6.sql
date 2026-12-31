SELECT * FROM (SELECT ticket_id, subject, opened_at
                                            FROM helpdesk.tickets
                                           WHERE customer_id = :1 AND status = 'OPEN'
                                           ORDER BY opened_at DESC)
                             WHERE ROWNUM <= 20;
