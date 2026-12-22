#!/usr/bin/env python3
"""staff.db: the one place that reads, writes and edits tasks. Only valid changes.

usage: staffdb.py read [TASK]
       staffdb.py edit TASK title|type|difficulty VALUE
       staffdb.py clear TASK | unclear TASK     (dashboard view only)
Exit: 0 ok, 1 refused or store error, 2 usage error.
"""
import contextlib
import datetime
import json
import os
import re
import sqlite3
import sys
import time

ID_OK = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$')
# Columns added to the task table. The old tools name their columns, so they keep working.
TASK_COLUMNS = (('type', 'TEXT'), ('difficulty', 'INTEGER'), ('model', 'TEXT'), ('parent', 'TEXT'),
                ('phase', 'TEXT'))   # open, validating, closed; state stays open or filed
# task and history must stay as the old tools create them: one database, both readers.
HISTORY_LEVELS = ('debug', 'info', 'warning', 'error', 'critical')
SCHEMA = (
    """CREATE TABLE IF NOT EXISTS task (id TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '',
       agent TEXT NOT NULL, created TEXT NOT NULL,
       state TEXT NOT NULL DEFAULT 'open' CHECK (state IN ('open', 'filed')),
       flow TEXT NOT NULL DEFAULT '', source TEXT NOT NULL DEFAULT '', sha TEXT NOT NULL DEFAULT '')""",
    """CREATE TABLE IF NOT EXISTS history (id INTEGER PRIMARY KEY AUTOINCREMENT,
       task_id TEXT NOT NULL REFERENCES task(id), ts TEXT NOT NULL, actor TEXT NOT NULL,
       event TEXT NOT NULL, text TEXT NOT NULL DEFAULT '',
       level TEXT NOT NULL DEFAULT 'info' CHECK (level IN ('debug','info','warning','error','critical')))""",
    """CREATE TRIGGER IF NOT EXISTS history_no_update BEFORE UPDATE ON history
       BEGIN SELECT RAISE(ABORT, 'history is append only'); END""",
    """CREATE TRIGGER IF NOT EXISTS history_no_delete BEFORE DELETE ON history
       BEGIN SELECT RAISE(ABORT, 'history is append only'); END""",
    """CREATE TABLE IF NOT EXISTS subtask (task_id TEXT NOT NULL, pos INTEGER NOT NULL, body TEXT NOT NULL,
       gate INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL DEFAULT 'open', note TEXT NOT NULL DEFAULT '',
       evidence TEXT NOT NULL DEFAULT '', reason TEXT NOT NULL DEFAULT '', PRIMARY KEY (task_id, pos))""",
    """CREATE TABLE IF NOT EXISTS dashboard (task_id TEXT PRIMARY KEY, cleared INTEGER NOT NULL DEFAULT 0)""",
    """CREATE TABLE IF NOT EXISTS run (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id TEXT NOT NULL,
       pos INTEGER NOT NULL, model TEXT NOT NULL DEFAULT '', started TEXT NOT NULL, ended TEXT,
       pct_start REAL, pct_end REAL, session TEXT, tok_start TEXT, tok_end TEXT)""",
    """CREATE TABLE IF NOT EXISTS score (task_id TEXT PRIMARY KEY, model TEXT NOT NULL,
       quality INTEGER NOT NULL, at TEXT NOT NULL)""",
    """CREATE TABLE IF NOT EXISTS quota (provider TEXT NOT NULL, win TEXT NOT NULL, pct_left REAL NOT NULL,
       resets_at TEXT NOT NULL DEFAULT '', read_at TEXT NOT NULL, PRIMARY KEY (provider, win))""",
    # Refusal rows may have no task. history.task_id has a FK, so they go here (old table not altered).
    """CREATE TABLE IF NOT EXISTS log (id INTEGER PRIMARY KEY AUTOINCREMENT,
       task_id TEXT NOT NULL DEFAULT '', ts TEXT NOT NULL, actor TEXT NOT NULL,
       event TEXT NOT NULL, text TEXT NOT NULL DEFAULT '',
       level TEXT NOT NULL DEFAULT 'info' CHECK (level IN ('debug','info','warning','error','critical')))""",
    """CREATE TRIGGER IF NOT EXISTS log_no_update BEFORE UPDATE ON log
       BEGIN SELECT RAISE(ABORT, 'log is append only'); END""",
    """CREATE TRIGGER IF NOT EXISTS log_no_delete BEFORE DELETE ON log
       BEGIN SELECT RAISE(ABORT, 'log is append only'); END""",
    """CREATE VIEW IF NOT EXISTS history_all AS
       SELECT id, task_id, ts, actor, event, text, level, 'history' AS source FROM history
       UNION ALL
       SELECT id, task_id, ts, actor, event, text, level, 'log' AS source FROM log""",
)


