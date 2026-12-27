#!/usr/bin/env python3
"""Run one job from dispatch to close. staff.db hands out one step at a time.

assistant:
  run_job.py dispatch --agent A --skill S --type T --difficulty 0-5 --title TEXT --steps FILE
                   [--requirements FILE] [--model M] [--private yes] [--status backlog] [--assignment TEXT]
  run_job.py dispatch --job JOB_ID --steps FILE [--requirements FILE] [--model M] [--private yes]
                   (attach steps to an existing backlog job instead of creating a new one;
                   refuses if meta.depends_on names a job that is not yet done or closed)
  run_job.py step_gate JOB_ID pass
  run_job.py step_gate JOB_ID fail --reason TEXT [--amend TEXT]
  run_job.py step_reset JOB_ID --reason TEXT
      (a running, not-yet-completed step whose worker is gone: back to waiting, open run
      closed as outcome=stalled, session cleared. For a step already waiting_approval,
      use step_gate fail instead: it keeps the review and makes a redo.)
  run_job.py failover JOB_ID --reason TEXT
      (the job's model failed: a running or waiting job only. Puts the model on cooldown,
      picks the next model, resets a running step, prints the new model and the launch prompt.
      A model that failed in this job is never picked again for it.)
  run_job.py list
      (open jobs; a running step with no activity for 10 minutes is STALLED? with its failover command)
  run_job.py audit
      (read only: opens staff.db read-only and prints one line per problem; exit 1 if any.
      OPEN-RUN: a running step whose run has no end and is idle over the stall limit.
      NO-BEGIN: a running job with no running step and the next step waiting over the limit.
      NO-RUN: a done or waiting_approval step with no usage_runs row.
      ORPHAN-RUN: a run with no end whose step is not running.)
  run_job.py judge JOB_ID VALIDATION_ID pass|fail --judge NAME [--reason TEXT]
  run_job.py close JOB_ID
subagent:
  run_job.py step_begin JOB_ID [--quota PCT_LEFT]
  run_job.py step_complete JOB_ID --note TEXT [--evidence PATH] [--quota PCT_LEFT]
STEPS FILE: one step per line; a line ending in [gate] waits for the assistant. # starts a comment.
REQUIREMENTS FILE: one requirement per line; a line ending in [mechanical] or [observable] is
  checked by script, anything else is [judged] (the default). # starts a comment.
Exit: 0 ok, 1 refused or store error, 2 usage error.
A free model refuses a prompt with a secret or personal data.
"""
import calendar
import json
import os
import shlex
import subprocess
import sqlite3
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PII_CHECK = os.path.join(HERE, '..', '..', 'aide-reviewer-skill-security-pii', 'scripts', 'pii-check.sh')
for _s in ('staffdb', 'usage'):
    sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-%s' % _s, 'scripts'))
import staffdb_v2 as staffdb  # noqa: E402
import usage  # noqa: E402
from staffdb_v2 import Refuse, line, log  # noqa: E402

MAX_TRIES = 3   # our choice; queues set a cap, none gives a right number
DEFAULT_REQUIREMENTS = [('Each step was done as asked, with evidence that a script can check.', 'judged')]


def options(a, names, required=()):
    out, i = {}, 0
    while i < len(a):
        key = a[i][2:] if a[i].startswith('--') else None
        if key not in names or i + 1 >= len(a) or key in out:
            raise Refuse('bad option: %s' % a[i])
        out[key] = a[i + 1]
        i += 2
    for key in required:
        if not out.get(key, '').strip():
            raise Refuse('--%s is needed' % key)
    return out


def lines_from(path):
    with open(path, 'rb') as f:
        text = f.read(200000).decode('utf-8', 'replace')
    out = []
    for raw in text.split('\n'):
        s = raw.strip()
        if not s or s.startswith('#'):
            continue
        out.append(s)
    return out


def steps_from(path):
    out = []
    for s in lines_from(path):
        gate = s.endswith('[gate]')
        out.append((s[:-6].strip() if gate else s, gate))
    return out


