"""Stage 2: capture from Oracle what the application really runs.

Reads V$SQL for the application's module, takes the top statements by total time, and saves for each one
its full text and the bind values Oracle sampled (V$SQL_BIND_CAPTURE).
On Enterprise Edition with the Diagnostics and Tuning Packs, the source would be AWR or a SQL Tuning Set;
on Standard Edition 2 (this lab), V$SQL is what there is.
Environment: ORA_SECRET (and ORA_LIB_DIR if needed). Optional: TOP (default 20).
"""
import json
import os

from common import CAPTURE, MODULE, connect_oracle


def main():
    top = int(os.environ.get("TOP", "20"))
    cur = connect_oracle().cursor()
    cur.execute("""
        SELECT sql_id, MAX(action), SUM(executions), SUM(elapsed_time)
          FROM v$sql
         WHERE module = :module
           AND command_type = 3              -- SELECT only (writes come in the cutover lesson)
         GROUP BY sql_id
         HAVING SUM(executions) >= :min_execs  -- a one-off (a startup load) is not workload
         ORDER BY SUM(elapsed_time) DESC
         FETCH FIRST :top ROWS ONLY""", module=MODULE, top=top, min_execs=int(os.environ.get("MIN_EXECS", "2")))
    rows = cur.fetchall()

    (CAPTURE / "oracle").mkdir(parents=True, exist_ok=True)
    workload, binds = [], {}
    for sql_id, action, execs, elapsed_us in rows:
        cur.execute("SELECT sql_fulltext FROM v$sql WHERE sql_id = :sid AND ROWNUM = 1", sid=sql_id)
        text = cur.fetchone()[0]
        (CAPTURE / "oracle" / f"{sql_id}.sql").write_text(text.strip() + ";\n")

        cur.execute("""
            SELECT position, datatype_string, value_string
              FROM v$sql_bind_capture
             WHERE sql_id = :sid
               AND child_number = (SELECT MIN(child_number) FROM v$sql_bind_capture WHERE sql_id = :sid)
             ORDER BY position""", sid=sql_id)
        captured = [{"position": int(p), "type": t, "value": v} for p, t, v in cur.fetchall()]
        if any(b["value"] is None for b in captured):
            print(f"skip {sql_id} ({action or sql_id}): a bind value was not captured")
            continue
        binds[sql_id] = captured
        name = action or sql_id
        workload.append({"sql_id": sql_id, "action": name, "executions": int(execs),
                         "ms_per_exec": round(int(elapsed_us) / int(execs) / 1000, 3)})
        print(f"{sql_id}  {name:<18} {int(execs):>6} executions  binds: {[b['value'] for b in captured]}")

    (CAPTURE / "workload.json").write_text(json.dumps(workload, indent=2) + "\n")
    (CAPTURE / "binds.json").write_text(json.dumps(binds, indent=2) + "\n")  # data: git-ignored
    print(f"{len(workload)} statements captured in {CAPTURE}")


if __name__ == "__main__":
    main()
