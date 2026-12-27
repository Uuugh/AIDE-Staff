#!/bin/sh
# test_import_todo_to_jobs.sh - test the one-time import on a COPY of staff.db, never the real one.
# Usage: test_import_todo_to_jobs.sh SOURCE_DB   (read only; copied by the sqlite backup API)
# Delete with the import script after the live import (Job 83).
set -eu
SRC=${1:?usage: test_import_todo_to_jobs.sh SOURCE_DB}
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
IMP=$HERE/import_todo_to_jobs_2026-12-27.py
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
AIDE_STATE_DIR=$TMP
export AIDE_STATE_DIR
fail=0
ok() { printf 'PASS %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }

# Copy the source through the sqlite backup API, so a running writer cannot tear it.
python3 -I -c '
import sqlite3, sys
s = sqlite3.connect("file:%s?mode=ro" % sys.argv[1], uri=True)
d = sqlite3.connect(sys.argv[2]); s.backup(d); d.close()' "$SRC" "$TMP/staff.db"

# q SQL: one value from the copy.
q() { python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute(sys.argv[2]).fetchone()[0])' "$TMP/staff.db" "$1"; }
# fingerprint: hash of every row that must not change (old jobs, all list_item rows).
fp() { q "SELECT group_concat(x) FROM (SELECT job_id||title||status||assignment||ifnull(meta,'') x FROM jobs WHERE job_id <= $1 ORDER BY job_id)"; q "SELECT group_concat(id||text||done||pos) FROM (SELECT * FROM list_item ORDER BY id)"; }

maxjob=$(q 'SELECT max(job_id) FROM jobs')
jobs0=$(q 'SELECT count(*) FROM jobs')
imp0=$(q 'SELECT count(*) FROM list_item_imported')
li0=$(q 'SELECT count(*) FROM list_item')
back0=$(q "SELECT count(*) FROM jobs WHERE status='backlog'")
fp "$maxjob" >"$TMP/before.txt"

# 1. dry run writes nothing.
DRY=1 python3 -I "$IMP" >"$TMP/dry.txt" || bad 'dry run failed'
[ "$(q 'SELECT count(*) FROM jobs')" = "$jobs0" ] && ok 'dry run wrote nothing' || bad 'dry run wrote rows'

# 2. real run: +36 jobs, +36 imported rows.
python3 -I "$IMP" >"$TMP/run1.txt" || bad 'run 1 failed'
[ "$(q 'SELECT count(*) FROM jobs')" = "$((jobs0 + 36))" ] && ok '+36 jobs' || bad 'job count'
[ "$(q 'SELECT count(*) FROM list_item_imported')" = "$((imp0 + 36))" ] && ok '+36 imported rows' || bad 'imported count'
[ "$(q "SELECT count(*) FROM jobs WHERE status='backlog'")" = "$((back0 + 36))" ] && ok 'all 36 are backlog' || bad 'backlog count'
[ "$(q "SELECT count(*) FROM jobs WHERE job_id > $maxjob AND meta LIKE '%waits_for%'")" = 0 ] && ok 'no waits_for set' || bad 'waits_for set'
[ "$(q "SELECT count(*) FROM jobs WHERE job_id > $maxjob AND json_extract(meta,'\$.list_item') IN (SELECT id FROM list_item_imported)")" = 36 ] && ok 'meta.list_item links 36 to list_item_imported' || bad 'links'
[ "$(q "SELECT count(*) FROM jobs WHERE job_id > $maxjob AND assignment NOT LIKE 'From to-do item %'")" = 0 ] && ok 'assignments carry the item text' || bad 'assignment'
[ "$(q "SELECT count(*) FROM jobs j JOIN list_item l ON l.id = json_extract(j.meta,'\$.list_item') WHERE j.job_id > $maxjob AND instr(j.assignment, l.text) > 0")" = 36 ] && ok 'item text verbatim in assignment' || bad 'verbatim'
[ "$(q "SELECT count(*) FROM job_steps WHERE job_id > $maxjob")" = 0 ] && ok 'no steps (backlog)' || bad 'steps'

# 3. rerun adds nothing.
python3 -I "$IMP" >"$TMP/run2.txt" || bad 'run 2 failed'
[ "$(q 'SELECT count(*) FROM jobs')" = "$((jobs0 + 36))" ] && [ "$(q 'SELECT count(*) FROM list_item_imported')" = "$((imp0 + 36))" ] && ok 'rerun adds 0' || bad 'rerun added rows'

# 4. nothing else changed.
fp "$maxjob" >"$TMP/after.txt"
cmp -s "$TMP/before.txt" "$TMP/after.txt" && ok 'old jobs and list_item unchanged' || bad 'old rows changed'
[ "$(q 'SELECT count(*) FROM list_item')" = "$li0" ] && ok "list_item still $li0 rows" || bad 'list_item count'
[ "$(q 'PRAGMA integrity_check')" = ok ] && ok 'integrity_check ok' || bad 'integrity'

# 5. every new title is 3 to 7 words.
n=$(python3 -I -c 'import sqlite3,sys; print(sum(1 for (t,) in sqlite3.connect(sys.argv[1]).execute("SELECT title FROM jobs WHERE job_id > ?", (int(sys.argv[2]),)) if not 3 <= len(t.split()) <= 7))' "$TMP/staff.db" "$maxjob")
[ "$n" = 0 ] && ok 'titles are 3 to 7 words' || bad "$n bad titles"

# 6. a bad state refuses and writes nothing: reopen no item, mark one done in the copy.
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM list_item_imported WHERE id=?",("2",)); c.execute("UPDATE list_item SET done=1 WHERE id=?",("2",)); c.commit()' "$TMP/staff.db"
if python3 -I "$IMP" >/dev/null 2>&1; then bad 'a done item was accepted'; else ok 'a done item is refused'; fi
[ "$(q 'SELECT count(*) FROM jobs')" = "$((jobs0 + 36))" ] && ok 'refusal wrote nothing' || bad 'refusal wrote rows'

# real db untouched: its path never appears in this test.
[ "$fail" = 0 ] && printf 'ALL PASS\n' || { printf 'FAILED\n'; exit 1; }