def requirements_from(path):
    out = []
    for s in lines_from(path):
        kind = 'judged'
        for tag in ('mechanical', 'observable'):
            if s.endswith('[%s]' % tag):
                s, kind = s[:-len(tag) - 2].strip(), tag
        out.append((s, kind))
    return out


def prompt(job_id, title, assignment=''):
    me = shlex.quote(os.path.join(HERE, 'run_job.py'))
    base = os.environ.get('AIDE_STATE_DIR')
    run = ('AIDE_STATE_DIR=%s ' % shlex.quote(base) if base else '') + 'python3 -I ' + me
    head = ['Job %s: %s' % (job_id, title)]
    if assignment:
        head.append('Assignment: %s' % assignment)
    return '\n'.join(head + [
        'You get one step at a time. Do only that one.',
        '1. Run: %s step_begin %s' % (run, job_id),
        '2. Do the step it prints.',
        '3. Run: %s step_complete %s --note "what you did" --evidence PATH' % (run, job_id),
        '4. continue: go to 1. wait or done: return what it printed, and stop.',
        'Never run step_gate, judge or close: only the assistant does.'])


def enter_judging(c, job_id, now):
    """All steps are done. With no requirements to judge, there is nothing to wait for: go
    straight to done. Returns the status now set, and a line describing it."""
    if staffdb.validations_of(c, job_id):
        c.execute("UPDATE jobs SET status = 'judging', updated = ? WHERE job_id = ?", (now, job_id))
        return 'judging', 'job %s is judging' % job_id
    c.execute("UPDATE jobs SET status = 'done', time_finished = ?, updated = ? WHERE job_id = ?", (now, now, job_id))
    return 'done', 'job %s is done (no requirements to judge); record the score and close' % job_id


def quota_of(o):
    return usage.pct(o['quota']) if 'quota' in o else None


def mark_private(c, job_id, is_private):
    """Persist --private in meta, so it survives past dispatch (e.g. for an audit trail,
    or a future scheduler that must also never route a private job to a free model)."""
    row = c.execute('SELECT meta FROM jobs WHERE job_id = ?', (job_id,)).fetchone()
    meta = json.loads(row['meta']) if row and row['meta'] else {}
    meta['private'] = is_private
    c.execute('UPDATE jobs SET meta = ? WHERE job_id = ?', (json.dumps(meta), job_id))


