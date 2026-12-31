"""Stage 1: the legacy application, running on Oracle.

It stands in for production: users opening screens, with random inputs. The DBA does not read this
file; the capture (stage 2) finds its statements in V$SQL by the module name the application sets.
Environment: ORA_SECRET (and ORA_LIB_DIR if needed). Optional: OPERATIONS (default 500).
"""
import os
import random

from common import MODULE, connect_oracle

# The legacy SQL, as the old application has it
SCREENS = {
    "get_ticket": ("""SELECT t.ticket_id, c.name, a.full_name, t.status, t.subject
                        FROM helpdesk.tickets t, helpdesk.customers c, helpdesk.agents a
                       WHERE t.customer_id = c.customer_id
                         AND t.agent_id = a.agent_id (+)
                         AND t.ticket_id = :1""", "ticket", 40),
    "open_by_customer": ("""SELECT * FROM (SELECT ticket_id, subject, opened_at
                                            FROM helpdesk.tickets
                                           WHERE customer_id = :1 AND status = 'OPEN'
                                           ORDER BY opened_at DESC)
                             WHERE ROWNUM <= 20""", "customer", 20),
    "ticket_thread": ("""SELECT comment_id, author, body, created_at
                           FROM helpdesk.ticket_comments
                          WHERE ticket_id = :1
                          ORDER BY created_at""", "ticket", 20),
    "sla_breaches": ("""SELECT COUNT(*) FROM helpdesk.tickets
                         WHERE status <> 'CLOSED'
                           AND (SYSDATE - opened_at) * 24 > NVL(sla_hours, 48)""", None, 5),
    "status_dashboard": ("SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status", None, 5),
    "kb_search": ("SELECT article_id, title FROM helpdesk.kb_articles WHERE UPPER(title) LIKE UPPER(:1)",
                  "term", 5),
    "category_tree": ("""SELECT category_id, LPAD(' ', 2 * (LEVEL - 1)) || name AS name_path, LEVEL AS lvl
                           FROM helpdesk.categories
                          START WITH parent_id IS NULL
                        CONNECT BY PRIOR category_id = parent_id""", None, 5),
}


def main():
    ora = connect_oracle()
    ora.module = MODULE
    cur = ora.cursor()
    cur.execute("SELECT ticket_id FROM helpdesk.tickets")
    tickets = [r[0] for r in cur.fetchall()]
    inputs = {
        "ticket": lambda: [random.choice(tickets)],
        "customer": lambda: [random.randint(1, 3)],
        "term": lambda: [random.choice(["%vpn%", "%slow%", "%restore%", "%backup%"])],
        None: lambda: [],
    }
    names = list(SCREENS)
    weights = [SCREENS[n][2] for n in names]  # some screens are used much more than others
    total = int(os.environ.get("OPERATIONS", "500"))
    for _ in range(total):
        name = random.choices(names, weights)[0]
        sql, kind, _ = SCREENS[name]
        ora.action = name  # what the user is doing, visible in V$SQL.ACTION
        cur.execute(sql, inputs[kind]())
        cur.fetchall()
    print(f"{total} operations run on Oracle as module {MODULE}")


if __name__ == "__main__":
    main()
