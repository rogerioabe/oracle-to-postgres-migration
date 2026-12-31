SELECT t.ticket_id, c.name, a.full_name, t.status, t.subject
                        FROM helpdesk.tickets t, helpdesk.customers c, helpdesk.agents a
                       WHERE t.customer_id = c.customer_id
                         AND t.agent_id = a.agent_id (+)
                         AND t.ticket_id = :1;