def refuse_pii(text):
    fd, path = tempfile.mkstemp(prefix='aide-pii-')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8', errors='surrogateescape') as f:
            f.write(text)
        p = subprocess.run(['sh', PII_CHECK, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    finally:
        os.unlink(path)
    if p.returncode == 10:
        raise Refuse('personal data or a secret in the prompt: use --private yes')
    if p.returncode != 0:
        raise Refuse('pii check failed')


def dispatch(c, o):
    private = o.get('private', 'no')
    if private not in ('yes', 'no'):
        raise Refuse('--private is yes or no')
    if private == 'yes' and o.get('model') and usage.is_free(o['model']):
        raise Refuse('%s is a free model; a private job never goes to one' % o['model'])
    status = o.get('status', 'waiting')

    if 'job' in o:   # attach steps to an existing backlog job, instead of creating a new one
        job_id = staffdb.check_job_id(o['job'])
        j = staffdb.job_row(c, job_id)
        if j['status'] != 'backlog':
            raise Refuse('job %s is %s, not backlog' % (job_id, j['status']))
        unmet = staffdb.unmet_dependencies(c, job_id)
        if unmet:
            raise Refuse('job %s depends on %s, not yet done' % (job_id, ', '.join(str(d) for d in unmet)))
        if 'steps' not in o:
            raise Refuse('--steps is needed to start job %s' % job_id)
        steps = steps_from(o['steps'])
        if not steps:
            raise Refuse('--steps has no real lines (only comments or blank)')
        model = o.get('model') or usage.pick(c, o.get('type') or j['type'], o.get('difficulty') or j['difficulty'],
                                              private == 'yes')[0]
        requirements = requirements_from(o['requirements']) if 'requirements' in o else list(DEFAULT_REQUIREMENTS)
        now = staffdb.now()
        c.execute("UPDATE jobs SET status = 'waiting', model = ?, time_start = ?, updated = ? WHERE job_id = ?",
                  (model, now, now, job_id))
        mark_private(c, job_id, private == 'yes')
        for pos, (body, gate) in enumerate(steps, 1):
            if not line(body):
                raise Refuse('step %d is empty' % pos)
            c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, updated) VALUES (?, ?, ?, ?, ?, ?)',
                      (job_id, pos, line(body), 1 if gate else 0, 'waiting', now))
        for req, kind in requirements:
            c.execute('INSERT INTO job_validations (job_id, requirement, kind, status, updated) VALUES (?, ?, ?, ?, ?)',
                      (job_id, line(req), kind, 'open', now))
        log(c, job_id, 'assistant', 'activate', 'from backlog', 'info')
        out = ['job: %s' % job_id, 'agent: %s' % j['agent'], 'model: %s' % model, '--- prompt ---',
               prompt(job_id, line(j['title'], 200), line(j['assignment'], 4000))]
        if usage.is_free(model):
            refuse_pii('\n'.join(out))
        return out

    if status == 'backlog':
        job_id = staffdb.create(c, o['title'], o['agent'], o.get('skill', 'none'), [], [],
                                 o['type'], o['difficulty'], o.get('model', 'none'),
                                 assignment=o.get('assignment', ''), status='backlog')
        mark_private(c, job_id, private == 'yes')
        return ['job: %s' % job_id, 'status: backlog (no steps yet; dispatch again with --job JOB_ID --steps FILE to start it)']
    model = o.get('model') or usage.pick(c, o['type'], o['difficulty'], private == 'yes')[0]
    steps = steps_from(o['steps'])
    requirements = requirements_from(o['requirements']) if 'requirements' in o else list(DEFAULT_REQUIREMENTS)
    job_id = staffdb.create(c, o['title'], o['agent'], o.get('skill', 'none'), steps, requirements,
                             o['type'], o['difficulty'], model, assignment=o.get('assignment', ''))
    mark_private(c, job_id, private == 'yes')
    out = ['job: %s' % job_id, 'agent: %s' % o['agent'], 'model: %s' % model, '--- prompt ---',
           prompt(job_id, line(o['title'], 200), line(o.get('assignment', ''), 4000))]
    if usage.is_free(model):
        refuse_pii('\n'.join(out))
    return out


def begin(c, job_id, o):
    j = staffdb.job_row(c, job_id)
    if j['status'] not in ('waiting', 'running'):
        raise Refuse('job %s is %s' % (job_id, j['status']))
    s = staffdb.current_step(c, job_id)
    if s is None:
        raise Refuse('job %s has no open step' % job_id)
    if s['status'] == 'waiting_approval':
        raise Refuse('step %d waits for the assistant' % s['step_seq'])
    out = ['step %d/%d%s: %s' % (s['step_seq'], len(set(r['step_seq'] for r in staffdb.steps_of(c, job_id))),
                                  ' [gate]' if s['gate'] else '', s['step'])]
    if s['reason']:
        out.append('it failed before: %s' % s['reason'])
    if s['status'] == 'waiting':
        c.execute("UPDATE job_steps SET status = 'running', session_id = ?, updated = ? WHERE step_id = ?",
                  (staffdb.session(), staffdb.now(), s['step_id']))
        c.execute('INSERT INTO usage_runs (step_id, job_id, provider, model, type, difficulty, started, cost_pct, '
                  'session_id, tok_start) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                  (s['step_id'], job_id, j['model'].split('/', 1)[0], j['model'], j['type'], j['difficulty'],
                   staffdb.now(), quota_of(o), staffdb.session(), staffdb.token_count()))
        c.execute("UPDATE jobs SET status = 'running', updated = ? WHERE job_id = ?", (staffdb.now(), job_id))
        log(c, job_id, j['agent'], 'begin', str(s['step_seq']), 'info', step_id=s['step_id'])
    else:
        log(c, job_id, j['agent'], 'begin', str(s['step_seq']), 'debug', step_id=s['step_id'])
    return out


