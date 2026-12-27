#!/usr/bin/env python3
"""staff.db v2: the one place that reads, writes and edits jobs. Only valid changes.

usage: staffdb_v2.py read [JOB_ID]
       staffdb_v2.py edit JOB_ID title|type|difficulty VALUE
       staffdb_v2.py clear JOB_ID | unclear JOB_ID     (dashboard view only)
Exit: 0 ok, 1 refused or store error, 2 usage error.

Schema: jobs (one row per job) -> job_steps (the workflow, one row per attempt) and
job_validations (the validation, one row per requirement) -> verdicts (opinions on a
validation). history is the append-only log. usage_runs/usage_readings/quota_groups/
model_cooldowns/usage_promos are the usage tables (see references/schema-v2.sql).
"""
import contextlib
import datetime
import json
import os
import re
import sqlite3
import sys
import time

HISTORY_LEVELS = ('debug', 'info', 'warning', 'error', 'critical')
JOB_STATUSES = ('backlog', 'waiting', 'running', 'judging', 'waiting_approval', 'done', 'failed', 'closed')
STEP_STATUSES = ('waiting', 'running', 'waiting_approval', 'done', 'rejected')
VALIDATION_STATUSES = ('open', 'passed', 'failed', 'dropped')

SCHEMA = (
    # A task groups jobs: "Task 12: Rename skills". Jobs point to it through jobs.task_id (may be empty).
    """CREATE TABLE IF NOT EXISTS tasks(
       task_id INTEGER PRIMARY KEY, title TEXT NOT NULL, branch TEXT NOT NULL DEFAULT '',
       status TEXT NOT NULL DEFAULT 'open', created TEXT NOT NULL)""",
    """CREATE TABLE IF NOT EXISTS jobs(
       job_id INTEGER PRIMARY KEY, parent_job_id INT REFERENCES jobs(job_id),
       title TEXT NOT NULL DEFAULT '', skill_name TEXT NOT NULL DEFAULT '',
       git_commit_sha TEXT NOT NULL DEFAULT '', type TEXT NOT NULL DEFAULT '',
       difficulty INTEGER NOT NULL DEFAULT 0, agent TEXT NOT NULL DEFAULT '',
       assignment TEXT NOT NULL DEFAULT '',
       status TEXT NOT NULL DEFAULT 'waiting', model TEXT NOT NULL DEFAULT '',
       time_start TEXT NOT NULL DEFAULT '', time_finished TEXT, updated TEXT NOT NULL DEFAULT '',
       meta TEXT CHECK(meta IS NULL OR json_valid(meta)),
       task_id INTEGER REFERENCES tasks(task_id))""",
    """CREATE TABLE IF NOT EXISTS job_steps(
       step_id INTEGER PRIMARY KEY, job_id INTEGER NOT NULL REFERENCES jobs(job_id),
       step_seq INTEGER NOT NULL, step TEXT NOT NULL, gate INTEGER NOT NULL DEFAULT 0,
       status TEXT NOT NULL DEFAULT 'waiting', redo_of_step_id INT REFERENCES job_steps(step_id),
       model TEXT NOT NULL DEFAULT '', session_id TEXT NOT NULL DEFAULT '', prompt TEXT NOT NULL DEFAULT '',
       output TEXT NOT NULL DEFAULT '', evidence TEXT NOT NULL DEFAULT '', reason TEXT NOT NULL DEFAULT '',
       updated TEXT NOT NULL DEFAULT '', meta TEXT CHECK(meta IS NULL OR json_valid(meta)))""",
    """CREATE TABLE IF NOT EXISTS job_validations(
       validation_id INTEGER PRIMARY KEY, job_id INTEGER NOT NULL REFERENCES jobs(job_id),
       requirement TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'judged'
         CHECK(kind IN ('mechanical','observable','judged')),
       status TEXT NOT NULL DEFAULT 'open', evidence TEXT NOT NULL DEFAULT '',
       updated TEXT NOT NULL DEFAULT '', meta TEXT CHECK(meta IS NULL OR json_valid(meta)))""",
    """CREATE TABLE IF NOT EXISTS verdicts(
       verdict_id INTEGER PRIMARY KEY, validation_id INTEGER NOT NULL REFERENCES job_validations(validation_id),
       judge TEXT NOT NULL, verdict TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '', at TEXT NOT NULL)""",
    """CREATE TABLE IF NOT EXISTS job_history(
       history_id INTEGER PRIMARY KEY AUTOINCREMENT,
       job_id INT REFERENCES jobs(job_id), step_id INT REFERENCES job_steps(step_id),
       validation_id INT REFERENCES job_validations(validation_id),
       ts TEXT NOT NULL, actor TEXT NOT NULL, level TEXT NOT NULL DEFAULT 'info'
         CHECK(level IN ('debug','info','warning','error','critical')),
       event TEXT NOT NULL, text TEXT NOT NULL DEFAULT '')""",
    """CREATE TRIGGER IF NOT EXISTS job_history_no_update BEFORE UPDATE ON job_history
       BEGIN SELECT RAISE(ABORT, 'history is append only'); END""",
    """CREATE TRIGGER IF NOT EXISTS job_history_no_delete BEFORE DELETE ON job_history
       BEGIN SELECT RAISE(ABORT, 'history is append only'); END""",
    """CREATE TABLE IF NOT EXISTS usage_readings(
       reading_id INTEGER PRIMARY KEY AUTOINCREMENT, provider TEXT NOT NULL, window TEXT NOT NULL,
       pct_left REAL NOT NULL, resets_at TEXT NOT NULL DEFAULT '', at TEXT NOT NULL, source TEXT NOT NULL DEFAULT '')""",
    """CREATE TABLE IF NOT EXISTS usage_runs(
       run_id INTEGER PRIMARY KEY AUTOINCREMENT, step_id INT REFERENCES job_steps(step_id),
       job_id INT REFERENCES jobs(job_id), provider TEXT NOT NULL DEFAULT '', model TEXT NOT NULL DEFAULT '',
       type TEXT NOT NULL DEFAULT '', difficulty INTEGER, started TEXT NOT NULL, ended TEXT,
       cost_pct REAL, tokens INTEGER, outcome TEXT NOT NULL DEFAULT 'ok', error TEXT NOT NULL DEFAULT '',
       retry_after TEXT, quality INTEGER, session_id TEXT NOT NULL DEFAULT '',
       tok_start TEXT, tok_end TEXT)""",
    """CREATE TABLE IF NOT EXISTS quota_groups(
       provider TEXT NOT NULL, model TEXT NOT NULL, group_name TEXT NOT NULL, unit TEXT NOT NULL DEFAULT 'requests',
       limit_per_window REAL, window TEXT NOT NULL DEFAULT 'day', PRIMARY KEY(provider, model, window))""",
    """CREATE TABLE IF NOT EXISTS model_cooldowns(model TEXT PRIMARY KEY, until TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '')""",
    """CREATE TABLE IF NOT EXISTS usage_promos(
       promo_id INTEGER PRIMARY KEY AUTOINCREMENT, provider TEXT NOT NULL, starts TEXT NOT NULL,
       ends TEXT NOT NULL, factor REAL NOT NULL, note TEXT NOT NULL DEFAULT '')""",
    """CREATE VIEW IF NOT EXISTS usage_estimates AS
       SELECT r.model, r.type, r.difficulty, COUNT(*) AS n,
              AVG(r.cost_pct / COALESCE(p.factor, 1)) AS mean_cost_pct, AVG(r.quality) AS mean_quality
       FROM usage_runs r LEFT JOIN usage_promos p ON p.provider = r.provider AND r.started BETWEEN p.starts AND p.ends
       WHERE r.outcome = 'ok' AND r.cost_pct IS NOT NULL GROUP BY r.model, r.type, r.difficulty""",
    """CREATE TABLE IF NOT EXISTS job_dashboard(job_id INTEGER PRIMARY KEY REFERENCES jobs(job_id), cleared INTEGER NOT NULL DEFAULT 0)""",
    """CREATE TABLE IF NOT EXISTS todo_item(
       item_id INTEGER PRIMARY KEY AUTOINCREMENT, pos INTEGER, text TEXT NOT NULL DEFAULT '',
       section TEXT NOT NULL DEFAULT '', done INTEGER NOT NULL DEFAULT 0, updated TEXT NOT NULL DEFAULT '')""",
    # Refusal rows may have no job. history.job_id has no NOT NULL, so they can go straight in it (job_id NULL).
)


