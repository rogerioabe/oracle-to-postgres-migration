#!/usr/bin/env bash
# Stage 3: Ora2Pg drafts the PostgreSQL version of each captured statement.
# -i converts a file with no Oracle connection. A file already in capture/pg/ was reviewed: it is kept.
set -euo pipefail
cd "$(dirname "$0")/capture"
mkdir -p pg
work=$(mktemp -d)
printf 'PG_VERSION 18\n' > "$work/ora2pg.conf"
for f in oracle/*.sql; do
  id=$(basename "$f" .sql)
  if [ -e "pg/$id.sql" ]; then
    echo "keep   pg/$id.sql (already there)"
    continue
  fi
  ora2pg -c "$work/ora2pg.conf" -t QUERY -i "$f" -b "$work" -o "$id.sql" > /dev/null
  # drop the Ora2Pg header (comments and SET lines) and the blank lines before the statement
  grep -v -E '^(--|SET |\\set )' "$work/$id.sql" | sed '/./,$!d' > "pg/$id.sql"
  echo "draft  pg/$id.sql"
done
rm -rf "$work"
