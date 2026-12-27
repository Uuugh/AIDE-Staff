#!/usr/bin/env python3
"""Run one job from dispatch to close. staff.db hands out one step at a time.

assistant:
  run_job.py dispatch --agent A --skill S --type T --difficulty 0-5 --title TEXT --steps FILE
                   [--model M] [--private yes] [--status backlog] [--assignment TEXT]
  run_job.py dispatch --job JOB_ID --steps FILE [--model M] [--private yes]
                   (attach steps to an existing backlog job instead of creating a new one;
                   refuses if meta.depends_on names a job that is not yet done or closed)
  run_job.py step_gate JOB_ID pass
  run_job.py step_gate JOB_ID fail --reason TEXT [--amend TEXT]
  run_job.py step_reset JOB_ID --reason TEXT
      (a running, not-yet-completed step whose worker is gone: back to waiting, open run
      closed as outcome=stalled, session cleared. For a step already waiting_approval,
      use step_gate fail instead: it keeps the review and makes a redo.)
  run_job.py step_release JOB_ID --reason TEXT
      (a running step whose holder session is idle: its turn ended without step_complete. Back to waiting, with
      the reason in the new step row and in the history. Refuses a busy or unknown holder. Not limited by the 3 tries.)
  run_job.py failover JOB_ID --reason TEXT
      (the job's model failed: a running or waiting job only. Puts the model on cooldown,
      picks the next model, resets a running step, prints the new model and the launch prompt with the job's
      state so far. A model that failed in this job is never picked again for it. Refused while the model it
      moved to has not started a run.)
  run_job.py list
      (open jobs; a running step with no activity for 10 minutes is STALLED? with its failover command)
  run_job.py audit
      (read only: opens staff.db read-only and prints one line per problem; exit 1 if any.
      OPEN-RUN: a running step whose run has no end and is idle over the stall limit.
      NO-BEGIN: a running job with no running step and the next step waiting over the limit.
      NO-RUN: a done or waiting_approval step with no usage_runs row.
      ORPHAN-RUN: a run with no end whose step is not running.)
  run_job.py judge JOB_ID ID[,ID...] pass|fail --reason EVIDENCE [--step N] [--approved]
      (ID: a validation number or a requirement id such as R12. Only the reviewer holding the review step
      judges. The assistant judges only with --approved, after the user said yes, quoting the words in --reason.)
  run_job.py close JOB_ID
subagent (worker, then reviewer):
  run_job.py step_begin JOB_ID [--quota PCT_LEFT]
  run_job.py step_complete JOB_ID --note TEXT [--evidence PATH] [--quota PCT_LEFT]
STEPS FILE: one step per line; a line ending in [gate] waits for the assistant. # starts a comment.
The requirements are the ids of requirements.tsv that apply to --agent and --skill, plus the ids that
review.sh finds for the files the branch changed. Add a new requirement of the job to requirements.tsv first.
The review step is made at dispatch, after the last step, and starts when the last step is done. How it works:
aide-core-skill-staffdb/SKILL.md.
Exit: 0 ok, 1 refused or store error, 2 usage error.
A free model refuses a prompt with a secret or personal data.
"""
import calendar
import json
import os
import re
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
DEFAULT_REQUIREMENT = ('', 'Each step was done as asked, with evidence that a script can check.', 'judged')
REVIEW_SH = os.environ.get('AIDE_REVIEW_SH') or os.path.join(HERE, '..', '..', 'aide-reviewer-skill', 'scripts', 'review.sh')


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


def requirements_of(agent, skill_name):
    """The validation of a new job: the catch-all line, then the requirement ids that apply to its agent and skill."""
    return [DEFAULT_REQUIREMENT] + staffdb.requirement_rules(staffdb.job_targets(agent, skill_name))


def review_model_for(c, o, type_, difficulty, worker_model, private):
    """The reviewer is another model than the worker; usage.pick chooses it."""
    try:
        return usage.pick(c, type_, difficulty, private, exclude=[worker_model])[0]
    except Refuse as e:
        raise Refuse('no other model than %s is left for the reviewer: %s' % (worker_model, e))


def prompt(job_id, title, assignment='', state=()):
    """The launch prompt a worker is given. state: the job's state so far (job_state), so that a new worker
    starts from it and does not redo the done steps."""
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
        'Never run step_gate, judge or close: only the assistant does.'] + (
        ['This job was handed to you part way. The state so far is below. Do not redo a done step;',
         'continue the step named there, from the worktree it names.'] + list(state) if state else []))


