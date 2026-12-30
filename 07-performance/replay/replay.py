"""Replay the same business operations on Oracle and on PostgreSQL, and compare them.

Each operation is written twice: the legacy Oracle SQL and the converted PostgreSQL SQL.
Both databases get the same operations, in the same order, with the same inputs.
The comparison uses the time measured inside each database (V$SQL and pg_stat_statements),
because the client time includes the SSM tunnel.

Passwords come from Secrets Manager at run time (aws CLI), never from a file or the environment.
Required environment: ORA_SECRET, PG_SECRET, PG_HOST, PG_CA. Optional: ITERATIONS (default 50).
"""
import json
import os
import random
import statistics
import subprocess
import sys
import time
from pathlib import Path

import oracledb
import psycopg

# operation: (Oracle SQL, PostgreSQL SQL, kind of input)
OPS = {
    "get_ticket": (
        """SELECT t.ticket_id, c.name, a.full_name, t.status, t.subject
             FROM helpdesk.tickets t, helpdesk.customers c, helpdesk.agents a
            WHERE t.customer_id = c.customer_id
              AND t.agent_id = a.agent_id (+)
              AND t.ticket_id = :1""",
        """SELECT t.ticket_id, c.name, a.full_name, t.status, t.subject
             FROM helpdesk.tickets t
             JOIN helpdesk.customers c ON c.customer_id = t.customer_id
             LEFT JOIN helpdesk.agents a ON a.agent_id = t.agent_id
            WHERE t.ticket_id = %s""",
        "ticket",
    ),
    "open_by_customer": (
        """SELECT * FROM (SELECT ticket_id, subject, opened_at
                            FROM helpdesk.tickets
                           WHERE customer_id = :1 AND status = 'OPEN'
                           ORDER BY opened_at DESC)
            WHERE ROWNUM <= 20""",
        """SELECT ticket_id, subject, opened_at
             FROM helpdesk.tickets
            WHERE customer_id = %s AND status = 'OPEN'
            ORDER BY opened_at DESC
            LIMIT 20""",
        "customer",
    ),
    "ticket_thread": (
        """SELECT comment_id, author, body, created_at
             FROM helpdesk.ticket_comments
            WHERE ticket_id = :1
            ORDER BY created_at""",
        """SELECT comment_id, author, body, created_at
             FROM helpdesk.ticket_comments
            WHERE ticket_id = %s
            ORDER BY created_at""",
        "ticket",
    ),
    "sla_breaches": (
        """SELECT COUNT(*) FROM helpdesk.tickets
            WHERE status <> 'CLOSED'
              AND (SYSDATE - opened_at) * 24 > NVL(sla_hours, 48)""",
        """SELECT count(*) FROM helpdesk.tickets
            WHERE status <> 'CLOSED'
              AND extract(epoch FROM localtimestamp(0) - opened_at) / 3600 > coalesce(sla_hours, 48)""",
        None,
    ),
    "status_dashboard": (
        "SELECT status, COUNT(*) FROM helpdesk.tickets GROUP BY status",
        "SELECT status, count(*) FROM helpdesk.tickets GROUP BY status",
        None,
    ),
    "kb_search": (
        "SELECT article_id, title FROM helpdesk.kb_articles WHERE UPPER(title) LIKE UPPER(:1)",
        "SELECT article_id, title FROM helpdesk.kb_articles WHERE title ILIKE %s",
        "term",
    ),
    "category_tree": (
        """SELECT category_id, LPAD(' ', 2 * (LEVEL - 1)) || name AS name_path, LEVEL AS lvl
             FROM helpdesk.categories
            START WITH parent_id IS NULL
          CONNECT BY PRIOR category_id = parent_id""",
        """WITH RECURSIVE tree AS (
             SELECT category_id, name::text AS name_path, 1 AS lvl
               FROM helpdesk.categories
              WHERE parent_id IS NULL
             UNION ALL
             SELECT c.category_id, repeat(' ', 2 * t.lvl) || c.name, t.lvl + 1
               FROM helpdesk.categories c
               JOIN tree t ON c.parent_id = t.category_id)
           SELECT * FROM tree""",
        None,
    ),
}