class Refuse(Exception):
    pass


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def db_path():
    base = os.environ.get('AIDE_STATE_DIR') or os.path.join(os.path.expanduser('~'), '.local', 'state', 'aide')
    return os.path.join(base, 'staff.db')


def _ready(c):
    for sql in SCHEMA:
        c.execute(sql)
    have = {r['name'] for r in c.execute('PRAGMA table_info(task)')}
    for name, kind in TASK_COLUMNS:
        if name not in have:
            c.execute('ALTER TABLE task ADD COLUMN %s %s' % (name, kind))
    have_h = {r['name'] for r in c.execute('PRAGMA table_info(history)')}
    if 'level' not in have_h:
        c.execute("ALTER TABLE history ADD COLUMN level TEXT NOT NULL DEFAULT 'info' "
                  "CHECK (level IN ('debug','info','warning','error','critical'))")


@contextlib.contextmanager
def transaction():
    """One write transaction: all of it lands, or none of it."""
    os.makedirs(os.path.dirname(db_path()), exist_ok=True)
    c = sqlite3.connect(db_path(), timeout=30, isolation_level=None)
    c.row_factory = sqlite3.Row
    try:
        c.execute('BEGIN IMMEDIATE')
        try:
            _ready(c)
            yield c
            c.execute('COMMIT')
        except BaseException:
            c.execute('ROLLBACK')
            raise
    finally:
        c.close()


TOKENS = ('input', 'output', 'reasoning', 'cache_read', 'cache_write')


def session():
    """The OpenCode session that runs this command; empty for a person in a terminal."""
    s = os.environ.get('OPENCODE_SESSION_ID', '')
    return s if ID_OK.match(s) else ''


def opencode_db():
    return os.environ.get('AIDE_OPENCODE_DB') or os.path.join(
        os.environ.get('XDG_DATA_HOME') or os.path.join(os.path.expanduser('~'), '.local', 'share'),
        'opencode', 'opencode.db')


def token_count():
    """This session's token totals so far, as JSON, from OpenCode's database (read only). None if unknown."""
    path = opencode_db()
    if not session() or not os.path.isfile(path):
        return None
    try:
        c = sqlite3.connect('file:%s?mode=ro' % path, uri=True, timeout=5)
        try:
            row = c.execute('SELECT %s FROM session_v2 WHERE id = ?' % ', '.join('tokens_' + k for k in TOKENS),
                            (session(),)).fetchone()
        finally:
            c.close()
    except sqlite3.Error:
        return None   # tracking never blocks the work
    return json.dumps(dict(zip(TOKENS, row))) if row else None


STALL_MINUTES = 10


def last_activity(sid):
    """Time of the session's newest message in OpenCode's database, in epoch seconds, or None."""
    path = opencode_db()
    if not sid or not os.path.isfile(path):
        return None
    try:
        c = sqlite3.connect('file:%s?mode=ro' % path, uri=True, timeout=5)
        try:
            row = c.execute('SELECT MAX(time_updated) FROM session_message WHERE session_id = ?', (sid,)).fetchone()
        finally:
            c.close()
    except sqlite3.Error:
        return None
    return row[0] / 1000 if row and row[0] else None