def complete(c, job_id, o):
    j = staffdb.job_row(c, job_id)
    if j['status'] != 'running':
        raise Refuse('job %s is %s' % (job_id, j['status']))
    s = staffdb.running_step(c, job_id)
    if s is None:
        raise Refuse('step is not running; run step_begin first')
    run = c.execute('SELECT session_id FROM usage_runs WHERE step_id = ? AND ended IS NULL', (s['step_id'],)).fetchone()
    if run and run['session_id'] and staffdb.session() and run['session_id'] != staffdb.session():
        raise Refuse('another session works on this step; the assistant can stop it with step_gate fail')
    note, evidence = line(o['note'], 500), line(o.get('evidence', ''), 500)
    if not note:
        raise Refuse('--note is empty')
    if evidence and not os.path.exists(evidence):
        raise Refuse('no such evidence: %s' % evidence)
    evidence = os.path.abspath(evidence) if evidence else ''
    now = staffdb.now()
    end_quota = quota_of(o)
    # cost = quota spent = start minus end; unknown (NULL) unless both readings exist
    c.execute('UPDATE usage_runs SET ended = ?, '
              'cost_pct = CASE WHEN cost_pct IS NOT NULL AND ? IS NOT NULL THEN cost_pct - ? ELSE NULL END, '
              'tok_end = ? WHERE step_id = ? AND ended IS NULL',
              (now, end_quota, end_quota, staffdb.token_count(), s['step_id']))
    new_status = 'waiting_approval' if s['gate'] else 'done'
    c.execute('UPDATE job_steps SET status = ?, output = ?, evidence = ?, updated = ? WHERE step_id = ?',
              (new_status, note, evidence, now, s['step_id']))
    log(c, job_id, j['agent'], 'complete', '%d: %s' % (s['step_seq'], note), 'info', step_id=s['step_id'])
    if s['gate']:
        return ['wait: step %d needs the assistant (step_gate %s pass|fail)' % (s['step_seq'], job_id)]
    nxt = staffdb.current_step(c, job_id)
    if nxt is None:
        _, line_ = enter_judging(c, job_id, now)
        return ['done: all steps complete; %s' % line_]
    return ['continue']


def gate(c, job_id, verdict, o):
    j = staffdb.job_row(c, job_id)
    staffdb.not_the_worker(c, job_id)
    if j['status'] == 'closed':
        raise Refuse('job %s is closed' % job_id)
    s = staffdb.current_step(c, job_id)
    if s is None or s['status'] != 'waiting_approval':
        raise Refuse('no step of job %s waits for a gate' % job_id)
    if verdict == 'pass':
        if o:
            raise Refuse('pass takes no options')
        c.execute("UPDATE job_steps SET status = 'done' WHERE step_id = ?", (s['step_id'],))
        log(c, job_id, 'assistant', 'pass', str(s['step_seq']), 'info', step_id=s['step_id'])
        nxt = staffdb.current_step(c, job_id)
        if nxt is None:
            _, line_ = enter_judging(c, job_id, staffdb.now())
            return ['passed %s step %d' % (job_id, s['step_seq']), 'done: %s' % line_]
        c.execute("UPDATE jobs SET status = 'running', updated = ? WHERE job_id = ?", (staffdb.now(), job_id))
        return ['passed %s step %d' % (job_id, s['step_seq']), 'resume the subagent: step_begin %s' % job_id]
    reason = line(o.get('reason', ''), 500)
    if not reason:
        raise Refuse('--reason is needed')
    tries = c.execute('SELECT COUNT(*) FROM job_steps WHERE job_id = ? AND step_seq = ?',
                      (job_id, s['step_seq'])).fetchone()[0]
    body = line(o['amend']) if 'amend' in o else s['step']
    if not body:
        raise Refuse('--amend is empty')
    if tries >= MAX_TRIES and body == s['step']:
        raise Refuse('step %d failed %d times: change it with --amend, or ask the user' % (s['step_seq'], tries))
    c.execute("UPDATE job_steps SET status = 'rejected' WHERE step_id = ?", (s['step_id'],))
    c.execute('UPDATE usage_runs SET ended = COALESCE(ended, ?) WHERE step_id = ?', (staffdb.now(), s['step_id']))
    c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, redo_of_step_id, reason, updated) '
              'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
              (job_id, s['step_seq'], body, s['gate'], 'waiting', s['step_id'], reason, staffdb.now()))
    c.execute("UPDATE jobs SET status = 'running', updated = ? WHERE job_id = ?", (staffdb.now(), job_id))
    log(c, job_id, 'assistant', 'fail', '%d: %s' % (s['step_seq'], reason), 'warning', step_id=s['step_id'])
    if body != s['step']:
        log(c, job_id, 'assistant', 'amend', '%d was: %s' % (s['step_seq'], s['step']), 'warning', step_id=s['step_id'])
    return ['failed %s step %d (redo created)' % (job_id, s['step_seq']),
            'resume the subagent: step_begin %s' % job_id]


