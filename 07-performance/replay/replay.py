"""Stage 5: replay the proved statements on both databases and compare them.

Each captured statement runs ITERATIONS times on Oracle (its original text) and on PostgreSQL
(its proved conversion), with the captured binds, like the SQL Performance Analyzer does.
The comparison uses the time measured inside each database (V$SQL and pg_stat_statements),
because the client time includes the SSM tunnel.
Optional: ITERATIONS (default 50); --plans-all shows the plans of every statement.
"""
import json
import os
import statistics
import sys
import time

from common import CAPTURE, HERE, connect_oracle, connect_pg, load_capture, run_oracle, run_pg

ITERATIONS = int(os.environ.get("ITERATIONS", "50"))
REPORT = HERE / "report.md"


def tagged(sql, run, op):
    """The tag finds the statement in V$SQL and pg_stat_statements.
    It goes at the end: pg_stat_statements drops a comment that comes before the statement."""
    return f"{sql} /* replay run={run} op={op} */"


def run(cur, stmts, run_id, side, times=None):
    for s in stmts:
        for _ in range(ITERATIONS if times is not None else 5):
            start = time.perf_counter()
            if side == "ora":
                run_oracle(cur, tagged(s["oracle_sql"], run_id, s["action"]), s["values"])
            else:
                run_pg(cur, tagged(s["pg_sql"], run_id, s["action"]), s["values"])
            if times is not None:
                times.setdefault(s["action"], []).append((time.perf_counter() - start) * 1000)


def oracle_stats(cur, run_id):
    cur.execute("""
        SELECT REGEXP_SUBSTR(sql_text, 'op=([a-z0-9_]+)', 1, 1, NULL, 1),
               SUM(executions), SUM(elapsed_time), SUM(buffer_gets), MIN(sql_id)
          FROM v$sql
         WHERE sql_text LIKE '%/* replay run=' || :1 || ' op=%'
         GROUP BY REGEXP_SUBSTR(sql_text, 'op=([a-z0-9_]+)', 1, 1, NULL, 1)""", [run_id])
    # elapsed_time is in microseconds
    return {op: {"ms": float(us) / float(n) / 1000, "blocks": float(gets) / float(n), "sql_id": sql_id}
            for op, n, us, gets, sql_id in cur.fetchall()}


def pg_stats(cur):
    cur.execute("""
        SELECT substring(query FROM 'op=([a-z0-9_]+)'), sum(calls), sum(total_exec_time),
               sum(shared_blks_hit + shared_blks_read), max(stddev_exec_time)
          FROM monitor.pg_stat_statements
         WHERE query LIKE '%/* replay run=%'
         GROUP BY 1""")
    return {op: {"ms": float(ms) / int(n), "blocks": float(b) / int(n), "sd": float(sd)}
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
    proof = json.loads((CAPTURE / "proof.json").read_text())
    stmts = [s for s in load_capture() if proof.get(s["sql_id"], {}).get("status") == "match"]
    skipped = [p["action"] for sid, p in proof.items() if p["status"] != "match"]
    ora, pg = connect_oracle(), connect_pg()
    ocur, pcur = ora.cursor(), pg.cursor()
    run_id = time.strftime("%Y%m%d%H%M%S")
    print(f"run {run_id}: {len(stmts)} proved statements, {ITERATIONS} executions each")

    # 1. Warm-up: fills the caches; its statements are not measured
    pcur.execute("SET ROLE helpdesk_owner")
    run(ocur, stmts, "warmup", "ora")
    run(pcur, stmts, "warmup", "pg")

    # 2. pg_stat_statements ignores comments when it groups, so clear it after the warm-up
    pcur.execute("RESET ROLE")
    pcur.execute("SELECT monitor.pg_stat_statements_reset()")
    pcur.execute("SET ROLE helpdesk_owner")

    # 3. The measured run: Oracle first, then PostgreSQL, never at the same time
    ora_client, pg_client = {}, {}
    run(ocur, stmts, run_id, "ora", ora_client)
    run(pcur, stmts, run_id, "pg", pg_client)
    ora_srv, pg_srv = oracle_stats(ocur, run_id), pg_stats(pcur)

    lines = [
        f"# Replay report, run {run_id}",
        "",
        f"Statements captured from the application on Oracle (`V$SQL`), converted and proved equal, "
        f"then run {ITERATIONS} times each on both databases with the captured binds.",
        "Server time = time inside the database (Oracle `V$SQL`, PostgreSQL `pg_stat_statements`).",
        "Client time includes the SSM tunnel, so it is shown only as a reference.",
        "",
        "| Operation | Production executions | Oracle ms/exec | PostgreSQL ms/exec | PG / Oracle "
        "| Oracle blocks/exec | PG blocks/exec | Verdict | Client p50 Oracle / PG (ms) |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | ---: |",
    ]
    slower = []
    for s in stmts:
        op = s["action"]
        o, g = ora_srv[op], pg_srv[op]
        v = verdict(o["ms"], g["ms"], g["sd"])
        if v == "SLOWER":
            slower.append(s)
        lines.append(
            f"| {op} | {s['executions']} | {o['ms']:.3f} | {g['ms']:.3f} | {g['ms'] / o['ms']:.2f} "
            f"| {o['blocks']:.1f} | {g['blocks']:.1f} | {v} "
            f"| {p(ora_client[op], 50):.1f} / {p(pg_client[op], 50):.1f} |")
    if skipped:
        lines += ["", f"Not replayed (conversion not proved): {', '.join(skipped)}."]

    # 4. The plan of each regression, on both sides
    for s in (stmts if "--plans-all" in sys.argv else slower):
        op = s["action"]
        lines += ["", f"## Plans: {op}", "", "Oracle (the cursor the replay used):", "", "```"]
        ocur.execute("SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(:1, NULL, 'TYPICAL'))",
                     [ora_srv[op]["sql_id"]])
        lines += [r[0] for r in ocur.fetchall()]
        lines += ["```", "", f"PostgreSQL (binds: {s['values']}):", "", "```"]
        lines += [r[0] for r in run_pg(pcur, "EXPLAIN (ANALYZE, BUFFERS) " + s["pg_sql"], s["values"])]
        lines += ["```"]

    REPORT.write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    print(f"\nReport written to {REPORT}")


if __name__ == "__main__":
    main()
