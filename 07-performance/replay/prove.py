"""Stage 4: prove each conversion before measuring it.

Runs the Oracle statement and its PostgreSQL version with the same captured binds and compares the results.
A conversion counts only when the results are equal, whoever wrote it: Ora2Pg, an AI assistant or a person.
Rows are compared as sorted lists, so ORDER BY is not checked here.
"""
import json
from datetime import datetime
from decimal import Decimal

import psycopg

from common import CAPTURE, connect_oracle, connect_pg, load_capture, run_oracle, run_pg


def normal(value):
    """The same value from both drivers becomes the same text (24 and 24.000 are equal)."""
    if value is None:
        return "<NULL>"
    if isinstance(value, (int, float, Decimal)):
        return format(Decimal(str(value)).normalize(), "f")
    if isinstance(value, datetime):
        return value.isoformat(sep=" ")
    return str(value)


def rows_key(rows):
    return sorted(tuple(normal(v) for v in row) for row in rows)


def main():
    ocur, pg = connect_oracle().cursor(), connect_pg()
    pcur = pg.cursor()
    pcur.execute("SET ROLE helpdesk_owner")
    proof = {}
    for s in load_capture():
        sid = s["sql_id"]
        if s["pg_sql"] is None:
            status, detail = "missing", "no capture/pg file: run convert.sh"
        else:
            ora_rows = run_oracle(ocur, s["oracle_sql"] + " /* prove */", s["values"])
            try:
                pg_rows = run_pg(pcur, s["pg_sql"], s["values"])
            except psycopg.Error as e:
                status, detail = "error", str(e).splitlines()[0]
            else:
                if rows_key(ora_rows) == rows_key(pg_rows):
                    status, detail = "match", f"{len(ora_rows)} rows"
                else:
                    status, detail = "MISMATCH", f"Oracle {len(ora_rows)} rows, PostgreSQL {len(pg_rows)} rows"
        proof[sid] = {"action": s["action"], "status": status, "detail": detail}
        print(f"{sid}  {s['action']:<18} {status:<9} {detail}")
    (CAPTURE / "proof.json").write_text(json.dumps(proof, indent=2) + "\n")
    bad = [p for p in proof.values() if p["status"] != "match"]
    print(f"\n{len(proof) - len(bad)} of {len(proof)} conversions proved" +
          ("" if not bad else ": fix the others in capture/pg/ and run prove.py again"))


if __name__ == "__main__":
    main()