def reset(c, job_id, o):
    j = staffdb.job_row(c, job_id)
    s = staffdb.current_step(c, job_id)
    if s is None or s['status'] != 'running':
        raise Refuse('no running step of job %s to reset (waiting_approval? use step_gate fail)' % job_id)
    # exclude the step being reset: the assistant's own diagnostic step_begin may have claimed
    # it, which is exactly the situation this command exists to fix
    staffdb.not_the_worker(c, job_id, except_step_id=s['step_id'])
    reason = line(o.get('reason', ''), 500)
    if not reason:
        raise Refuse('--reason is needed')
    # same MAX_TRIES budget as step_gate fail, and the same new-row pattern: a worker resetting
    # its own step to dodge review still spends from the one shared retry budget for this step
    tries = c.execute('SELECT COUNT(*) FROM job_steps WHERE job_id = ? AND step_seq = ?',
                      (job_id, s['step_seq'])).fetchone()[0]
    if tries >= MAX_TRIES:
        raise Refuse('step %d already failed or reset %d times: use step_gate fail --amend, or ask the user' % (s['step_seq'], tries))
    redo_step(c, job_id, s, reason, 'stalled')
    return ['reset %s step %d' % (job_id, s['step_seq']), 'a worker may step_begin %s again' % job_id]


def redo_step(c, job_id, s, reason, outcome):
    """Close the open run of a running step with OUTCOME, reject the step and make a new waiting
    row for it. The job goes back to waiting. Shared by step_reset and failover."""
    now = staffdb.now()
    c.execute('UPDATE usage_runs SET ended = ?, outcome = ?, error = ? WHERE step_id = ? AND ended IS NULL',
              (now, outcome, reason if outcome != 'stalled' else '', s['step_id']))
    c.execute("UPDATE job_steps SET status = 'rejected' WHERE step_id = ?", (s['step_id'],))
    c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, redo_of_step_id, reason, updated) '
              'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
              (job_id, s['step_seq'], s['step'], s['gate'], 'waiting', s['step_id'], reason, now))
    c.execute("UPDATE jobs SET status = 'waiting', updated = ? WHERE job_id = ?", (now, job_id))
    log(c, job_id, 'assistant', 'reset', '%d: %s' % (s['step_seq'], reason), 'warning', step_id=s['step_id'])