def review_prompt(job_id, title):
    """What the reviewer is given, as dispatch gives the worker its prompt."""
    me = shlex.quote(os.path.join(HERE, 'run_job.py'))
    base = os.environ.get('AIDE_STATE_DIR')
    run = ('AIDE_STATE_DIR=%s ' % shlex.quote(base) if base else '') + 'python3 -I ' + me
    return '\n'.join([
        'Review of job %s: %s' % (job_id, title),
        'You are the reviewer. Change nothing. Run every command from the folder where the job branch is checked out.',
        '1. Run: %s step_begin %s   (it runs the linter and lists the ids to judge)' % (run, job_id),
        '2. For each listed id run: %s judge %s ID pass|fail --reason EVIDENCE' % (run, job_id),
        '   EVIDENCE is a file and line, or a command and its output. ID may be a list: R1,R2.',
        '   A fail may add --step N: the step to redo (default the last step).',
        '3. When no id is open, return what it printed, and stop.',
        'Never run step_gate, close or usage.py record. A script verdict is final for you.'])


def enter_judging(c, job_id, now):
    """All work steps are done. The job is judging and the review step may start: print the reviewer's model
    and prompt. A job with no review step and no requirements goes straight to done. Returns the status
    now set, and the lines to print."""
    j = staffdb.job_row(c, job_id)
    review = c.execute("SELECT 1 FROM job_steps WHERE job_id = ? AND role = 'review' AND status IN ('waiting', 'running')",
                       (job_id,)).fetchone()
    if review or staffdb.validations_of(c, job_id):
        c.execute("UPDATE jobs SET status = 'judging', updated = ? WHERE job_id = ?", (now, job_id))
        out = ['job %s is judging' % job_id]
        if review and j['review_model']:
            out += ['review model: %s' % j['review_model'], '--- reviewer prompt ---',
                    review_prompt(job_id, line(j['title'], 200))]
        return 'judging', out
    c.execute("UPDATE jobs SET status = 'done', time_finished = ?, updated = ? WHERE job_id = ?", (now, now, job_id))
    return 'done', ['job %s is done (no requirements to judge); record the score and close' % job_id]


def quota_of(o):
    return usage.pct(o['quota']) if 'quota' in o else None


MAIN_BRANCH = 'main'   # a job works on its own task branch, never on main (R243)