# Raised when a change is not allowed; the message says why.
class Refuse(Exception):
    pass


# The current time in UTC, as text.
def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


# Where staff.db lives (AIDE_STATE_DIR or the default state folder).
def db_path():
    base = os.environ.get('AIDE_STATE_DIR') or os.path.join(os.path.expanduser('~'), '.local', 'state', 'aide')
    return os.path.join(base, 'staff.db')


def _ready(c):
    """Create what is missing. An old database gets the jobs.task_id column added once."""
    for sql in SCHEMA:
        c.execute(sql)
    # Migration: a jobs table made before tasks existed lacks task_id. Add it only when missing.
    if 'task_id' not in [r[1] for r in c.execute('PRAGMA table_info(jobs)')]:
        c.execute('ALTER TABLE jobs ADD COLUMN task_id INTEGER REFERENCES tasks(task_id)')


def create_task(c, title, branch=''):
    """A new open task. Returns its task_id."""
    if not line(title):
        raise Refuse('a task needs a title')
    c.execute("INSERT INTO tasks (title, branch, status, created) VALUES (?, ?, 'open', ?)",
              (line(title, 200), line(branch, 200), now()))
    return c.execute('SELECT last_insert_rowid()').fetchone()[0]


def get_task(c, task_id):
    """The task row for task_id, or None when there is none."""
    return c.execute('SELECT * FROM tasks WHERE task_id = ?', (task_id,)).fetchone()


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


