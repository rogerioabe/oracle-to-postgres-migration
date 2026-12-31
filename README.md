# Oracle to PostgreSQL migration — a legacy helpdesk, end to end

Migrating a legacy multi-customer helpdesk from Oracle to PostgreSQL 18, step by step:
assessment, schema conversion, PL/SQL conversion, behavior tests, data migration with AWS DMS and cutover.
Every step has a measured result and a check that proves it, on both databases.

The migrated database is the source of the final project of the lab, a secure RAG platform on PostgreSQL
(embeddings, row-level security per customer). The lab infrastructure lives in [lab-dba](https://github.com/rogerioabe/lab-dba).

## Steps

| Step | Folder | Status | Result |
|---|---|---|---|
| Assessment | [`01-assessment`](01-assessment/) | Done | Ora2Pg level B-5; the report misses the autonomous transaction and maps money to `bigint`; realistic effort 3 to 5 person-days |
| Schema conversion | [`02-schema`](02-schema/) | Done | Types decided from the data, identity instead of sequence + trigger; Oracle and PostgreSQL match on every check, `SUM(cost)` to the cent |
| PL/SQL conversion | [`03-code`](03-code/) | Done | Package as a schema with definer rights; session state, autonomous transaction and global temporary table redesigned; each change proven by a test |
| Behavior tests | [`04-behavior`](04-behavior/) | Done | Eight differences proven on both databases; empty strings blocked again with CHECK constraints; converted code scanned |
| Data migration | [`05-dms`](05-dms/) | Done | Full load + CDC from RDS for Oracle 19c to RDS PostgreSQL 18; a type decision from the schema step had to be repeated in DMS (`NUMBER` arrives with scale 10); foreign keys created after the load as an orphan check |
| Validation | [`06-validation`](06-validation/) | Done | Three layers: row counts, column fingerprints on both databases, DMS row-by-row; a planted one-cent drift was caught down to the exact row |
| 07-performance | [`07-performance`](07-performance) | Done | DMS copied rows but not statistics, and a numeric bind silently skipped the primary key index. Statements captured from Oracle, converted by Ora2Pg, reviewed and proved equal were replayed on both databases: a table doubled by the CDC LOB writes and a report reading 100,000 rows for 2% of them were fixed, leaving 6 operations faster than on Oracle and 1 slower and accepted. |
| Cutover | `08-cutover` | Planned | Controlled switch with a tested rollback plan |

## The source system

A helpdesk shared by several customers: tickets, comments, a knowledge base, an audit log, and a PL/SQL
package that opens and closes tickets. The schema was built with the features that make real migrations hard:

| Oracle feature | Why it matters |
|---|---|
| `NUMBER` without precision for money | Converted to an integer by default |
| `DATE` with time, `SYSDATE` | Different types and time semantics in PostgreSQL |
| Package variables (session state) | No packages in PostgreSQL |
| `PRAGMA AUTONOMOUS_TRANSACTION` | No direct equivalent |
| Global temporary table | Not exported |
| `CONNECT BY`, `(+)`, `DECODE` | Rewritten as `WITH RECURSIVE`, `LEFT JOIN`, `CASE` |
| `DBMS_SCHEDULER` job | Needs another scheduler |
| `''` stored as NULL | Behaves differently on new inserts |

## Environment

| Component | Where |
|---|---|
| Oracle AI Database 26ai Free (23.26.4) | Podman container on the `ora` VM of [lab-dba](https://github.com/rogerioabe/lab-dba) |
| Ora2Pg 25.0 | Same VM, with Oracle Instant Client 23 |
| PostgreSQL 18 | Test target on the same VM; RDS PostgreSQL for the DMS steps |
| Oracle Database 19c SE2 (RDS, License Included) | Source of the DMS steps, built by Terraform in [`05-dms`](05-dms/) |

## Security by default

- No password in files or literal SQL: passwords are typed with `read -rsp`, the SQL*Plus `PASSWORD` command or `\password`.
- The Oracle container password is a podman secret; the listener is bound to `127.0.0.1`.
- Object owners cannot log in: `HELPDESK` is a schema-only account (`NO AUTHENTICATION`); `helpdesk_owner` is `NOLOGIN`
  and objects are created through `SET ROLE`.
- The assessment account has only dictionary access, `READ` and `FLASHBACK`: it reads a consistent snapshot and cannot lock rows.
- Exported data files are not committed; every push is checked with gitleaks.