def git_out(cwd, *args):
    """Output lines of one read-only git command in cwd, or None when it fails. No optional locks: nothing is written."""
    try:
        p = subprocess.run(['git', '-C', cwd, '--no-optional-locks', *args], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return None
    return p.stdout.splitlines() if p.returncode == 0 else None


def where_am_i(cwd):
    """(worktree, branch) of cwd when cwd is a job's branch, not main; None otherwise."""
    top, br = git_out(cwd, 'rev-parse', '--show-toplevel'), git_out(cwd, 'rev-parse', '--abbrev-ref', 'HEAD')
    if not top or not br:
        return None
    branch = br[0].strip()
    if branch in ('', 'HEAD', MAIN_BRANCH):
        return None
    return top[0], branch


def remember_place(c, step_id):
    """Write the worktree and branch of this folder into the step's meta, so that a failover or a release can show
    the work so far. A folder on main is not recorded: a job never works there."""
    found = where_am_i(os.getcwd())
    if found is None:
        return
    row = c.execute('SELECT meta FROM job_steps WHERE step_id = ?', (step_id,)).fetchone()
    meta = json.loads(row['meta']) if row and row['meta'] else {}
    meta.update(worktree=found[0], branch=found[1])
    c.execute('UPDATE job_steps SET meta = ? WHERE step_id = ?', (json.dumps(meta), step_id))


def job_place(c, job_id):
    """(worktree, branch) that the job's latest step recorded, or None."""
    for r in c.execute('SELECT meta FROM job_steps WHERE job_id = ? ORDER BY step_id DESC', (job_id,)):
        meta = json.loads(r['meta']) if r['meta'] else {}
        if meta.get('worktree'):
            return meta['worktree'], meta.get('branch', '')
    return None


def git_block(title, lines):
    """A titled list of git lines, with the two plain answers: none, or git could not run."""
    if lines is None:
        return [title, '  git could not run here']
    return [title] + (['  ' + x for x in lines] or ['  none'])


def job_state(c, job_id):
    """The job so far, from staff.db and git, read only: where the work is, its commits and uncommitted files,
    each done step with its note and evidence, the step to continue with its reason, and the last failover."""
    out = ['state of job %s so far (read only):' % job_id]
    place = job_place(c, job_id)
    if place is None:
        out.append('worktree: none recorded (no step has run in a job branch)')
    else:
        wt, branch = place
        out.append('worktree: %s  branch: %s' % (wt, branch))
        if not os.path.isdir(wt):
            out.append('  the worktree folder is missing')
        else:
            out += git_block('commits on the branch (git log %s..HEAD):' % MAIN_BRANCH,
                             git_out(wt, 'log', '--format=%h %s', '%s..HEAD' % MAIN_BRANCH))
            out += git_block('uncommitted (git status --short):', git_out(wt, 'status', '--short'))
    # the latest done row of each work step: its note and evidence
    last_done = {}
    for r in staffdb.steps_of(c, job_id):
        if r['status'] == 'done' and r['role'] == 'work':
            last_done[r['step_seq']] = r
    out.append('done steps (do not redo them):')
    out += ['  step %d: %s%s' % (seq, line(r['output'], 300), ' [evidence: %s]' % r['evidence'] if r['evidence'] else '')
            for seq, r in sorted(last_done.items())] or ['  none']
    s = staffdb.current_step(c, job_id)
    if s is None:
        out.append('no step is open')
    else:
        out.append('continue this step %d [%s]: %s' % (s['step_seq'], s['role'], s['step']))
        if s['reason']:
            out.append('it failed before, reason: %s' % s['reason'])
    fo = c.execute("SELECT model, error FROM usage_runs WHERE job_id = ? AND outcome = 'failover' "
                   'ORDER BY run_id DESC LIMIT 1', (job_id,)).fetchone()
    if fo is not None:
        out.append('last failover: %s: %s' % (fo['model'], line(fo['error'], 300)))
    return out


def held_by_idle(job_id, s, outcome):
    """The refusal for a step held by a session whose turn has ended: the one way out is the release command."""
    return ('step %d is held by session %s, which is idle (last turn %s): the assistant releases it with '
            'step_release %s --reason TEXT' % (s['step_seq'], s['session_id'], outcome or 'ended', job_id))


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
    if 'requirements' in o:
        raise Refuse('--requirements is gone: the requirements are the ids of requirements.tsv for --agent and --skill; '
                     'add a new requirement of this job to requirements.tsv first (R180)')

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
        requirements = requirements_of(j['agent'], j['skill_name'])
        review_model = review_model_for(c, o, o.get('type') or j['type'], o.get('difficulty') or j['difficulty'],
                                        model, private == 'yes')
        now = staffdb.now()
        c.execute("UPDATE jobs SET status = 'waiting', model = ?, review_model = ?, time_start = ?, updated = ? WHERE job_id = ?",
                  (model, review_model, now, now, job_id))
        mark_private(c, job_id, private == 'yes')
        staffdb.add_steps(c, job_id, steps, requirements)
        log(c, job_id, 'assistant', 'activate', 'from backlog', 'info')
        out = ['job: %s' % job_id, 'agent: %s' % j['agent'], 'model: %s' % model, 'review model: %s' % review_model,
               '--- prompt ---',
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
    requirements = requirements_of(o['agent'], o.get('skill', 'none'))
    review_model = review_model_for(c, o, o['type'], o['difficulty'], model, private == 'yes')
    job_id = staffdb.create(c, o['title'], o['agent'], o.get('skill', 'none'), steps, requirements,
                             o['type'], o['difficulty'], model, assignment=o.get('assignment', ''),
                             review_model=review_model)
    mark_private(c, job_id, private == 'yes')
    out = ['job: %s' % job_id, 'agent: %s' % o['agent'], 'model: %s' % model, 'review model: %s' % review_model,
           '--- prompt ---',
           prompt(job_id, line(o['title'], 200), line(o.get('assignment', ''), 4000))]
    if usage.is_free(model):
        refuse_pii('\n'.join(out))
    return out


def begin(c, job_id, o):
    """Start the current step for a worker: refuse a step held by an idle session, record the run and the place of the work."""
    j = staffdb.job_row(c, job_id)
    if j['status'] not in ('waiting', 'running', 'judging'):
        raise Refuse('job %s is %s' % (job_id, j['status']))
    s = staffdb.current_step(c, job_id)
    if s is None:
        raise Refuse('job %s has no open step' % job_id)
    if s['status'] == 'waiting_approval':
        raise Refuse('step %d waits for the assistant' % s['step_seq'])
    if s['status'] == 'running' and s['session_id'] and s['session_id'] != staffdb.session():
        state, outcome = staffdb.holder_state(s['session_id'])
        if state == 'idle':   # the holder's turn ended without step_complete: a dead hold, released by the assistant
            raise Refuse(held_by_idle(job_id, s, outcome))
    if (s['role'] == 'review') != (j['status'] == 'judging'):
        raise Refuse('the review step starts after the last step is done' if s['role'] == 'review'
                     else 'job %s is judging; only the reviewer works now' % job_id)
    if s['role'] == 'review':
        return begin_review(c, job_id, j, s)
    out = ['step %d/%d%s: %s' % (s['step_seq'], len(set(r['step_seq'] for r in staffdb.steps_of(c, job_id) if r['role'] == 'work')),
                                  ' [gate]' if s['gate'] else '', s['step'])]
    if s['reason']:
        out.append('it failed before: %s' % s['reason'])
    if s['status'] == 'waiting':
        c.execute("UPDATE job_steps SET status = 'running', session_id = ?, updated = ? WHERE step_id = ?",
                  (staffdb.session(), staffdb.now(), s['step_id']))
        remember_place(c, s['step_id'])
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
    """Finish the running step with its note and evidence, or name the release for a step held by an idle session."""
    j = staffdb.job_row(c, job_id)
    if j['status'] != 'running':
        raise Refuse('job %s is %s' % (job_id, j['status']))
    s = staffdb.running_step(c, job_id)
    if s is None:
        raise Refuse('step is not running; run step_begin first')
    run = c.execute('SELECT session_id FROM usage_runs WHERE step_id = ? AND ended IS NULL', (s['step_id'],)).fetchone()
    if run and run['session_id'] and staffdb.session() and run['session_id'] != staffdb.session():
        state, outcome = staffdb.holder_state(run['session_id'])
        if state == 'idle':
            raise Refuse('another session works on this step, and it is idle (last turn %s): the assistant releases '
                         'it with step_release %s --reason TEXT' % (outcome or 'ended', job_id))
        raise Refuse('another session works on this step (%s): wait for it, or the assistant stops it with step_reset'
                     % state)
    note, evidence = line(o['note'], 500), line(o.get('evidence', ''), 500)
    if not note:
        raise Refuse('--note is empty')
    if evidence and not os.path.exists(evidence):
        raise Refuse('no such evidence: %s' % evidence)
    evidence = os.path.abspath(evidence) if evidence else ''
    now = staffdb.now()
    remember_place(c, s['step_id'])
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
    if nxt is None or nxt['role'] == 'review':
        _, lines_ = enter_judging(c, job_id, now)
        return ['done: all steps complete'] + lines_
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
        if nxt is None or nxt['role'] == 'review':
            _, lines_ = enter_judging(c, job_id, staffdb.now())
            return ['passed %s step %d' % (job_id, s['step_seq']), 'done: all steps complete'] + lines_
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
    """Stop a stalled running step: back to waiting with the reason, within the attempt limit."""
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
        raise Refuse('step %d already failed or reset %d times: use step_gate fail --amend, or ask the user; '
                     'if its holder session is idle, step_release %s --reason TEXT releases it' % (s['step_seq'], tries, job_id))
    redo_step(c, job_id, s, reason, 'stalled')
    return ['reset %s step %d' % (job_id, s['step_seq']), 'a worker may step_begin %s again' % job_id] + job_state(c, job_id)


def release(c, job_id, o):
    """Release a running step whose holder session is idle: its turn ended without step_complete, so no worker is
    left to finish it. Refuses a busy or unknown holder. The attempt limit does not apply here: the work of the dead
    holder is not an attempt the job chose. The reason is kept in the new step row and in the history."""
    j = staffdb.job_row(c, job_id)
    if j['status'] not in ('running', 'judging'):
        raise Refuse('job %s is %s: only a running or judging job has a held step' % (job_id, j['status']))
    s = staffdb.current_step(c, job_id)
    if s is None or s['status'] != 'running':
        raise Refuse('no running step of job %s to release' % job_id)
    holder = s['session_id'] or ''
    if not holder:
        raise Refuse('step %d has no holder session on record: nothing to release by session; use step_reset' % s['step_seq'])
    staffdb.not_the_worker(c, job_id, except_step_id=s['step_id'])
    reason = line(o.get('reason', ''), 300)
    if not reason:
        raise Refuse('--reason is needed')
    state, outcome = staffdb.holder_state(holder)
    if state == 'busy':
        raise Refuse('holder session %s is busy: it still works on step %d; wait for it' % (holder, s['step_seq']))
    if state == 'unknown':
        raise Refuse('cannot tell whether holder session %s is gone: OpenCode has no turn record for it' % holder)
    text = line('released: holder session %s is idle (last turn %s): %s' % (holder, outcome or 'ended', reason), 500)
    redo_step(c, job_id, s, text, 'released', event='release')
    return ['released %s step %d' % (job_id, s['step_seq']), 'a worker may step_begin %s again' % job_id] + job_state(c, job_id)


def redo_step(c, job_id, s, reason, outcome, event='reset'):
    """Close the open run of a running step with OUTCOME, reject the step and make a new waiting
    row for it, with the reason in that row. The job goes back to waiting, or to judging for the review
    step. Shared by step_reset, failover and step_release."""
    now = staffdb.now()
    c.execute('UPDATE usage_runs SET ended = ?, outcome = ?, error = ? WHERE step_id = ? AND ended IS NULL',
              (now, outcome, reason if outcome != 'stalled' else '', s['step_id']))
    c.execute("UPDATE job_steps SET status = 'rejected' WHERE step_id = ?", (s['step_id'],))
    c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, redo_of_step_id, reason, updated, role) '
              'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
              (job_id, s['step_seq'], s['step'], s['gate'], 'waiting', s['step_id'], reason, now, s['role']))
    back = 'judging' if s['role'] == 'review' else 'waiting'
    c.execute('UPDATE jobs SET status = ?, updated = ? WHERE job_id = ?', (back, now, job_id))
    log(c, job_id, 'assistant', event, '%d: %s' % (s['step_seq'], reason), 'warning', step_id=s['step_id'])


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
    # A job moved by a failover to a model that has not started a run yet is not failed again: the failure
    # was not that model's, and a second move on the same step only burns another model (Job 215: haiku).
    moved = c.execute("SELECT run_id FROM usage_runs WHERE job_id = ? AND outcome = 'failover' "
                      'ORDER BY run_id DESC LIMIT 1', (job_id,)).fetchone()
    if moved is not None and not c.execute('SELECT 1 FROM usage_runs WHERE job_id = ? AND model = ? AND run_id > ? '
                                           "AND outcome IS NOT 'failover'", (job_id, j['model'], moved['run_id'])).fetchone():
        raise Refuse('job %s was moved to %s by a failover, and %s has not started a run: do not fail over again. '
                     'Launch the prompt that the failover printed, on %s; its step_begin starts the run.\n'
                     '--- prompt ---\n%s' % (job_id, j['model'], j['model'], j['model'],
                                            prompt(job_id, line(j['title'], 200), line(j['assignment'], 4000),
                                                   job_state(c, job_id))))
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
           prompt(job_id, line(j['title'], 200), line(j['assignment'], 4000), job_state(c, job_id))]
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


