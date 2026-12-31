"""Shared by the replay scripts: connections, secrets and the captured workload.

Passwords come from Secrets Manager at run time (aws CLI), never from a file or the environment.
Environment: ORA_SECRET, PG_SECRET, PG_HOST, PG_CA (and ORA_LIB_DIR if the Instant Client came from a zip).
"""
import json
import os
import re
import subprocess
from datetime import datetime
from decimal import Decimal
from pathlib import Path

import oracledb
import psycopg

HERE = Path(__file__).resolve().parent
CAPTURE = HERE / "capture"
MODULE = "helpdesk-app"  # the name the legacy application gives itself in V$SESSION / V$SQL

oracledb.defaults.fetch_lobs = False     # CLOB as str (sql_fulltext)
oracledb.defaults.fetch_decimals = True  # NUMBER as Decimal, like psycopg's numeric


def secret(arn):
    out = subprocess.run(
        ["aws", "secretsmanager", "get-secret-value", "--profile", "lab",
         "--secret-id", arn, "--query", "SecretString", "--output", "text"],
        capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def connect_oracle():
    creds = secret(os.environ["ORA_SECRET"])
    # NNE (required on the RDS Oracle) only works in thick mode
    oracledb.init_oracle_client(lib_dir=os.environ.get("ORA_LIB_DIR"))
    return oracledb.connect(user=creds["username"], password=creds["password"],
                            dsn="localhost:1521/LEGACY")


def connect_pg():
    creds = secret(os.environ["PG_SECRET"])
    return psycopg.connect(host=os.environ["PG_HOST"], hostaddr="127.0.0.1", port=5432,
                           dbname="helpdesk", user=creds["username"], password=creds["password"],
                           sslmode="verify-full", sslrootcert=os.environ["PG_CA"], autocommit=True)


def read_sql(path):
    """A statement file without the final ';' (Oracle rejects it, psycopg would see two commands)."""
    return path.read_text().strip().rstrip(";").strip()


def pg_placeholders(sql):
    """Ora2Pg writes $1, $2...; psycopg takes %(p1)s, %(p2)s... (a literal % must be doubled)."""
    return re.sub(r"\$(\d+)", r"%(p\1)s", sql.replace("%", "%%"))


def bind_values(binds):
    """Captured binds (V$SQL_BIND_CAPTURE) to Python values, in position order."""
    values = []
    for b in sorted(binds, key=lambda b: b["position"]):
        kind, text = b["type"], b["value"]
        if kind.startswith("NUMBER"):
            value = Decimal(text)
            values.append(int(value) if value == value.to_integral_value() else value)
        elif kind.startswith("DATE") or kind.startswith("TIMESTAMP"):
            values.append(datetime.fromisoformat(text))
        else:
            values.append(text)
    return values


def load_capture():
    """The captured statements, each with its Oracle SQL, PostgreSQL SQL (if converted) and binds."""
    workload = json.loads((CAPTURE / "workload.json").read_text())
    binds = json.loads((CAPTURE / "binds.json").read_text())
    for stmt in workload:
        sid = stmt["sql_id"]
        stmt["oracle_sql"] = read_sql(CAPTURE / "oracle" / f"{sid}.sql")
        pg_file = CAPTURE / "pg" / f"{sid}.sql"
        stmt["pg_sql"] = read_sql(pg_file) if pg_file.exists() else None
        stmt["values"] = bind_values(binds.get(sid, []))
    return workload


def run_oracle(cur, sql, values):
    cur.execute(sql, values)
    return cur.fetchall()


def run_pg(cur, sql, values):
    cur.execute(pg_placeholders(sql), {f"p{i}": v for i, v in enumerate(values, 1)})
    return cur.fetchall()
