-- Application role and grants: the application runs the public API only.
CREATE ROLE helpdesk_app NOLOGIN;

REVOKE ALL ON ALL ROUTINES IN SCHEMA helpdesk_api FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE helpdesk_owner IN SCHEMA helpdesk_api
  REVOKE EXECUTE ON ROUTINES FROM PUBLIC;

GRANT USAGE ON SCHEMA helpdesk_api TO helpdesk_app;
GRANT EXECUTE ON PROCEDURE helpdesk_api.open_ticket(bigint, varchar, text, bigint),
                           helpdesk_api.close_ticket(bigint)
  TO helpdesk_app;
GRANT EXECUTE ON FUNCTION helpdesk_api.hours_open(bigint),
                          helpdesk_api.sla_report()
  TO helpdesk_app;