def stalled(c, task):
    """(subtask, idle minutes) of each open run with no activity for STALL_MINUTES."""
    out = []
    for r in c.execute('SELECT pos, started, session FROM run WHERE task_id = ? AND ended IS NULL', (task,)):
        start = datetime.datetime.strptime(r['started'], '%Y-%m-%dT%H:%M:%SZ')
        start = start.replace(tzinfo=datetime.timezone.utc).timestamp()
        mins = int((time.time() - max(start, last_activity(r['session']) or 0)) // 60)
        if mins >= STALL_MINUTES:
            out.append((r['pos'], mins))
    return out


def not_the_worker(c, task):
    """Refuse a gate, score or close from a session that did subtasks of this task or of its validation."""
    base = task.split('.')[0]
    if session() and c.execute('SELECT 1 FROM run WHERE session = ? AND task_id IN (?, ?)',
                               (session(), base, base + '.validate')).fetchone():
        raise Refuse('this session worked on %s; only the assistant may gate, score or close it' % base)


def tokens_used(c, task):
    """(totals, runs counted, runs) for a task. A run without both readings is not counted."""
    total, counted, runs = dict.fromkeys(TOKENS, 0), 0, 0
    for r in c.execute('SELECT tok_start, tok_end FROM run WHERE task_id = ?', (task,)):
        runs += 1
        if r['tok_start'] and r['tok_end']:
            a, b = json.loads(r['tok_start']), json.loads(r['tok_end'])
            counted += 1
            for k in TOKENS:
                total[k] += max(b[k] - a[k], 0)
    return total, counted, runs


def tokens_line(c, task):
    total, counted, runs = tokens_used(c, task)
    return 'tokens (%d of %d runs): %s' % (counted, runs, ' '.join('%s=%d' % (k, total[k]) for k in TOKENS))


def check_id(task):
    if not ID_OK.match(task or ''):
        raise Refuse('bad task id: %r' % task)
    return task


def check_difficulty(text):
    if str(text) not in ('0', '1', '2', '3', '4', '5'):
        raise Refuse('difficulty must be 0 to 5, got %r' % text)
    return int(text)


def check_word(text, name):
    if not re.match(r'^[A-Za-z0-9._/#:-]{1,80}$', text or ''):
        raise Refuse('bad %s: %r' % (name, text))
    return text


def line(text, limit=4000):
    """One stored line: no control characters, bounded."""
    return re.sub(r'[\x00-\x1f\x7f]+', ' ', text or '').strip()[:limit]


def log(c, task, actor, event, text='', level='info'):
    if level not in HISTORY_LEVELS:
        raise Refuse('bad log level: %r' % level)
    t = task or ''
    exists = t and c.execute('SELECT 1 FROM task WHERE id = ?', (t,)).fetchone()
    if exists:
        c.execute('INSERT INTO history (task_id, ts, actor, event, text, level) VALUES (?, ?, ?, ?, ?, ?)',
                  (t, now(), actor, event, text, level))
    else:
        # no task row (or empty): history.task_id has FK, so store in log table with empty id.
        c.execute('INSERT INTO log (task_id, ts, actor, event, text, level) VALUES (?, ?, ?, ?, ?, ?)',
                  ('', now(), actor, event, line(text, 500), level))


def task_row(c, task):
    row = c.execute('SELECT * FROM task WHERE id = ?', (check_id(task),)).fetchone()
    if row is None:
        raise Refuse('no such task: %s' % task)
    return row


def subtasks(c, task):
    return c.execute('SELECT * FROM subtask WHERE task_id = ? ORDER BY pos', (task,)).fetchall()


def create(c, task, title, agent, steps, type_, difficulty, model, parent=None):
    """The task, its subtasks and its dashboard row. steps: [(body, gate)]."""
    check_id(task)
    if not steps:
        raise Refuse('a task needs at least one subtask')
    if c.execute('SELECT 1 FROM task WHERE id = ?', (task,)).fetchone():
        raise Refuse('task exists: %s' % task)
    c.execute("INSERT INTO task (id, title, agent, created, flow, type, difficulty, model, parent, phase) "
              "VALUES (?, ?, ?, ?, 'task', ?, ?, ?, ?, 'open')",
              (task, line(title, 200), check_word(agent, 'agent'), now(), check_word(type_, 'type'),
               check_difficulty(difficulty), check_word(model, 'model'), parent))
    for pos, (body, gate) in enumerate(steps, 1):
        if not line(body):
            raise Refuse('subtask %d is empty' % pos)
        c.execute('INSERT INTO subtask (task_id, pos, body, gate) VALUES (?, ?, ?, ?)',
                  (task, pos, line(body), 1 if gate else 0))
    c.execute('INSERT INTO dashboard (task_id) VALUES (?)', (task,))
    log(c, task, 'assistant', 'create', agent, 'info')


def describe(c, task=None):
    if task:
        rows = [task_row(c, task)]
    else:
        rows = c.execute("SELECT * FROM task WHERE flow = 'task' AND phase != 'closed' ORDER BY id").fetchall()
    out = []
    for t in rows:
        out.append('%s [%s] %s type=%s difficulty=%s model=%s %s' % (
            t['id'], t['phase'] or t['state'], t['agent'], t['type'], t['difficulty'], t['model'], t['title']))
        for s in subtasks(c, t['id']):
            out.append('  %d %s%s %s' % (s['pos'], s['state'], ' [gate]' if s['gate'] else '', s['body']))
        out.append('  ' + tokens_line(c, t['id']))
        for pos, mins in stalled(c, t['id']):
            out.append('  STALLED? subtask %d: no activity for %d minutes; stop it: subtask_gate %s fail --pos %d --cause work --reason stalled'
                       % (pos, mins, t['id'], pos))
            seen = c.execute("SELECT 1 FROM history WHERE task_id = ? AND event = 'stalled' AND text = ?",
                             (t['id'], str(pos))).fetchone()
            if not seen:
                log(c, t['id'], 'staff.db', 'stalled', str(pos), 'warning')
    return out


def edit(c, task, field, value):
    task_row(c, task)
    if field == 'difficulty':
        value = check_difficulty(value)
    elif field == 'type':
        value = check_word(value, 'type')
    elif field == 'title':
        value = line(value, 200)
    else:
        raise Refuse('only title, type and difficulty can be edited')
    c.execute('UPDATE task SET %s = ? WHERE id = ?' % field, (value, task))
    log(c, task, 'assistant', 'edit', '%s=%s' % (field, value), 'warning')


def warn_after_refusal(task, actor, event, text, level='warning'):
    """Write a refusal row after a rolled-back transaction, on a second connection.

    A refused command rolls back. This writes the warning on a new connection.
    """
    t = task if (ID_OK.match(task or '') and not task.endswith('#checks')) else ''
    try:
        os.makedirs(os.path.dirname(db_path()), exist_ok=True)
        c = sqlite3.connect(db_path(), timeout=30, isolation_level=None)
        c.row_factory = sqlite3.Row
        try:
            c.execute('BEGIN IMMEDIATE')
            try:
                _ready(c)
                log(c, t, actor, event, line(text, 500), level)
                c.execute('COMMIT')
            except BaseException:
                c.execute('ROLLBACK')
                raise
        finally:
            c.close()
    except Exception:
        pass   # logging must never hide the original refusal


def run_cli(main):
    """Shared exit rules of the three tools."""
    try:
        sys.exit(main(sys.argv[1:]) or 0)
    except Refuse as e:
        task = sys.argv[2] if len(sys.argv) > 2 and ID_OK.match(sys.argv[2]) else ''
        actor = session() or 'user'
        event = sys.argv[1] if len(sys.argv) > 1 else 'refused'
        msg = str(e)
        is_worker = 'not_the_worker' in msg or msg.startswith('this session worked on')
        if is_worker:
            level = 'critical'
        elif 'validation' in msg.lower() or 'fail' in msg.lower():
            level = 'error'
        else:
            level = 'warning'
        warn_after_refusal(task, actor, event, msg, level)
        sys.stderr.write('refused: %s\n' % e)
        sys.exit(1)
    except (sqlite3.Error, OSError) as e:
        task = sys.argv[2] if len(sys.argv) > 2 and ID_OK.match(sys.argv[2]) else ''
        actor = session() or 'user'
        event = sys.argv[1] if len(sys.argv) > 1 else 'error'
        warn_after_refusal(task, actor, event, str(e), 'error')
        sys.stderr.write('store error: %s\n' % e)
        sys.exit(1)


def main(a):
    if a[:1] == ['read'] and len(a) <= 2:
        with transaction() as c:
            out = describe(c, a[1] if len(a) == 2 else None)
        print('\n'.join(out) if out else 'no open tasks')
    elif a[:1] == ['edit'] and len(a) == 4:
        with transaction() as c:
            not_the_worker(c, a[1])
            edit(c, a[1], a[2], a[3])
    elif a[:1] in (['clear'], ['unclear']) and len(a) == 2:
        with transaction() as c:
            task_row(c, a[1])
            not_the_worker(c, a[1])
            c.execute('INSERT OR REPLACE INTO dashboard (task_id, cleared) VALUES (?, ?)',
                      (a[1], int(a[0] == 'clear')))
    else:
        sys.stderr.write(__doc__)
        return 2


if __name__ == '__main__':
    run_cli(main)