ID_RE = re.compile(r'^[0-9A-Za-z_.:-]{1,120}$')
TOKENS = ('input', 'output', 'reasoning', 'cache_read', 'cache_write')


def session():
    """The OpenCode session that runs this command; empty for a person in a terminal."""
    s = os.environ.get('OPENCODE_SESSION_ID', '')
    return s if ID_RE.match(s) else ''


# Path of the OpenCode database, used to read token counts.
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


# When a session last did anything, from the OpenCode database.
def last_activity(sid):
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


def line(text, limit=4000):
    """One stored line: no control characters, bounded."""
    return re.sub(r'[\x00-\x1f\x7f]+', ' ', text or '').strip()[:limit]


# Accept a difficulty number 0 to 5, or refuse.
def check_difficulty(text):
    if str(text) not in ('0', '1', '2', '3', '4', '5'):
        raise Refuse('difficulty must be 0 to 5, got %r' % text)
    return int(text)


# Accept one safe word (letters, digits, dash, dot), or refuse.
def check_word(text, name):
    if not re.match(r'^[A-Za-z0-9._/#:-]{1,80}$', text or ''):
        raise Refuse('bad %s: %r' % (name, text))
    return text


# Accept a job id that is a whole number, or refuse.
def check_job_id(job_id):
    try:
        job_id = int(job_id)
    except (TypeError, ValueError):
        raise Refuse('bad job id: %r' % (job_id,))
    if job_id <= 0:
        raise Refuse('bad job id: %r' % (job_id,))
    return job_id


# Append one row to job_history (the log that is never edited).
def log(c, job_id, actor, event, text='', level='info', step_id=None, validation_id=None):
    if level not in HISTORY_LEVELS:
        raise Refuse('bad log level: %r' % level)
    jid = None
    if job_id:
        jid = int(job_id)
        if not c.execute('SELECT 1 FROM jobs WHERE job_id = ?', (jid,)).fetchone():
            jid = None   # job gone or never existed: log without the FK rather than block logging
    c.execute('INSERT INTO job_history (job_id, step_id, validation_id, ts, actor, level, event, text) '
              'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
              (jid, step_id, validation_id, now(), actor, level, event, line(text, 500)))


