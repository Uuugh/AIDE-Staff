#!/usr/bin/env python3
"""Tests of tsvdb.py and migrate_tsv.py on a temporary state folder (the real staff.db is never opened).
Run: python3 -I test_tsvdb.py. Exit 0 pass, 1 fail."""
import os
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SKILLS = os.path.join(HERE, '..', '..')
TSVDB = os.path.join(HERE, 'tsvdb.py')
MIGRATE = os.path.join(HERE, 'migrate_tsv.py')
DEC = os.path.join(SKILLS, 'aide-assistant-skill-decisions', 'scripts', 'decisions.sh')
failed = []


def check(label, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + label + ('' if ok else ': %s' % (detail,)))
    if not ok:
        failed.append(label)


def run(env, *cmd):
    p = subprocess.run(cmd, env=env, capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


with tempfile.TemporaryDirectory() as tmp:
    state = os.path.join(tmp, 'state')
    env = dict(os.environ, AIDE_STATE_DIR=state, AIDE_REQUIREMENTS_FILE=os.path.join(tmp, 'req.tsv'))
    env.pop('AIDE_DECISIONS_FILE', None)

    # decisions: add, supersede, show, find, list, escapes in the output
    rc, out, _ = run(env, 'sh', DEC, 'add', '--title', 'First', '--decision', 'Line1\nLine2\twith tab', '--why', 'Because', '--tags', 'a ,b', '--date', '2026-01-02')
    check('add prints D1', (rc, out) == (0, 'D1\n'), (rc, out))
    rc, out, _ = run(env, 'sh', DEC, '--agent', 'aide-manager', 'add', '--title', 'Second', '--decision', 'D', '--why', 'W', '--supersedes', 'D1')
    check('add supersedes D1', (rc, out) == (0, 'D2\n'), (rc, out))
    rc, out, _ = run(env, 'sh', DEC, 'list')
    check('list shows active only', out == 'D2 | aide-manager | active | Second\n', out)
    rc, out, _ = run(env, 'sh', DEC, 'list', '--all')
    check('list --all shows superseded', 'D1 | aide-assistant | superseded by D2 | First\n' in out, out)
    rc, out, _ = run(env, 'sh', DEC, 'show', '1')
    check('show keeps tags, tab and newline', out == '## D1 | 2026-01-02 | First\nAgent: aide-assistant\nStatus: superseded by D2\nTags: a, b\nDecision: Line1\nLine2\twith tab\nWhy: Because\n', out)
    check('find needs every term, any case', run(env, 'sh', DEC, 'find', '--all', 'LINE2', 'because')[1].startswith('## D1'))
    check('find skips superseded without --all', run(env, 'sh', DEC, 'find', 'LINE2')[1] == '')
    check('show of a missing id fails', run(env, 'sh', DEC, 'show', '99')[0] == 1)
    check('supersede of a missing id fails', run(env, 'sh', DEC, 'add', '--title', 't', '--decision', 'd', '--why', 'w', '--supersedes', '7')[0] == 1)
    check('list --agent limits', run(env, 'sh', DEC, '--agent', 'aide-manager', 'list')[1] == 'D2 | aide-manager | active | Second\n')

    # sandbox calls
    check('sandbox-add', run(env, sys.executable, '-I', TSVDB, 'sandbox-add', '2026-01-02', 'gemini-x', '3')[0] == 0)
    sys.path.insert(0, HERE)
    os.environ['AIDE_STATE_DIR'] = state
    import tsvdb
    check('sandbox_calls reads the day', tsvdb.sandbox_calls('2026-01-02') == [('gemini-x', 3)] and tsvdb.sandbox_calls('2026-01-03') == [])

    # job 157's lookup
    with open(env['AIDE_REQUIREMENTS_FILE'], 'w') as f:
        f.write('id\ttext\treason\tapplies_to\tstatus\tretired\tvalidate\nR1\tT\tR\tall\tactive\t\t\nR2\tT2\tR2\tskill\tretired\tD2\tlint/a-b\n')
    check('import', run(env, sys.executable, '-I', TSVDB, 'req-import')[0] == 0)
    import staffdb_v2
    with staffdb_v2.transaction() as c:
        got = tsvdb.get_requirement(c, 'R2')
        none = tsvdb.get_requirement(c, 'R9')
    check('get_requirement', got == dict(id='R2', text='T2', reason='R2', applies_to='skill', status='retired', retired='D2', validate='lint/a-b') and none is None, got)
    # reset drops a rule the file lacks, unless a job validation names it
    with staffdb_v2.transaction() as c:
        c.execute("INSERT INTO requirements(req_id, text, reason, applies_to) VALUES (5, 'x', 'y', 'all')")
        c.execute("INSERT INTO requirements(req_id, text, reason, applies_to) VALUES (6, 'x', 'y', 'all')")
        c.execute("INSERT INTO jobs(job_id, title) VALUES (1, 't')")
        c.execute("INSERT INTO job_validations(job_id, requirement) VALUES (1, 'R6')")
    rc, out, _ = run(env, sys.executable, '-I', TSVDB, 'req-import', '--reset')
    with staffdb_v2.transaction() as c:
        left = [r[0] for r in c.execute('SELECT req_id FROM requirements ORDER BY req_id')]
    check('import --reset keeps a rule that a job validation uses', left == [1, 2, 6] and '1 removed' in out, (left, out))

    # migration: refuses the real db, runs on a copy twice, keeps the backups only with --apply
    d = os.path.join(tmp, 'old')
    os.makedirs(d)
    with open(os.path.join(d, 'decisions.tsv'), 'w') as f:
        f.write('id\tagent\tdate\tstatus\ttitle\ttags\tdecision\twhy\nD1\taide-a\t2026-01-01\tsuperseded by D2\tT\\tx\ta\tl1\\nl2\\\\\tw\nD2\taide-a\t2026-01-02\tactive\tU\t\td\tw\n')
    with open(os.path.join(d, 'sandbox-calls.tsv'), 'w') as f:
        f.write('2026-01-01\tgemini-x\t4\n')
    copy = os.path.join(tmp, 'copy.db')
    sqlite3.connect(copy).close()
    argv = [sys.executable, '-I', MIGRATE, '--db', copy, '--decisions', os.path.join(d, 'decisions.tsv'),
            '--sandbox', os.path.join(d, 'sandbox-calls.tsv'), '--requirements', env['AIDE_REQUIREMENTS_FILE']]
    check('migrate on a copy', run(env, *argv)[0] == 0)
    check('migrate twice', run(env, *argv)[0] == 0)
    c = sqlite3.connect(copy)
    rows = c.execute('SELECT decision_id, status, superseded_by, title, decision FROM decisions ORDER BY 1').fetchall()
    n_s = c.execute('SELECT COUNT(*) FROM sandbox_calls').fetchone()[0]
    c.close()
    check('migrate unescapes and links', rows == [(1, 'superseded', 2, 'T\tx', 'l1\nl2\\'), (2, 'active', None, 'U', 'd')], rows)
    check('migrate twice leaves one sandbox row', n_s == 1, n_s)
    real = os.path.join(state, 'staff.db')
    check('migrate refuses the real staff.db without --apply', run(env, *(argv[:4] + [real] + argv[5:]))[0] == 1)
    check('migrate left the TSV files', os.path.exists(os.path.join(d, 'decisions.tsv')))

print('FAILED: %s' % ', '.join(failed) if failed else 'passed')
sys.exit(1 if failed else 0)
