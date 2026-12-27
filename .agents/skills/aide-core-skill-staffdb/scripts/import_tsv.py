#!/usr/bin/env python3
"""Import decisions.tsv, requirements.tsv and sandbox-calls.tsv into staff.db as three tables (Job 81).

usage: import_tsv.py
Tables: decisions, requirements, sandbox_calls. Columns: the names and order of the header row of the file;
sandbox-calls.tsv has no header, so its columns are day, model, requests. Every value is TEXT, exactly as in the
file (escapes such as \\t stay as they are). The three tables are dropped and made again in one transaction,
so a second run gives the same result. No other table changes. No TSV file is changed, renamed or deleted.
Files, as the other scripts find them: the state folder AIDE_STATE_DIR (default ~/.local/state/aide) holds
decisions.tsv, sandbox-calls.tsv and staff.db; requirements.tsv is in the skill aide-requirements
(AIDE_REQUIREMENTS_FILE and AIDE_DECISIONS_FILE name other files, for tests).
Exit: 0 ok, 1 a file is missing or a row is malformed (nothing is changed), 2 usage error.
"""
import os
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OFFICE = os.path.abspath(os.path.join(HERE, '..', '..', '..', '..'))


# Where the state folder is: AIDE_STATE_DIR, else the default under HOME (as paths.sh does).
def state_dir():
    return os.environ.get('AIDE_STATE_DIR') or os.path.join(os.path.expanduser('~'), '.local', 'state', 'aide')


# Where decisions.tsv is, with the same order as paths.sh: the variable, the state folder, then the old place.
def decisions_path():
    p = os.environ.get('AIDE_DECISIONS_FILE')
    if p:
        return p
    new = os.path.join(state_dir(), 'decisions.tsv')
    old = os.path.join(OFFICE, '.agents', 'agents', 'decisions.tsv')
    if os.path.isfile(new) or (os.path.isdir(state_dir()) and not os.path.isfile(old)):
        return new
    return old


# Where requirements.tsv is, as requirements.sh does.
def requirements_path():
    return os.environ.get('AIDE_REQUIREMENTS_FILE') or os.path.join(HERE, '..', '..', 'aide-requirements', 'requirements.tsv')


# The rows of a TSV file as lists of strings, with the header first (or None when the file has no header).
def read_rows(path, header):
    with open(path, encoding='utf-8', newline='') as f:
        lines = f.read().split('\n')
    if lines and lines[-1] == '':
        lines.pop()
    rows = [x.split('\t') for x in lines]
    if header:
        return rows[0], rows[1:]
    return None, rows


# Quote an SQL name, so a header cell can never be read as SQL.
def q(name):
    return '"%s"' % name.replace('"', '""')


# Drop and make one table, then load every row of the file; return the number of rows.
def load(c, table, cols, rows, path):
    for i, r in enumerate(rows):
        if len(r) != len(cols):
            raise ValueError('%s: row %d has %d fields, the header has %d' % (path, i + 1, len(r), len(cols)))
    c.execute('DROP TABLE IF EXISTS %s' % q(table))
    c.execute('CREATE TABLE %s (%s)' % (q(table), ', '.join('%s TEXT' % q(x) for x in cols)))
    c.executemany('INSERT INTO %s VALUES (%s)' % (q(table), ', '.join('?' * len(cols))), rows)
    return len(rows)


# Read the three files first, then change the database in one transaction.
def main(argv):
    if len(argv) > 1:
        print(__doc__, file=sys.stderr)
        return 2
    jobs = []
    try:
        for table, path, header in (('decisions', decisions_path(), True), ('requirements', requirements_path(), True),
                                    ('sandbox_calls', os.path.join(state_dir(), 'sandbox-calls.tsv'), False)):
            if not os.path.isfile(path):
                if table == 'sandbox_calls':   # the file exists only after a sandbox run
                    jobs.append((table, ['day', 'model', 'requests'], [], path))
                    continue
                raise FileNotFoundError('missing %s' % path)
            cols, rows = read_rows(path, header)
            jobs.append((table, cols or ['day', 'model', 'requests'], rows, path))
        os.makedirs(state_dir(), exist_ok=True)
        c = sqlite3.connect(os.path.join(state_dir(), 'staff.db'), timeout=30, isolation_level=None)
    except (OSError, ValueError) as e:
        print('import_tsv.py: %s' % e, file=sys.stderr)
        return 1
    counts = []
    try:
        c.execute('BEGIN IMMEDIATE')
        try:
            for table, cols, rows, path in jobs:
                counts.append((table, load(c, table, cols, rows, path)))
            c.execute('COMMIT')
        except BaseException:
            c.execute('ROLLBACK')
            raise
    except (ValueError, sqlite3.Error) as e:
        print('import_tsv.py: %s' % e, file=sys.stderr)
        return 1
    finally:
        c.close()
    for table, n in counts:
        print('%s: %d rows' % (table, n))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