# The jobs row for job_id, refusing when there is none.
def job_row(c, job_id):
    row = c.execute('SELECT * FROM jobs WHERE job_id = ?', (check_job_id(job_id),)).fetchone()
    if row is None:
        raise Refuse('no such job: %s' % job_id)
    return row


# All step rows of a job, in order.
def steps_of(c, job_id):
    return c.execute('SELECT * FROM job_steps WHERE job_id = ? ORDER BY step_seq, step_id', (job_id,)).fetchall()


# All validation rows of a job.
def validations_of(c, job_id):
    return c.execute('SELECT * FROM job_validations WHERE job_id = ? ORDER BY validation_id', (job_id,)).fetchall()


def running_step(c, job_id):
    """The one job_steps row genuinely marked 'running' right now, found directly rather than
    recomputed from step_seq order. current_step() can be fooled if a row is ever inserted at
    a step_seq that already has an active attempt (not possible through run_job.py's own commands,
    but possible by direct database edits); this cannot be, since it reads the real flag."""
    rows = c.execute("SELECT * FROM job_steps WHERE job_id = ? AND status = 'running' "
                     "ORDER BY step_id DESC", (job_id,)).fetchall()
    return rows[0] if rows else None


def current_step(c, job_id):
    """The latest attempt at the lowest step_seq that is not yet done.
    'done' is terminal for a step_seq: once any row for it is done, a later-inserted row at
    the same step_seq (not possible through run_job.py's own commands, but possible by a direct
    database edit) can never un-finish it and send the job backwards."""
    rows = steps_of(c, job_id)
    by_seq = {}
    for r in rows:
        seen = by_seq.get(r['step_seq'])
        if seen is not None and seen['status'] == 'done':
            continue
        by_seq[r['step_seq']] = r   # later rows (higher step_id) overwrite: the latest attempt wins
    for seq in sorted(by_seq):
        if by_seq[seq]['status'] != 'done':
            return by_seq[seq]
    return None


def create(c, title, agent, skill_name, steps, requirements, type_, difficulty, model,
           parent_job_id=None, assignment='', status='waiting', task_id=None):
    """A job, its job_steps and job_validations, and its dashboard row.
    steps: [(body, gate)]. requirements: [(text, kind)]. Returns the new job_id."""
    if status not in JOB_STATUSES:
        raise Refuse('bad status: %r' % status)
    if task_id is not None and get_task(c, task_id) is None:
        raise Refuse('no such task: %r' % (task_id,))
    if status not in ('backlog',) and not steps:
        raise Refuse('a job needs at least one step (or status=backlog)')
    c.execute("INSERT INTO jobs (parent_job_id, title, skill_name, type, difficulty, agent, assignment, "
              "status, model, time_start, updated, task_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
              (parent_job_id, line(title, 200), check_word(skill_name or 'none', 'skill_name'),
               check_word(type_, 'type'), check_difficulty(difficulty), check_word(agent, 'agent'),
               line(assignment, 4000), status, check_word(model or 'none', 'model'), now(), now(), task_id))
    job_id = c.execute('SELECT last_insert_rowid()').fetchone()[0]
    for pos, (body, gate) in enumerate(steps, 1):
        if not line(body):
            raise Refuse('step %d is empty' % pos)
        c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, updated) VALUES (?, ?, ?, ?, ?, ?)',
                  (job_id, pos, line(body), 1 if gate else 0, 'waiting', now()))
    for req, kind in requirements:
        if not line(req):
            raise Refuse('a requirement is empty')
        if kind not in VALIDATION_STATUSES[:1] + ('mechanical', 'observable', 'judged'):
            kind = 'judged'
        c.execute('INSERT INTO job_validations (job_id, requirement, kind, status, updated) VALUES (?, ?, ?, ?, ?)',
                  (job_id, line(req), kind, 'open', now()))
    c.execute('INSERT INTO job_dashboard (job_id) VALUES (?)', (job_id,))
    log(c, job_id, 'assistant', 'create', agent, 'info')
    return job_id