def set_validation(c, v, verdict, judge_name, role, reason):
    """Write one verdict on one validation row and set the row's status from it."""
    c.execute('INSERT INTO verdicts (validation_id, judge, verdict, reason, at, judge_role) VALUES (?, ?, ?, ?, ?, ?)',
              (v['validation_id'], judge_name, verdict, reason, staffdb.now(), role))
    c.execute('UPDATE job_validations SET status = ?, updated = ? WHERE validation_id = ?',
              ('passed' if verdict == 'pass' else 'failed', staffdb.now(), v['validation_id']))
    log(c, v['job_id'], role, 'judge', '%s: %s %s (%s)' % (verdict, v['requirement_id'], v['requirement'], reason),
        'info' if verdict == 'pass' else 'warning', validation_id=v['validation_id'])


def judgeable(v):
    """True when review.sh left this requirement to the reviewer (it flagged it JUDGE, or it is the catch-all)."""
    try:
        return bool(json.loads(v['meta'] or '{}').get('judge'))
    except ValueError:
        return False


def run_review(c, job_id):
    """Run review.sh (the linter first, R207) on the files the branch changed. A FAIL or PASS of the linter
    is the verdict of the script. A JUDGE id stays open for the reviewer. Returns the lines to print."""
    top, files = staffdb.changed_files(os.getcwd())
    out = []
    state = {}
    if files:
        p = subprocess.run(['sh', REVIEW_SH, '--root', top, '--verbose'] + files, capture_output=True, text=True, cwd=top)
        for ln in p.stdout.splitlines():
            m = re.match(r'^(FAIL|PASS|JUDGE) (R\d+)\b(.*)$', ln)
            if m:
                st = state.setdefault(m.group(2), {'FAIL': [], 'PASS': 0, 'JUDGE': 0})
                if m.group(1) == 'FAIL':
                    st['FAIL'].append(m.group(3).strip(': '))
                else:
                    st[m.group(1)] += 1
            elif ln.startswith(('NOCHECK', 'result=', 'NOTE')):
                out.append(ln)
        out.insert(0, 'review.sh on %d changed file(s)' % len(files))
    else:
        out.append('no changed file found (the job branch against main): only the catch-all requirement is judged')
    c.execute("UPDATE job_validations SET status = 'open', meta = NULL, updated = ? WHERE job_id = ?", (staffdb.now(), job_id))
    rows = {v['requirement_id']: v for v in staffdb.validations_of(c, job_id)}
    for rid in state:
        if rid not in rows:
            kind = 'judged' if state[rid]['JUDGE'] and not state[rid]['FAIL'] and not state[rid]['PASS'] else 'mechanical'
            c.execute('INSERT INTO job_validations (job_id, requirement, kind, requirement_id, status, updated) '
                      "VALUES (?, ?, ?, ?, 'open', ?)", (job_id, line(staffdb.requirement_text(rid) or rid), kind, rid, staffdb.now()))
    for v in staffdb.validations_of(c, job_id):
        st = state.get(v['requirement_id'])
        if v['requirement_id'] == '':
            c.execute('UPDATE job_validations SET meta = ? WHERE validation_id = ?', (json.dumps({'judge': 1}), v['validation_id']))
        elif st is None:
            c.execute("UPDATE job_validations SET status = 'dropped', updated = ? WHERE validation_id = ?",
                      (staffdb.now(), v['validation_id']))
        elif st['FAIL']:
            set_validation(c, v, 'fail', 'review.sh', 'script', line('; '.join(st['FAIL']), 500))
        elif st['JUDGE']:
            c.execute('UPDATE job_validations SET meta = ? WHERE validation_id = ?', (json.dumps({'judge': 1}), v['validation_id']))
        else:
            set_validation(c, v, 'pass', 'review.sh', 'script', 'check passed')
    return out