def failover(c, job_id, o):
    """The job's model failed. Never ask the assistant to edit model_cooldowns or jobs.model by hand."""
    j = staffdb.job_row(c, job_id)
    if j['status'] not in ('running', 'waiting'):
        raise Refuse('job %s is %s; failover is for a running or waiting job' % (job_id, j['status']))
    reason = line(o.get('reason', ''), 500)
    if not reason:
        raise Refuse('--reason is needed')
    s = staffdb.current_step(c, job_id)
    if s is not None and s['status'] == 'running':
        staffdb.not_the_worker(c, job_id, except_step_id=s['step_id'])
    else:
        staffdb.not_the_worker(c, job_id)
    old = j['model']
    until = usage.cooldown(c, old, o.get('until', ''), 'failover job %s: %s' % (job_id, reason))
    # remember the failure in this job, so the model is never picked again for it
    if s is not None and s['status'] == 'running':
        redo_step(c, job_id, s, 'model %s failed: %s' % (old, reason), 'failover')
    else:
        c.execute('INSERT INTO usage_runs (step_id, job_id, provider, model, type, difficulty, started, ended, outcome, error) '
                  "VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'failover', ?)",
                  (s['step_id'] if s else None, job_id, old.split('/', 1)[0], old, j['type'], j['difficulty'],
                   staffdb.now(), staffdb.now(), reason))
    failed = [r['model'] for r in c.execute("SELECT DISTINCT model FROM usage_runs WHERE job_id = ? AND outcome = 'failover'",
                                            (job_id,))]
    try:
        meta = json.loads(j['meta']) if j['meta'] else {}
    except ValueError:
        meta = {}
    private = bool(meta.get('private')) if isinstance(meta, dict) else False
    try:
        model = usage.pick(c, j['type'], j['difficulty'], private, exclude=failed)[0]
    except Refuse as e:
        # keep the cooldown: the failure is a fact even when no model is left
        log(c, job_id, 'assistant', 'failover', '%s failed (%s); no next model: %s' % (old, reason, e), 'error')
        return ['cooldown set for %s until %s' % (old, until), 'no next model: %s' % e,
                'job %s keeps model %s; ask the user' % (job_id, old)]
    out = ['job: %s' % job_id, 'agent: %s' % j['agent'], 'model: %s' % model, '--- prompt ---',
           prompt(job_id, line(j['title'], 200), line(j['assignment'], 4000))]
    if usage.is_free(model):
        refuse_pii('\n'.join(out))
    c.execute('UPDATE jobs SET model = ?, updated = ? WHERE job_id = ?', (model, staffdb.now(), job_id))
    log(c, job_id, 'assistant', 'failover', '%s -> %s: %s' % (old, model, reason), 'warning')
    return ['failover: %s -> %s (%s on cooldown until %s)' % (old, model, old, until)] + out


def listing(c):
    """One block per open job; a stalled running step shows the failover command."""
    me = 'python3 -I ' + shlex.quote(os.path.join(HERE, 'run_job.py'))
    out = []
    for j in c.execute("SELECT * FROM jobs WHERE status IN ('running', 'waiting', 'judging') ORDER BY job_id"):
        out.append('%s [%s] model=%s %s' % (j['job_id'], j['status'], j['model'], j['title']))
        for step_id, mins in staffdb.stalled(c, j['job_id']):
            out.append('  STALLED? step %d: no activity for %d minutes' % (step_id, mins))
            out.append('  %s failover %s --reason stalled' % (me, j['job_id']))
    return out or ['no open jobs']


def stamp(text):
    """Seconds since the epoch for a stored UTC time such as 2026-12-27T05:31:10Z."""
    return calendar.timegm(time.strptime(text, '%Y-%m-%dT%H:%M:%SZ'))


