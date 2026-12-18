-- helpdesk_api: PL/pgSQL version of the Oracle package HELPDESK.HELPDESK_API.
-- Runs as the owner (SECURITY DEFINER, like Oracle AUTHID DEFINER) with a fixed search_path.

-- Private routine: no EXECUTE for the application.
-- Was an autonomous transaction in Oracle; now part of the caller's transaction (business log).
CREATE OR REPLACE FUNCTION helpdesk_api.log_action(p_action text, p_details text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = helpdesk, pg_temp
AS $$
BEGIN
  INSERT INTO audit_log (action, details) VALUES (p_action, p_details);
END;
$$;

CREATE OR REPLACE PROCEDURE helpdesk_api.open_ticket(
  p_customer_id bigint,
  p_subject     varchar,
  p_description text,
  p_category_id bigint,
  OUT p_ticket_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = helpdesk, pg_temp
AS $$
DECLARE
  v_calls int;
BEGIN
  INSERT INTO tickets (customer_id, category_id, subject, description)
  VALUES (p_customer_id, p_category_id, p_subject, p_description)
  RETURNING ticket_id INTO p_ticket_id;

  -- Package variable g_calls -> session setting
  v_calls := coalesce(nullif(current_setting('helpdesk_api.calls', true), '')::int, 0) + 1;
  PERFORM set_config('helpdesk_api.calls', v_calls::text, false);

  PERFORM helpdesk_api.log_action('OPEN', 'ticket ' || p_ticket_id || ' call ' || v_calls);
END;
$$;

CREATE OR REPLACE PROCEDURE helpdesk_api.close_ticket(p_ticket_id bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = helpdesk, pg_temp
AS $$
BEGIN
  UPDATE tickets
     SET status = 'CLOSED', closed_at = localtimestamp(0)
   WHERE ticket_id = p_ticket_id
     AND status <> 'CLOSED';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ticket not found or already closed' USING ERRCODE = 'HD001';
  END IF;

  PERFORM helpdesk_api.log_action('CLOSE', 'ticket ' || p_ticket_id);
END;
$$;

CREATE OR REPLACE FUNCTION helpdesk_api.hours_open(p_ticket_id bigint)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = helpdesk, pg_temp
AS $$
DECLARE
  v_hours numeric;
BEGIN
  -- STRICT keeps Oracle's NO_DATA_FOUND behavior for a missing ticket
  SELECT round(extract(epoch FROM coalesce(closed_at, localtimestamp(0)) - opened_at) / 3600, 1)
    INTO STRICT v_hours
    FROM tickets
   WHERE ticket_id = p_ticket_id;
  RETURN v_hours;
END;
$$;

-- Replaces build_sla_report + the global temporary table tmp_sla_report:
-- the report is returned as rows instead of being written to a session table.
CREATE OR REPLACE FUNCTION helpdesk_api.sla_report()
RETURNS TABLE (ticket_id bigint, hours_open numeric, breached char(1))
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = helpdesk, pg_temp
AS $$
  SELECT t.ticket_id,
         helpdesk_api.hours_open(t.ticket_id),
         CASE WHEN helpdesk_api.hours_open(t.ticket_id) > coalesce(t.sla_hours, 48) THEN 'Y' ELSE 'N' END
    FROM tickets t
   WHERE t.status <> 'CLOSED';
$$;
