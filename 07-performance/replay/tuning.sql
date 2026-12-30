-- Post-migration tuning found by the replay.
-- sla_breaches reads the whole table to find the ~2% of tickets that are not closed.
-- A partial index holds only those rows, with the columns the report needs (index-only scan).
CREATE INDEX tickets_open_sla_ix ON helpdesk.tickets (opened_at, sla_hours)
  WHERE status <> 'CLOSED';