def depends_on(c, job_id):
    """Job ids this job's meta.depends_on lists, or [] if none/unset/unparsable."""
    row = c.execute('SELECT meta FROM jobs WHERE job_id = ?', (job_id,)).fetchone()
    if not row or not row['meta']:
        return []
    try:
        ids = json.loads(row['meta']).get('depends_on', [])
        return [int(i) for i in ids] if isinstance(ids, list) else []
    except (ValueError, TypeError, AttributeError):
        return []


def unmet_dependencies(c, job_id):
    """Ids from depends_on() whose job is not yet done or closed."""
    out = []
    for dep in depends_on(c, job_id):
        row = c.execute('SELECT status FROM jobs WHERE job_id = ?', (dep,)).fetchone()
        if row is None or row['status'] not in ('done', 'closed'):
            out.append(dep)
    return out


def not_the_worker(c, job_id, except_step_id=None):
    """Refuse a gate, judge, score or close from a session that worked a step of this job.
    except_step_id: ignore that one step when checking (step_reset's own target: the assistant
    may have accidentally claimed it with a diagnostic step_begin, which is the case it exists to fix)."""
    sid = session()
    if not sid:
        return
    q = 'SELECT 1 FROM job_steps WHERE job_id = ? AND session_id = ?'
    args = [job_id, sid]
    if except_step_id is not None:
        q += ' AND step_id != ?'
        args.append(except_step_id)
    if c.execute(q, args).fetchone():
        raise Refuse('this session worked on job %s; only the assistant may gate, judge or close it' % job_id)


# Token totals of a job, from its usage runs.
def tokens_used(c, job_id):
    total, counted, runs = dict.fromkeys(TOKENS, 0), 0, 0
    for r in c.execute('SELECT tok_start, tok_end FROM usage_runs WHERE job_id = ?', (job_id,)):
        runs += 1
        if r['tok_start'] and r['tok_end']:
            a, b = json.loads(r['tok_start']), json.loads(r['tok_end'])
            counted += 1
            for k in TOKENS:
                total[k] += max(b[k] - a[k], 0)
    return total, counted, runs


# The token totals of a job as one short line.
def tokens_line(c, job_id):
    total, counted, runs = tokens_used(c, job_id)
    return 'tokens (%d of %d runs): %s' % (counted, runs, ' '.join('%s=%d' % (k, total[k]) for k in TOKENS))