def open_lines(c, job_id):
    """The requirements still open for the reviewer, one line each."""
    rows = [v for v in staffdb.validations_of(c, job_id) if v['status'] == 'open']
    return ['%d requirement(s) to judge:' % len(rows)] + [
        '  %d %s %s' % (v['validation_id'], v['requirement_id'] or '-', line(v['requirement'], 110)) for v in rows]


def begin_review(c, job_id, j, s):
    """Start the review step: record the reviewer's session and run, run the linter, list what is open."""
    staffdb.not_the_worker(c, job_id, work_only=True)   # whoever worked a step of this job cannot review it
    out = ['step %d [review]: %s' % (s['step_seq'], s['step'])]
    if s['status'] == 'waiting':
        model = j['review_model'] or j['model']
        c.execute("UPDATE job_steps SET status = 'running', session_id = ?, updated = ? WHERE step_id = ?",
                  (staffdb.session(), staffdb.now(), s['step_id']))
        c.execute('INSERT INTO usage_runs (step_id, job_id, provider, model, type, difficulty, started, session_id, tok_start) '
                  'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)', (s['step_id'], job_id, model.split('/', 1)[0], model, j['type'],
                                                       j['difficulty'], staffdb.now(), staffdb.session(), staffdb.token_count()))
        log(c, job_id, 'reviewer', 'begin', str(s['step_seq']), 'info', step_id=s['step_id'])
        out += run_review(c, job_id)
        if not [v for v in staffdb.validations_of(c, job_id) if v['status'] == 'open']:
            out += finish_review(c, job_id)
            return out
    return out + open_lines(c, job_id)