def audit(c, now):
    """Problems in the run records, one line each. Read only: it never writes. now = epoch seconds."""
    limit = staffdb.STALL_MINUTES * 60
    out = []
    # OPEN-RUN: the step is running, the run has no end, and nothing happened for the stall limit.
    # Activity is the later of the run start and the last message of the worker's session.
    for r in c.execute("SELECT r.run_id, r.job_id, r.step_id, r.started, r.session_id, s.step_seq FROM usage_runs r "
                       "JOIN job_steps s ON s.step_id = r.step_id WHERE r.ended IS NULL AND s.status = 'running' "
                       "ORDER BY r.run_id"):
        last = max(stamp(r['started']), staffdb.last_activity(r['session_id']) or 0)
        if now - last > limit:
            out.append('OPEN-RUN job %s step %s run %s since %s' % (r['job_id'], r['step_seq'], r['run_id'], r['started']))
    # NO-BEGIN: a running job where no step is running and the next step has waited over the limit.
    for j in c.execute("SELECT job_id, updated FROM jobs WHERE status = 'running' ORDER BY job_id").fetchall():
        steps = staffdb.steps_of(c, j['job_id'])
        if any(x['status'] == 'running' for x in steps):
            continue
        nxt = staffdb.current_step(c, j['job_id'])
        if nxt is None or nxt['status'] != 'waiting':
            continue
        # the wait counts from the latest change of the job or of any of its steps
        since = max([stamp(j['updated'])] + [stamp(x['updated']) for x in steps if x['updated']])
        if now - since > limit:
            out.append('NO-BEGIN job %s step %s' % (j['job_id'], nxt['step_seq']))
    # NO-RUN: a finished step that has no run row at all.
    for r in c.execute("SELECT job_id, step_id, step_seq FROM job_steps WHERE status IN ('done', 'waiting_approval') "
                       "AND NOT EXISTS (SELECT 1 FROM usage_runs u WHERE u.step_id = job_steps.step_id) ORDER BY step_id"):
        out.append('NO-RUN job %s step %s' % (r['job_id'], r['step_seq']))
    # ORPHAN-RUN: a run with no end whose step is not running (or whose step row is gone).
    for r in c.execute("SELECT r.run_id FROM usage_runs r LEFT JOIN job_steps s ON s.step_id = r.step_id "
                       "WHERE r.ended IS NULL AND (s.step_id IS NULL OR s.status != 'running') ORDER BY r.run_id"):
        out.append('ORPHAN-RUN run %s' % r['run_id'])
    return out


def run_audit():
    """Open staff.db read-only, print the problems, return the exit code (1 if any problem)."""
    path = staffdb.db_path()
    if not os.path.isfile(path):
        return 0
    c = sqlite3.connect('file:%s?mode=ro' % path, uri=True, timeout=30)
    c.row_factory = sqlite3.Row
    try:
        out = audit(c, time.time())
    finally:
        c.close()
    if out:
        print('\n'.join(out))
    return 1 if out else 0


def judge(c, job_id, validation_id, verdict, o):
    j = staffdb.job_row(c, job_id)
    staffdb.not_the_worker(c, job_id)
    judge_name = o.get('judge', '')
    if not judge_name:
        raise Refuse('--judge is needed')
    # a human may revise a verdict even after the job finished judging; a model may not reopen it
    reopening = j['status'] in ('done', 'failed')
    if j['status'] not in ('judging', 'waiting_approval') and not (reopening and judge_name == 'human'):
        raise Refuse('job %s is %s, not judging (only --judge human may revise it after done/failed)' % (job_id, j['status']))
    try:
        validation_id = int(validation_id)
    except (TypeError, ValueError):
        raise Refuse('bad requirement id: %r' % (validation_id,))
    v = c.execute('SELECT * FROM job_validations WHERE validation_id = ? AND job_id = ?',
                  (validation_id, job_id)).fetchone()
    if v is None:
        raise Refuse('no such requirement %s on job %s' % (validation_id, job_id))
    if verdict not in ('pass', 'fail'):
        raise Refuse('verdict must be pass or fail')
    reason = line(o.get('reason', ''), 500)
    c.execute('INSERT INTO verdicts (validation_id, judge, verdict, reason, at) VALUES (?, ?, ?, ?, ?)',
              (validation_id, judge_name, verdict, reason, staffdb.now()))
    # a human verdict is final; otherwise the latest verdict wins
    final = verdict
    if judge_name != 'human':
        human = c.execute("SELECT verdict FROM verdicts WHERE validation_id = ? AND judge = 'human' "
                          "ORDER BY verdict_id DESC LIMIT 1", (validation_id,)).fetchone()
        if human:
            final = human['verdict']
    status = 'passed' if final == 'pass' else 'failed'
    c.execute('UPDATE job_validations SET status = ?, updated = ? WHERE validation_id = ?',
              (status, staffdb.now(), validation_id))
    log(c, job_id, judge_name, 'judge', '%s: %s (%s)' % (verdict, v['requirement'], reason),
        'info' if verdict == 'pass' else 'warning', validation_id=validation_id)
    remaining = c.execute("SELECT COUNT(*) FROM job_validations WHERE job_id = ? AND status = 'open'",
                          (job_id,)).fetchone()[0]
    if remaining == 0:
        failed = c.execute("SELECT COUNT(*) FROM job_validations WHERE job_id = ? AND status = 'failed'",
                           (job_id,)).fetchone()[0]
        new_status = 'failed' if failed else 'done'
        c.execute('UPDATE jobs SET status = ?, time_finished = ?, updated = ? WHERE job_id = ?',
                  (new_status, staffdb.now(), staffdb.now(), job_id))
        return ['judged %s: %s' % (validation_id, status),
                'done: job %s is %s%s' % (job_id, new_status, '; record the score and close' if new_status == 'done' else '')]
    return ['judged %s: %s' % (validation_id, status), '%d requirement(s) still open' % remaining]


