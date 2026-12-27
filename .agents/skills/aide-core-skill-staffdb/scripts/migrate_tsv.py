#!/usr/bin/env python3
"""Load decisions.tsv, requirements.tsv and sandbox-calls.tsv into a staff.db (Job 81).

usage: migrate_tsv.py --db PATH [--decisions F] [--requirements F] [--sandbox F] [--apply]
Without --apply the real staff.db (the one in AIDE_STATE_DIR) is refused: test on a copy first.
Running it again changes nothing (rows are matched by number). With --apply the three files are
renamed to NAME.migrated afterwards and stay as the backup until the user deletes them.
Exit: 0 ok, 1 refused or mismatch, 2 usage error.
"""
import argparse
import os
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staffdb_v2 as staffdb  # noqa: E402
import tsvdb  # noqa: E402


def unesc(s):
    """The decision log stores backslash, tab, newline and CR as \\\\, \\t, \\n, \\r."""
    out, i = [], 0
    while i < len(s):
        ch = s[i]
        if ch == '\\' and i < len(s) - 1:
            i += 1
            out.append({'n': '\n', 't': '\t', 'r': '\r'}.get(s[i], s[i]))
        else:
            out.append(ch)
        i += 1
    return ''.join(out)


# Load decisions.tsv into the table, unescaping the text.
def load_decisions(c, path):
    n = 0
    with open(path, encoding='utf-8', newline='') as f:
        lines = f.read().split('\n')
    for i, line in enumerate(lines[1:], 2):
        if line == '':
            continue
        p = line.split('\t')
        if len(p) != 8 or not p[0].startswith('D'):
            print('migrate_tsv: skipping malformed decision row %d' % i, file=sys.stderr)
            continue
        status, sup = 'active', None
        if p[3] != 'active':
            status, sup = 'superseded', int(p[3].rsplit('D', 1)[1])
        c.execute('INSERT OR REPLACE INTO decisions(decision_id, agent, date, status, superseded_by, title, tags, decision, why) '
                  'VALUES (?,?,?,?,?,?,?,?,?)', (int(p[0][1:]), p[1], p[2], status, sup, unesc(p[4]), unesc(p[5]), unesc(p[6]), unesc(p[7])))
        n += 1
    return n


# Load requirements.tsv after it passes the file check.
def load_requirements(c, path):
    header, rows = tsvdb.parse_file(path)
    bad = tsvdb.problems_of(header, rows, None)
    if bad:
        raise SystemExit('migrate_tsv: %s has problems:\n%s' % (path, '\n'.join(bad)))
    tsvdb.import_rows(c, rows, reset=False)
    return len(rows)


# Load sandbox-calls.tsv; a row that is already there is skipped.
def load_sandbox(c, path):
    n = 0
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f.read().splitlines():
            p = line.split('\t')
            if len(p) != 3 or not p[2].isdigit():
                continue
            if c.execute('SELECT 1 FROM sandbox_calls WHERE day=? AND model=? AND requests=? AND at=?', (p[0], p[1], int(p[2]), 'migrated')).fetchone():
                continue
            c.execute('INSERT INTO sandbox_calls(day, model, requests, at) VALUES (?,?,?,?)', (p[0], p[1], int(p[2]), 'migrated'))
            n += 1
    return n


# Read the options, load the three files in one transaction, then keep the backups with --apply.
def main():
    state = os.path.dirname(staffdb.db_path())
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--db', required=True)
    ap.add_argument('--decisions', default=os.path.join(state, 'decisions.tsv'))
    ap.add_argument('--requirements', default=tsvdb.export_path())
    ap.add_argument('--sandbox', default=os.path.join(state, 'sandbox-calls.tsv'))
    ap.add_argument('--apply', action='store_true')
    a = ap.parse_args()
    if os.path.realpath(a.db) == os.path.realpath(staffdb.db_path()) and not a.apply:
        print('migrate_tsv: %s is the real staff.db; run on a copy, or use --apply' % a.db, file=sys.stderr)
        return 1
    if not os.path.isfile(a.db):
        print('migrate_tsv: no such database: %s' % a.db, file=sys.stderr)
        return 1
    c = sqlite3.connect(a.db, timeout=30, isolation_level=None)
    c.row_factory = sqlite3.Row
    done = []
    c.execute('BEGIN IMMEDIATE')
    try:
        for sql in staffdb.SCHEMA:
            c.execute(sql)
        for name, path, fn in (('decisions', a.decisions, load_decisions), ('requirements', a.requirements, load_requirements),
                               ('sandbox_calls', a.sandbox, load_sandbox)):
            if os.path.isfile(path):
                print('%s: %d rows read from %s' % (name, fn(c, path), path))
                done.append(path)
            else:
                print('%s: no file %s, skipped' % (name, path))
        c.execute('COMMIT')
    except BaseException:
        c.execute('ROLLBACK')
        raise
    finally:
        c.close()
    if a.apply:
        for path in done:
            if path == a.requirements:
                continue   # stays in git as the export
            os.replace(path, path + '.migrated')
            print('kept as backup: %s.migrated' % path)
    return 0


if __name__ == '__main__':
    sys.exit(main())
