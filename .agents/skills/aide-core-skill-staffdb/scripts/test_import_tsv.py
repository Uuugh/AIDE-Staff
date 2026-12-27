#!/usr/bin/env python3
"""Test of import_tsv.py on a scratch AIDE_STATE_DIR (the real staff.db is never opened).
Run: python3 -I test_import_tsv.py. Exit 0 pass, 1 fail."""
import os
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, 'import_tsv.py')
REQ = os.path.join(HERE, '..', '..', 'aide-requirements', 'requirements.tsv')
failed = []


# Print one result line and remember a failure.
def check(label, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + label + ('' if ok else ': %s' % (detail,)))
    if not ok:
        failed.append(label)


# Lines of a file split on tabs, header first.
def rows_of(path):
    with open(path, encoding='utf-8', newline='') as f:
        t = f.read().split('\n')
    return [x.split('\t') for x in t if x != '']


with tempfile.TemporaryDirectory() as tmp:
    state = os.path.join(tmp, 'state')
    os.makedirs(state)
    with open(os.path.join(state, 'decisions.tsv'), 'w', encoding='utf-8', newline='') as f:
        f.write('id\tagent\tdate\tstatus\ttitle\ttags\tdecision\twhy\n'
                'D1\taide-a\t2026-01-01\tsuperseded by D2\tT\\tx\ta, b\tline1\\nline2\\\\\tbecause\n'
                'D2\taide-a\t2026-01-02\tactive\tU\t\td\tw\n')
    with open(os.path.join(state, 'sandbox-calls.tsv'), 'w', encoding='utf-8', newline='') as f:
        f.write('2026-01-01\tgemini-x\t4\n2026-01-01\tgemini-y\t7\n')
    env = dict(os.environ, AIDE_STATE_DIR=state, AIDE_REQUIREMENTS_FILE=os.path.join(tmp, 'req.tsv'))
    env.pop('AIDE_DECISIONS_FILE', None)
    with open(REQ, encoding='utf-8', newline='') as a, open(env['AIDE_REQUIREMENTS_FILE'], 'w', encoding='utf-8', newline='') as b:
        b.write(a.read())
    files = {'decisions': os.path.join(state, 'decisions.tsv'), 'requirements': env['AIDE_REQUIREMENTS_FILE'],
             'sandbox_calls': os.path.join(state, 'sandbox-calls.tsv')}
    before = {k: open(v, 'rb').read() for k, v in files.items()}

    db = os.path.join(state, 'staff.db')
    c = sqlite3.connect(db)
    c.execute('CREATE TABLE keep(x TEXT)')
    c.execute("INSERT INTO keep VALUES ('stay')")
    c.execute('CREATE TABLE decisions(old INT)')   # an old table of another shape is replaced
    c.commit()
    c.close()

    p = subprocess.run([sys.executable, '-I', SCRIPT], env=env, capture_output=True, text=True)
    first = p.stdout
    check('first run exits 0', p.returncode == 0, p.stderr)

    # State of the three tables: columns and rows.
    def dump():
        c = sqlite3.connect(db)
        out = {}
        for t in files:
            cols = [(r[1], r[2]) for r in c.execute('PRAGMA table_info(%s)' % t)]
            out[t] = (cols, c.execute('SELECT * FROM %s ORDER BY rowid' % t).fetchall())
        out['keep'] = c.execute('SELECT * FROM keep').fetchall()
        out['tables'] = sorted(r[0] for r in c.execute("SELECT name FROM sqlite_master"))
        c.close()
        return out
    one = dump()
    for t, path in files.items():
        r = rows_of(path)
        header, body = (r[0], r[1:]) if t != 'sandbox_calls' else (['day', 'model', 'requests'], r)
        cols, rows = one[t]
        check('%s: columns equal the header, all TEXT' % t, cols == [(h, 'TEXT') for h in header], cols)
        check('%s: rows equal the file text' % t, [list(x) for x in rows] == body)
        check('%s: count printed' % t, '%s: %d rows' % (t, len(body)) in first, first)
    check('requirements has the real row count', len(one['requirements'][1]) > 200)
    check('other tables stay', one['keep'] == [('stay',)] and 'keep' in one['tables'])
    check('no view, index or extra table', one['tables'] == sorted(['decisions', 'keep', 'requirements', 'sandbox_calls']), one['tables'])

    p = subprocess.run([sys.executable, '-I', SCRIPT], env=env, capture_output=True, text=True)
    check('second run: same output and same data', p.returncode == 0 and p.stdout == first and dump() == one, p.stderr)
    check('the TSV files are unchanged', all(open(v, 'rb').read() == before[k] for k, v in files.items())
          and sorted(os.listdir(state)) == ['decisions.tsv', 'sandbox-calls.tsv', 'staff.db'])

    # A malformed row changes nothing.
    with open(files['decisions'], 'a', encoding='utf-8') as f:
        f.write('D3\tshort\n')
    p = subprocess.run([sys.executable, '-I', SCRIPT], env=env, capture_output=True, text=True)
    check('a malformed row exits 1 and changes nothing', p.returncode == 1 and 'row 3' in p.stderr and dump() == one, p.stderr)
    # A missing sandbox file gives an empty table.
    os.unlink(files['sandbox_calls'])
    with open(files['decisions'], 'w', encoding='utf-8', newline='') as f:
        f.write('id\tagent\tdate\tstatus\ttitle\ttags\tdecision\twhy\n')
    p = subprocess.run([sys.executable, '-I', SCRIPT], env=env, capture_output=True, text=True)
    check('no sandbox file: empty table', p.returncode == 0 and 'sandbox_calls: 0 rows' in p.stdout and 'decisions: 0 rows' in p.stdout, p.stdout + p.stderr)
    p = subprocess.run([sys.executable, '-I', SCRIPT, 'x'], env=env, capture_output=True, text=True)
    check('an argument is a usage error', p.returncode == 2)

print('FAILED: %s' % ', '.join(failed) if failed else 'passed')
sys.exit(1 if failed else 0)