def finish_review(c, job_id):
    """Every requirement has a verdict. All passed: the job is done. A fail: the last step (or the one the reviewer
    named) is redone in this same job, and the review step is made again behind it. After MAX_TRIES the job is failed."""
    now = staffdb.now()
    j = staffdb.job_row(c, job_id)
    rev = c.execute("SELECT * FROM job_steps WHERE job_id = ? AND role = 'review' ORDER BY step_id DESC LIMIT 1", (job_id,)).fetchone()
    bad = [v for v in staffdb.validations_of(c, job_id) if v['status'] == 'failed']
    if rev is not None:
        c.execute('UPDATE usage_runs SET ended = COALESCE(ended, ?), tok_end = COALESCE(tok_end, ?) WHERE step_id = ?',
                  (now, staffdb.token_count(), rev['step_id']))
    if not bad:
        if rev is not None:
            c.execute("UPDATE job_steps SET status = 'done', updated = ? WHERE step_id = ?", (now, rev['step_id']))
        c.execute("UPDATE jobs SET status = 'done', time_finished = ?, updated = ? WHERE job_id = ?", (now, now, job_id))
        return ['done: job %s is done; record the score and close' % job_id]
    try:
        meta = json.loads(j['meta'] or '{}')
    except ValueError:
        meta = {}
    works = [r['step_seq'] for r in staffdb.steps_of(c, job_id) if r['role'] == 'work']
    seq = meta.pop('redo_step', None) or (max(works) if works else None)
    why = line('failed: ' + '; '.join('%s' % (v['requirement_id'] or v['requirement']) for v in bad), 500)
    tries = c.execute("SELECT COUNT(*) FROM job_steps WHERE job_id = ? AND step_seq = ?", (job_id, seq)).fetchone()[0] if seq else 0
    if rev is None or seq is None or tries >= MAX_TRIES:
        c.execute("UPDATE jobs SET status = 'failed', time_finished = ?, updated = ?, meta = ? WHERE job_id = ?",
                  (now, now, json.dumps(meta), job_id))
        return ['done: job %s failed review (%s); step %s was tried %d times: ask the user' % (job_id, why, seq, tries)]
    last = c.execute('SELECT * FROM job_steps WHERE job_id = ? AND step_seq = ? ORDER BY step_id DESC LIMIT 1', (job_id, seq)).fetchone()
    c.execute("UPDATE job_steps SET status = 'rejected' WHERE job_id = ? AND step_seq = ? AND status = 'done'", (job_id, seq))
    c.execute("UPDATE job_steps SET status = 'rejected', updated = ? WHERE step_id = ?", (now, rev['step_id']))
    c.execute('INSERT INTO job_steps (job_id, step_seq, step, gate, status, redo_of_step_id, reason, updated) '
              "VALUES (?, ?, ?, ?, 'waiting', ?, ?, ?)", (job_id, seq, last['step'], last['gate'], last['step_id'], why, now))
    c.execute("INSERT INTO job_steps (job_id, step_seq, step, gate, status, role, redo_of_step_id, updated) "
              "VALUES (?, ?, ?, 0, 'waiting', 'review', ?, ?)", (job_id, rev['step_seq'], rev['step'], rev['step_id'], now))
    c.execute("UPDATE job_validations SET status = 'open', meta = NULL, updated = ? WHERE job_id = ? AND status != 'dropped'", (now, job_id))
    c.execute("UPDATE jobs SET status = 'running', meta = ?, updated = ? WHERE job_id = ?", (json.dumps(meta), now, job_id))
    log(c, job_id, 'assistant', 'review-fail', '%d: %s' % (seq, why), 'warning')
    return ['done: review failed (%s); step %d is redone in job %s' % (why, seq, job_id),
            'resume the worker: step_begin %s' % job_id]


