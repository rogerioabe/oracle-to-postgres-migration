SELECT t.ticket_id, c.name, a.full_name, t.status, t.subject
                        FROM helpdesk.customers c, helpdesk.tickets t
LEFT OUTER JOIN helpdesk.agents a ON (t.agent_id = a.agent_id)
WHERE t.customer_id = c.customer_id  AND t.ticket_id = $1;
