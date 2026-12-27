#!/usr/bin/env python3
"""Migration test: an old staff.db (no tasks table, no jobs.task_id) gets both, once.
Existing rows keep task_id NULL, and a second run changes nothing.
Run: python3 -I test_task_migration.py [COPY_OF_REAL_DB]. It only ever writes copies."""
import os
import shutil
import sqlite3
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staffdb_v2 as s


def old_db(path):
    """Build a database as it was before tasks: the old jobs table, with one job."""
    c = sqlite3.connect(path)
    for sql in s.SCHEMA:
        if 'TABLE IF NOT EXISTS tasks' in sql:
            continue
        c.execute(sql.replace(',\n       task_id INTEGER REFERENCES tasks(task_id)', ''))
    c.execute("INSERT INTO jobs (title) VALUES ('old job')")
    c.commit()
    return c


def snapshot(c):
    """Whole schema text plus all jobs, to compare before and after."""
    return (c.execute('SELECT sql FROM sqlite_master ORDER BY name').fetchall(),
            c.execute('SELECT * FROM jobs ORDER BY job_id').fetchall())


def migrate(path):
    """Run the real _ready() on a file, as every write does."""
    c = sqlite3.connect(path, isolation_level=None)
    c.row_factory = sqlite3.Row
    s._ready(c)
    return c


def check(cond, msg, bad):
    print(('ok   ' if cond else 'FAIL ') + msg)
    if not cond:
        bad.append(msg)


def main():
    bad = []
    if len(sys.argv) > 1 and not os.path.isfile(sys.argv[1]):   # bad input: say so, do not crash
        print('not a file: %s' % sys.argv[1])
        return 2
    d = tempfile.mkdtemp()
    try:
        p = os.path.join(d, 'old.db')
        old_db(p).close()
        before = [r[1] for r in sqlite3.connect(p).execute('PRAGMA table_info(jobs)')]
        check('task_id' not in before, 'old db has no jobs.task_id', bad)
        c = migrate(p)
        cols = [r[1] for r in c.execute('PRAGMA table_info(jobs)')]
        check('task_id' in cols, 'jobs.task_id added', bad)
        check(c.execute("SELECT 1 FROM sqlite_master WHERE name='tasks'").fetchone() is not None, 'tasks table exists', bad)
        check(c.execute('SELECT task_id FROM jobs').fetchone()[0] is None, 'existing row keeps task_id NULL', bad)
        snap = snapshot(c)
        c.close()
        c = migrate(p)
        check(snapshot(c) == snap, 'second run changes nothing', bad)
        t = s.create_task(c, 'Task ids', 'task/task-ids')
        check(s.get_task(c, t)['title'] == 'Task ids' and s.get_task(c, t)['status'] == 'open', 'create_task and get_task', bad)
        check(s.get_task(c, 9999) is None, 'get_task of a missing id is None', bad)
        j = s.create(c, 'j', 'x', 'none', [('step', False)], [], 'code', 1, 'm', task_id=t)
        check(c.execute('SELECT task_id FROM jobs WHERE job_id=?', (j,)).fetchone()[0] == t, 'create(task_id=) stores it', bad)
        try:
            s.create(c, 'j', 'x', 'none', [('step', False)], [], 'code', 1, 'm', task_id=9999)
            check(False, 'create refuses an unknown task_id', bad)
        except s.Refuse:
            check(True, 'create refuses an unknown task_id', bad)
        try:
            s.create_task(c, '  ')
            check(False, 'create_task refuses an empty title', bad)
        except s.Refuse:
            check(True, 'create_task refuses an empty title', bad)
        c.close()
        if len(sys.argv) > 1:   # a copy of the real database
            q = os.path.join(d, 'real-copy.db')
            shutil.copy(sys.argv[1], q)
            n = sqlite3.connect(q).execute('SELECT COUNT(*) FROM jobs').fetchone()[0]
            c = migrate(q)
            nulls = c.execute('SELECT COUNT(*) FROM jobs WHERE task_id IS NULL').fetchone()[0]
            check(nulls == n, 'real-db copy: %d jobs, all task_id NULL' % n, bad)
            snap = snapshot(c)
            c.close()
            check(snapshot(migrate(q)) == snap, 'real-db copy: second run changes nothing', bad)
    finally:
        shutil.rmtree(d, ignore_errors=True)
    print('FAILED' if bad else 'passed')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