def close(c, job_id):
    j = staffdb.job_row(c, job_id)
    staffdb.not_the_worker(c, job_id)
    if j['status'] != 'done':
        raise Refuse('job %s is %s, not done' % (job_id, j['status']))
    if not c.execute('SELECT 1 FROM usage_runs WHERE job_id = ? AND quality IS NOT NULL', (job_id,)).fetchone():
        raise Refuse('no quality score: usage.py record %s 1-5' % job_id)
    c.execute("UPDATE jobs SET status = 'closed', updated = ? WHERE job_id = ?", (staffdb.now(), job_id))
    log(c, job_id, 'assistant', 'close', '', 'info')
    paths = [s['evidence'] for s in staffdb.steps_of(c, job_id) if s['evidence']]
    return ['closed %s' % job_id, staffdb.tokens_line(c, job_id)] + ['evidence: %s' % p for p in dict.fromkeys(paths)]


def main(a):
    cmd, rest = (a[0], a[1:]) if a else ('', [])
    if cmd not in ('dispatch', 'step_begin', 'step_complete', 'step_gate', 'step_reset', 'failover', 'list', 'audit', 'judge', 'close') or (not rest and cmd not in ('list', 'audit')):
        sys.stderr.write(__doc__)
        return 2
    if cmd == 'dispatch':
        opts = options(rest, ('agent', 'skill', 'type', 'difficulty', 'title', 'steps', 'requirements',
                              'model', 'private', 'status', 'assignment', 'job'))
        if 'job' not in opts:
            for k in ('agent', 'type', 'difficulty', 'title'):
                if not opts.get(k, '').strip():
                    raise Refuse('--%s is needed' % k)
        with staffdb.transaction() as c:
            out = dispatch(c, opts)
        print('\n'.join(out))
        return
    if cmd == 'audit':
        if rest:
            sys.stderr.write(__doc__)
            return 2
        return run_audit()
    if cmd == 'list':
        if rest:
            sys.stderr.write(__doc__)
            return 2
        with staffdb.transaction() as c:
            out = listing(c)
        print('\n'.join(out))
        return
    job_id, rest = staffdb.check_job_id(rest[0]), rest[1:]
    with staffdb.transaction() as c:
        if cmd == 'step_begin':
            out = begin(c, job_id, options(rest, ('quota',)))
        elif cmd == 'step_complete':
            out = complete(c, job_id, options(rest, ('note', 'evidence', 'quota'), ('note',)))
        elif cmd == 'step_gate' and rest[:1] in (['pass'], ['fail']):
            out = gate(c, job_id, rest[0], options(rest[1:], ('reason', 'amend')))
        elif cmd == 'step_reset':
            out = reset(c, job_id, options(rest, ('reason',), ('reason',)))
        elif cmd == 'failover':
            out = failover(c, job_id, options(rest, ('reason', 'until'), ('reason',)))
        elif cmd == 'judge' and len(rest) >= 2 and rest[1] in ('pass', 'fail'):
            out = judge(c, job_id, rest[0], rest[1], options(rest[2:], ('judge', 'reason')))
        elif cmd == 'close' and not rest:
            out = close(c, job_id)
        else:
            sys.stderr.write(__doc__)
            return 2
    print('\n'.join(out))


if __name__ == '__main__':
    staffdb.run_cli(main)