def stalled(c, job_id):
    """(step_id, idle minutes) of each running step with no activity for STALL_MINUTES."""
    out = []
    for r in c.execute("SELECT step_id, updated, session_id FROM job_steps WHERE job_id = ? AND status = 'running'", (job_id,)):
        start = datetime.datetime.strptime(r['updated'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc).timestamp()
        mins = int((time.time() - max(start, last_activity(r['session_id']) or 0)) // 60)
        if mins >= STALL_MINUTES:
            out.append((r['step_id'], mins))
    return out


# Print one job, or the list of jobs when no id is given.
def describe(c, job_id=None):
    if job_id:
        rows = [job_row(c, job_id)]
    else:
        rows = c.execute("SELECT * FROM jobs WHERE status NOT IN ('closed') ORDER BY job_id").fetchall()
    out = []
    for j in rows:
        out.append('%s [%s] %s type=%s difficulty=%s model=%s %s' % (
            j['job_id'], j['status'], j['agent'], j['type'], j['difficulty'], j['model'], j['title']))
        for s in steps_of(c, j['job_id']):
            out.append('  %d.%d %s%s %s' % (s['step_seq'], s['step_id'], s['status'],
                                             ' [gate]' if s['gate'] else '', s['step']))
        for v in validations_of(c, j['job_id']):
            out.append('  req %d [%s/%s] %s' % (v['validation_id'], v['kind'], v['status'], v['requirement']))
        out.append('  ' + tokens_line(c, j['job_id']))
        for step_id, mins in stalled(c, j['job_id']):
            out.append('  STALLED? step %d: no activity for %d minutes' % (step_id, mins))
            seen = c.execute("SELECT 1 FROM job_history WHERE job_id = ? AND event = 'stalled' AND text = ?",
                             (j['job_id'], str(step_id))).fetchone()
            if not seen:
                log(c, j['job_id'], 'staff.db', 'stalled', str(step_id), 'warning', step_id=step_id)
    return out


# Change one allowed field of a job, and log the change.
def edit(c, job_id, field, value):
    job_row(c, job_id)
    if field == 'difficulty':
        value = check_difficulty(value)
    elif field == 'type':
        value = check_word(value, 'type')
    elif field == 'title':
        value = line(value, 200)
    else:
        raise Refuse('only title, type and difficulty can be edited')
    c.execute('UPDATE jobs SET %s = ? WHERE job_id = ?' % field, (value, job_id))
    log(c, job_id, 'assistant', 'edit', '%s=%s' % (field, value), 'warning')


# Log a refused action as a warning, without failing.
def warn_after_refusal(job_id, actor, event, text, level='warning'):
    try:
        os.makedirs(os.path.dirname(db_path()), exist_ok=True)
        c = sqlite3.connect(db_path(), timeout=30, isolation_level=None)
        c.row_factory = sqlite3.Row
        try:
            c.execute('BEGIN IMMEDIATE')
            try:
                _ready(c)
                log(c, job_id, actor, event, line(text, 500), level)
                c.execute('COMMIT')
            except BaseException:
                c.execute('ROLLBACK')
                raise
        finally:
            c.close()
    except Exception:
        pass   # logging must never hide the original refusal


# Run main and turn a refusal into a message and exit code 1.
def run_cli(main):
    try:
        sys.exit(main(sys.argv[1:]) or 0)
    except Refuse as e:
        job_id = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2].isdigit() else None
        actor = session() or 'user'
        event = sys.argv[1] if len(sys.argv) > 1 else 'refused'
        msg = str(e)
        if 'this session worked on' in msg:
            level = 'critical'
        elif 'validation' in msg.lower() or 'fail' in msg.lower():
            level = 'error'
        else:
            level = 'warning'
        warn_after_refusal(job_id, actor, event, msg, level)
        sys.stderr.write('refused: %s\n' % e)
        sys.exit(1)
    except (sqlite3.Error, OSError) as e:
        job_id = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2].isdigit() else None
        actor = session() or 'user'
        event = sys.argv[1] if len(sys.argv) > 1 else 'error'
        warn_after_refusal(job_id, actor, event, str(e), 'error')
        sys.stderr.write('store error: %s\n' % e)
        sys.exit(1)


# Read the command line and run the command.
def main(a):
    if a[:1] == ['read'] and len(a) <= 2:
        with transaction() as c:
            out = describe(c, a[1] if len(a) == 2 else None)
        print('\n'.join(out) if out else 'no open jobs')
    elif a[:1] == ['edit'] and len(a) == 4:
        with transaction() as c:
            not_the_worker(c, check_job_id(a[1]))
            edit(c, check_job_id(a[1]), a[2], a[3])
    elif a[:1] in (['clear'], ['unclear']) and len(a) == 2:
        with transaction() as c:
            job_row(c, a[1])
            not_the_worker(c, check_job_id(a[1]))
            c.execute('INSERT OR REPLACE INTO job_dashboard (job_id, cleared) VALUES (?, ?)',
                      (check_job_id(a[1]), int(a[0] == 'clear')))
    else:
        sys.stderr.write(__doc__)
        return 2


if __name__ == '__main__':
    run_cli(main)