def resolve_ids(c, job_id, ref):
    """Validation rows named by a list of validation numbers or requirement ids (R12)."""
    out = []
    for tok in [t.strip() for t in str(ref).split(',') if t.strip()]:
        if tok.isdigit():
            v = c.execute('SELECT * FROM job_validations WHERE validation_id = ? AND job_id = ?', (int(tok), job_id)).fetchone()
        elif re.match(r'^R\d+$', tok):
            v = c.execute('SELECT * FROM job_validations WHERE requirement_id = ? AND job_id = ?', (tok, job_id)).fetchone()
        else:
            raise Refuse('bad requirement id: %r' % tok)
        if v is None:
            raise Refuse('no such requirement %s on job %s' % (tok, job_id))
        out.append(v)
    if not out:
        raise Refuse('bad requirement id: %r' % (ref,))
    return out


def judge(c, job_id, ref, verdict, o, approved):
    """A verdict on requirements of a job. The judge is never typed: the reviewer who holds the running review
    step is the reviewer; anyone else is the assistant, and only with --approved (the user said yes, R158)."""
    j = staffdb.job_row(c, job_id)
    if verdict not in ('pass', 'fail'):
        raise Refuse('verdict must be pass or fail')
    reason = line(o.get('reason', ''), 500)
    if not reason:
        raise Refuse('--reason is needed: the evidence (R208), or with --approved the words of the user')
    if 'step' in o and verdict != 'fail':
        raise Refuse('--step goes with fail')
    rev = c.execute("SELECT * FROM job_steps WHERE job_id = ? AND role = 'review' ORDER BY step_id DESC LIMIT 1", (job_id,)).fetchone()
    if approved:
        staffdb.not_the_worker(c, job_id)
        role, name = 'assistant', 'assistant'
        if j['status'] not in ('judging', 'done', 'failed'):
            raise Refuse('job %s is %s, not judging' % (job_id, j['status']))
    else:
        if not (rev is not None and rev['status'] == 'running' and rev['session_id'] == staffdb.session()):
            raise Refuse('only the reviewer who started the review step judges; the assistant needs --approved after '
                         'the user said yes (R158), with the words of the user in --reason')
        staffdb.not_the_worker(c, job_id, work_only=True)
        if j['status'] != 'judging':
            raise Refuse('job %s is %s, not judging' % (job_id, j['status']))
        role, name = 'reviewer', j['review_model'] or 'reviewer'
    rows = resolve_ids(c, job_id, ref)
    for v in rows:
        if not approved and not (v['status'] == 'open' and judgeable(v)):
            raise Refuse('requirement %s is %s: a script or an earlier verdict decided it; only --approved overrules it'
                         % (v['requirement_id'] or v['validation_id'], v['status']))
    if 'step' in o:
        works = [r['step_seq'] for r in staffdb.steps_of(c, job_id) if r['role'] == 'work']
        if not o['step'].isdigit() or int(o['step']) not in works:
            raise Refuse('--step %s is not a step of job %s' % (o['step'], job_id))
        meta = json.loads(j['meta'] or '{}')
        meta['redo_step'] = int(o['step'])
        c.execute('UPDATE jobs SET meta = ? WHERE job_id = ?', (json.dumps(meta), job_id))
    for v in rows:
        set_validation(c, v, verdict, name, role, reason)
    out = ['judged %s: %s' % (','.join(str(v['validation_id']) for v in rows), 'passed' if verdict == 'pass' else 'failed')]
    remaining = c.execute("SELECT COUNT(*) FROM job_validations WHERE job_id = ? AND status = 'open'", (job_id,)).fetchone()[0]
    if j['status'] in ('done', 'failed'):   # the user overruled a finished job: only the status follows the verdicts
        failed = c.execute("SELECT COUNT(*) FROM job_validations WHERE job_id = ? AND status = 'failed'", (job_id,)).fetchone()[0]
        c.execute('UPDATE jobs SET status = ?, updated = ? WHERE job_id = ?', ('failed' if failed else 'done', staffdb.now(), job_id))
        return out + ['job %s is %s' % (job_id, 'failed' if failed else 'done')]
    if remaining == 0:
        return out + finish_review(c, job_id)
    return out + ['%d requirement(s) still open' % remaining]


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
    """Read the command and its options, then run it inside one staff.db transaction."""
    cmd, rest = (a[0], a[1:]) if a else ('', [])
    if cmd not in ('dispatch', 'step_begin', 'step_complete', 'step_gate', 'step_reset', 'step_release', 'failover',
                   'list', 'audit', 'judge', 'close') or (not rest and cmd not in ('list', 'audit')):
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
        elif cmd == 'step_release':
            out = release(c, job_id, options(rest, ('reason',), ('reason',)))
        elif cmd == 'failover':
            out = failover(c, job_id, options(rest, ('reason', 'until'), ('reason',)))
        elif cmd == 'judge' and len(rest) >= 2 and rest[1] in ('pass', 'fail'):
            flags = [x for x in rest[2:] if x != '--approved']
            out = judge(c, job_id, rest[0], rest[1], options(flags, ('reason', 'step')), len(flags) != len(rest[2:]))
        elif cmd == 'close' and not rest:
            out = close(c, job_id)
        else:
            sys.stderr.write(__doc__)
            return 2
    print('\n'.join(out))


if __name__ == '__main__':
    staffdb.run_cli(main)