ITERATIONS = int(os.environ.get("ITERATIONS", "50"))
REPORT = Path(__file__).resolve().parent / "report.md"


def secret(arn):
    """Read a secret with the aws CLI: the password stays in memory only."""
    out = subprocess.run(
        ["aws", "secretsmanager", "get-secret-value", "--profile", "lab",
         "--secret-id", arn, "--query", "SecretString", "--output", "text"],
        capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def tagged(sql, run, op):
    """The tag finds the statement in V$SQL and pg_stat_statements.
    It goes at the end: pg_stat_statements drops a comment that comes before the statement."""
    return f"{sql} /* replay run={run} op={op} */"


def build_workload(ticket_ids):
    """Same operations, same inputs, same order for both databases."""
    rng = random.Random(42)
    inputs = {
        "ticket": lambda: rng.choice(ticket_ids),
        "customer": lambda: rng.randint(1, 3),
        "term": lambda: rng.choice(["%vpn%", "%slow%", "%restore%", "%backup%"]),
        None: lambda: None,
    }
    work = [(op, inputs[kind]()) for op, (_, _, kind) in OPS.items() for _ in range(ITERATIONS)]
    rng.shuffle(work)
    return work


def run(cur, work, run_id, side):
    """Run the workload on one database; return the client times per operation (ms)."""
    times = {op: [] for op in OPS}
    for op, value in work:
        sql = tagged(OPS[op][0 if side == "ora" else 1], run_id, op)
        start = time.perf_counter()
        if value is None:
            cur.execute(sql)
        else:
            cur.execute(sql, [value])
        cur.fetchall()
        times[op].append((time.perf_counter() - start) * 1000)
    return times


def oracle_stats(cur, run_id):
    cur.execute("""
        SELECT REGEXP_SUBSTR(sql_text, 'op=([a-z_]+)', 1, 1, NULL, 1),
               SUM(executions), SUM(elapsed_time), SUM(buffer_gets), MIN(sql_id)
          FROM v$sql
         WHERE sql_text LIKE '%/* replay run=' || :1 || ' op=%'
         GROUP BY REGEXP_SUBSTR(sql_text, 'op=([a-z_]+)', 1, 1, NULL, 1)""", [run_id])
    # elapsed_time is in microseconds
    return {op: {"calls": n, "ms": us / n / 1000, "blocks": gets / n, "sql_id": sql_id}
            for op, n, us, gets, sql_id in cur.fetchall()}


def pg_stats(cur):
    cur.execute("""
        SELECT substring(query FROM 'op=([a-z_]+)'), sum(calls), sum(total_exec_time),
               sum(shared_blks_hit + shared_blks_read), max(stddev_exec_time)
          FROM monitor.pg_stat_statements
         WHERE query LIKE '%/* replay run=%'
         GROUP BY 1""")
    return {op: {"calls": int(n), "ms": float(ms) / int(n), "blocks": float(b) / int(n), "sd": float(sd)}
            for op, n, ms, b, sd in cur.fetchall()}


def verdict(ora_ms, pg_ms, pg_sd):
    """Ignore differences under 0.05 ms (noise); otherwise a 20% band.
    A slower mean with a standard deviation larger than itself is spikes, not the SQL: run again."""
    if abs(pg_ms - ora_ms) < 0.05:
        return "same"
    ratio = pg_ms / ora_ms
    if ratio > 1.2:
        return "noisy" if pg_sd > pg_ms else "SLOWER"
    if ratio < 0.8:
        return "faster"
    return "same"


def p(values, q):
    return statistics.quantiles(values, n=100)[q - 1]


def main():
    ora_creds = secret(os.environ["ORA_SECRET"])
    pg_creds = secret(os.environ["PG_SECRET"])

    # NNE (required on the RDS Oracle) only works in thick mode
    oracledb.init_oracle_client(lib_dir=os.environ.get("ORA_LIB_DIR"))
    ora = oracledb.connect(user=ora_creds["username"], password=ora_creds["password"],
                           dsn="localhost:1521/LEGACY")
    pg = psycopg.connect(host=os.environ["PG_HOST"], hostaddr="127.0.0.1", port=5432,
                         dbname="helpdesk", user=pg_creds["username"],
                         password=pg_creds["password"], sslmode="verify-full",
                         sslrootcert=os.environ["PG_CA"], autocommit=True)
    ocur, pcur = ora.cursor(), pg.cursor()

    ocur.execute("SELECT ticket_id FROM helpdesk.tickets")
    work = build_workload([r[0] for r in ocur.fetchall()])
    run_id = time.strftime("%Y%m%d%H%M%S")
    print(f"run {run_id}: {len(work)} operations per database")

    # 1. Warm-up: fills the caches; its statements are not measured
    pcur.execute("SET ROLE helpdesk_owner")
    run(ocur, work[:len(OPS) * 5], "warmup", "ora")
    run(pcur, work[:len(OPS) * 5], "warmup", "pg")

    # 2. pg_stat_statements ignores comments when it groups, so clear it after the warm-up
    pcur.execute("RESET ROLE")
    pcur.execute("SELECT monitor.pg_stat_statements_reset()")
    pcur.execute("SET ROLE helpdesk_owner")

    # 3. The measured run: Oracle first, then PostgreSQL, never at the same time
    ora_client = run(ocur, work, run_id, "ora")
    pg_client = run(pcur, work, run_id, "pg")
    ora_srv, pg_srv = oracle_stats(ocur, run_id), pg_stats(pcur)
    missing = [op for op in OPS if op not in ora_srv or op not in pg_srv]
    if missing:
        sys.exit(f"no server statistics for {missing}: Oracle has {sorted(ora_srv)}, PostgreSQL has {sorted(pg_srv)}")

    lines = [
        f"# Replay report, run {run_id}",
        "",
        f"{ITERATIONS} executions per operation on each database, same inputs, same order.",
        "Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).",
        "Client time includes the SSM tunnel, so it is shown only as a reference.",
        "",
        "| Operation | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle | Oracle blocks/exec "
        "| PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) | Client p95 Oracle / PG (ms) |",
        "| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: | ---: |",
    ]
    slower = []
    for op in OPS:
        o, g = ora_srv[op], pg_srv[op]
        v = verdict(o["ms"], g["ms"], g["sd"])
        if v == "SLOWER":
            slower.append(op)
        lines.append(
            f"| {op} | {o['ms']:.3f} | {g['ms']:.3f} | {g['ms'] / o['ms']:.2f} "
            f"| {o['blocks']:.1f} | {g['blocks']:.1f} | {v} "
            f"| {p(ora_client[op], 50):.1f} / {p(pg_client[op], 50):.1f} "
            f"| {p(ora_client[op], 95):.1f} / {p(pg_client[op], 95):.1f} |")

    # 4. The plan of each regression, on both sides
    plans_for = OPS if "--plans-all" in sys.argv else slower
    for op in plans_for:
        sample = next(value for name, value in work if name == op)
        lines += ["", f"## Plans: {op}", "", "Oracle (the cursor the replay used):", "", "```"]
        ocur.execute("SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(:1, NULL, 'TYPICAL'))",
                     [ora_srv[op]["sql_id"]])
        lines += [r[0] for r in ocur.fetchall()]
        lines += ["```", "", f"PostgreSQL (input: {sample}):", "", "```"]
        explain = "EXPLAIN (ANALYZE, BUFFERS) " + OPS[op][1]
        pcur.execute(explain) if sample is None else pcur.execute(explain, [sample])
        lines += [r[0] for r in pcur.fetchall()]
        lines += ["```"]

    REPORT.write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    print(f"\nReport written to {REPORT}")


if __name__ == "__main__":
    main()
