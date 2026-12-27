#!/usr/bin/env python3
"""Known results and attacks for run_job.py / staffdb_v2.py / usage.py. Run: sh test-run-job.sh"""
import datetime
import os
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SKILLS = os.path.join(HERE, '..', '..')
TOOLS = {n: os.path.join(SKILLS, 'aide-core-skill-%s' % d, 'scripts', f)
         for n, d, f in (('job', 'run-job', 'run_job.py'), ('usage', 'usage', 'usage.py'), ('staffdb', 'staffdb', 'staffdb_v2.py'))}
failed, passed = [], 0
tmp = tempfile.mkdtemp()
env = dict(os.environ, AIDE_STATE_DIR=os.path.join(tmp, 'state'), AIDE_OPENCODE_DB=os.path.join(tmp, 'oc.db'))
env.pop('OPENCODE_SESSION_ID', None)
# A scratch git repo whose branch changed one file: the review step lists the changed files of the cwd branch.
repo = os.path.join(tmp, 'repo')
os.makedirs(repo)
for g in (['init', '-q', '-b', 'main'], ['config', 'user.email', 't@t.invalid'], ['config', 'user.name', 't']):
    subprocess.run(['git', '-C', repo, *g], check=True)
open(os.path.join(repo, 'f.txt'), 'w').write('one\n')
subprocess.run(['git', '-C', repo, 'add', '.'], check=True)
subprocess.run(['git', '-C', repo, 'commit', '-qm', 'one'], check=True)
subprocess.run(['git', '-C', repo, 'checkout', '-q', '-b', 'job'], check=True)   # scratch repo only
open(os.path.join(repo, 'f.txt'), 'w').write('two\n')
# Stub requirements.sh: two rules for the agent coder. Stub review.sh: prints the file REVIEW_STUB_OUT.
STUB_REQ = os.path.join(tmp, 'requirements.sh')
open(STUB_REQ, 'w').write('''case $1 in
  list) [ "$3" = coder ] && printf 'R901 [coder] f.txt exists\\nR902 [coder] Looks clean\\n' ;;
  checks) printf 'R901\\tskill/x\\nR902\\t\\n' ;;
  show) printf 'text: rule %s\\n' "$2" ;;
esac
''')
STUB_REVIEW = os.path.join(tmp, 'review.sh')
open(STUB_REVIEW, 'w').write('cat "$REVIEW_STUB_OUT"\n')
env['AIDE_REQUIREMENTS_SH'] = STUB_REQ
env['AIDE_REVIEW_SH'] = STUB_REVIEW
env['REVIEW_STUB_OUT'] = os.path.join(tmp, 'review-out.txt')


def review_says(text):
    """Set what the stub review.sh prints for the next review."""
    open(env['REVIEW_STUB_OUT'], 'w').write(text)


review_says('PASS R901 f.txt\nPASS R902 f.txt\n')


def run(tool, *args, sid=None):
    e = dict(env)
    if sid is not None:
        e['OPENCODE_SESSION_ID'] = sid
    p = subprocess.run([sys.executable, '-I', TOOLS.get(tool, tool), *args], env=e, capture_output=True, text=True, cwd=repo)
    return p.returncode, p.stdout + p.stderr


def expect(name, code, text, tool, *args, sid=None):
    global passed
    got, out = run(tool, *args, sid=sid)
    if got == code and text in out and 'Traceback' not in out:
        passed += 1
    else:
        failed.append('%s: exit %d want %d, want %r in: %s' % (name, got, code, text, out.strip()[-600:]))
    return out


def write(name, text):
    path = os.path.join(tmp, name)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    return path


def sql(q):
    c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
    try:
        return c.execute(q).fetchall()
    finally:
        c.close()


steps = write('steps.txt', '# comment\nWrite a.txt\nWrite b.txt [gate]\nWrite c.txt\n')
evid = write('a.txt', 'x')


def rung(model, after='none', note='', use='any', cost='cost'):
    return '| 1 | `%s` | %s | %s | %s | %s |\n' % (model, use, cost, note, after)


env['AIDE_MODELS_FILE'] = fixed = write('ladder.md', rung('claude-agent/haiku#low') + rung('claude-agent/sonnet#low')
    + rung('google/gemini-3.5-flash-lite#low', note='500 RPD', cost='free tier') + rung('google/gemini-3.8-flash#low', note='20 RPD', cost='free tier'))


def dispatch(**o):
    d = dict(agent='coder', type='code', difficulty='2', title='Demo', steps=steps,
              model='claude-agent/sonnet')
    d.update(o)
    return ['dispatch'] + [x for k, v in d.items() for x in ('--' + k, v)]


# --- dispatch ---
out = expect('dispatch', 0, 'model: claude-agent/sonnet', 'job', *dispatch())
assert_hidden = 'Write b.txt' not in out.split('--- prompt ---')[0]
failed += [] if assert_hidden else ['dispatch leaks the step list before the prompt section']
failed += [] if sql("SELECT cleared FROM job_dashboard WHERE job_id=1") == [(0,)] else ['no dashboard row']
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=1") == [(4,)] else ['wrong step count: 3 steps and the review step']
failed += [] if sql("SELECT step_seq, role, status FROM job_steps WHERE job_id=1 AND role='review'") == [(4, 'review', 'waiting')] else ['no review step after the last step']
failed += [] if sql("SELECT requirement_id FROM job_validations WHERE job_id=1 ORDER BY validation_id") == [('',), ('R901',), ('R902',)] else ['requirements are not the ids of the agent']
failed += [] if sql("SELECT kind FROM job_validations WHERE job_id=1 ORDER BY validation_id") == [('judged',), ('mechanical',), ('judged',)] else ['kind does not follow the check column']
out2 = [r[0] for r in sql("SELECT model, review_model FROM jobs WHERE job_id=1")]
failed += [] if sql("SELECT review_model != '' AND review_model != model FROM jobs WHERE job_id=1") == [(1,)] else ['the reviewer model is not another model than the worker']
expect('--requirements is gone', 1, 'requirements.tsv', 'job', *dispatch(title='old', requirements='/x'))

for bad in ('6', '-1', '2.5', '', 'x', '02'):
    expect('difficulty %r' % bad, 1, '', 'job', *dispatch(difficulty=bad, title='bad%s' % bad))
expect('empty steps', 1, 'at least one', 'job', *dispatch(steps=write('empty.txt', '# only\n\n'), title='e1'))
expect('missing file', 1, 'store error', 'job', *dispatch(steps='/no/such', title='e2'))
failed += [] if sql("SELECT COUNT(*) FROM jobs") == [(1,)] else ['a refused dispatch left rows']
failed += [] if sql("SELECT COUNT(*) FROM job_dashboard") == [(1,)] else ['a refused dispatch left a dashboard row']

# --- order: nothing out of turn ---
expect('complete before begin', 1, 'job 1 is waiting', 'job', 'step_complete', '1', '--note', 'n')
expect('gate before work', 1, 'no step of job', 'job', 'step_gate', '1', 'pass')
expect('close early', 1, 'not done', 'job', 'close', '1')
expect('score early', 1, 'after it is done', 'usage', 'record', '1', '5')
expect('unknown job', 1, 'no such job', 'job', 'step_begin', '999')
expect('bad job id', 1, 'bad job id', 'job', 'step_begin', 'nope')

out = expect('begin 1', 0, 'step 1/3: Write a.txt', 'job', 'step_begin', '1', '--quota', '50')
expect('begin again', 0, 'step 1/3', 'job', 'step_begin', '1', '--quota', '50')
failed += [] if sql("SELECT COUNT(*) FROM usage_runs WHERE job_id=1") == [(1,)] else ['repeated begin started a second run']
expect('bad quota', 1, 'percent', 'job', 'step_complete', '1', '--note', 'n', '--quota', 'nan')
expect('empty note', 1, '--note', 'job', 'step_complete', '1', '--note', '   ')
expect('false evidence', 1, 'no such evidence', 'job', 'step_complete', '1', '--note', 'n', '--evidence', '/no')
expect('complete 1', 0, 'continue', 'job', 'step_complete', '1', '--note', "it's\ndone; DROP", '--evidence', evid, '--quota', '48')
expect('double complete', 1, 'run step_begin first', 'job', 'step_complete', '1', '--note', 'again')

# --- self-approval: the session that worked a step cannot gate/judge/close/score it ---
expect('begin 2 as worker', 0, 'step 2/3 [gate]', 'job', 'step_begin', '1', sid='ses_worker1')
expect('complete 2 as worker', 0, 'wait:', 'job', 'step_complete', '1', '--note', 'b done', sid='ses_worker1')
expect('same session cannot gate', 1, 'only the assistant', 'job', 'step_gate', '1', 'pass', sid='ses_worker1')
expect('assistant (no session) can gate', 0, 'passed 1 step 2', 'job', 'step_gate', '1', 'pass')
expect('begin 3', 0, 'step 3/3: Write c.txt', 'job', 'step_begin', '1')
out = expect('complete 3: job judging, reviewer prompt printed', 0, 'is judging', 'job', 'step_complete', '1', '--note', 'c done')
failed += [] if 'Review of job 1' in out and 'review model:' in out and 'step_begin 1' in out else ['no reviewer prompt: ' + out]

# --- the review: reviewer prompt, script verdicts, who may judge, a fail goes back in the same job ---
review_says('FAIL R901 f.txt: missing\nJUDGE R902: Looks clean\nresult=fail\n')
expect('a worker session cannot be the reviewer', 1, 'this session worked on job 1', 'job', 'step_begin', '1', sid='ses_worker1')
out = expect('reviewer begins: linter first', 0, 'step 4 [review]', 'job', 'step_begin', '1', sid='ses_rev1')
failed += [] if 'review.sh on 1 changed file' in out and '2 requirement(s) to judge' in out else ['review output: ' + out]
failed += [] if sql("SELECT judge, judge_role, verdict FROM verdicts WHERE validation_id=2") == [('review.sh', 'script', 'fail')] else ['script verdict missing']
dflt = sql("SELECT validation_id FROM job_validations WHERE job_id=1 AND requirement_id=''")[0][0]
expect('judge has no --judge any more', 1, 'bad option', 'job', 'judge', '1', 'R902', 'pass', '--judge', 'human', '--reason', 'x', sid='ses_rev1')
expect('the worker session cannot judge', 1, 'only the reviewer', 'job', 'judge', '1', 'R902', 'pass', '--reason', 'x', sid='ses_worker1')
expect('the assistant cannot judge without --approved', 1, 'needs --approved', 'job', 'judge', '1', 'R902', 'pass', '--reason', 'x')
expect('--approved needs the words of the user', 1, '--reason is needed', 'job', 'judge', '1', 'R902', 'pass', '--approved')
expect('another session is not the reviewer', 1, 'only the reviewer', 'job', 'judge', '1', 'R902', 'pass', '--reason', 'x', sid='ses_other')
expect('reviewer needs evidence', 1, '--reason is needed', 'job', 'judge', '1', 'R902', 'pass', sid='ses_rev1')
expect('reviewer cannot overturn a script verdict', 1, 'only --approved overrules', 'job', 'judge', '1', 'R901', 'pass', '--reason', 'x', sid='ses_rev1')
expect('a bad id is refused', 1, 'bad requirement id', 'job', 'judge', '1', 'notanumber', 'pass', '--reason', 'x', sid='ses_rev1')
expect('--step goes with fail', 1, '--step goes with fail', 'job', 'judge', '1', 'R902', 'pass', '--reason', 'x', '--step', '2', sid='ses_rev1')
expect('--step must be a work step', 1, 'not a step of job', 'job', 'judge', '1', 'R902', 'fail', '--reason', 'x', '--step', '4', sid='ses_rev1')
expect('reviewer judges one id', 0, 'still open', 'job', 'judge', '1', 'R902', 'pass', '--reason', 'f.txt line 1 reads clean', sid='ses_rev1')
expect('reviewer fails the last id and names step 2', 0, 'step 2 is redone in job 1', 'job', 'judge', '1', str(dflt), 'fail',
       '--reason', 'a.txt is empty', '--step', '2', sid='ses_rev1')
failed += [] if sql("SELECT COUNT(*) FROM jobs") == [(1,)] else ['the failed review made a new job']
failed += [] if sql("SELECT status FROM jobs WHERE job_id=1") == [('running',)] else ['the job did not go back to running']
failed += [] if sql("SELECT status FROM job_steps WHERE job_id=1 AND step_seq=2 ORDER BY step_id") == [('rejected',), ('waiting',)] else ['step 2 was not redone']
failed += [] if sql("SELECT status FROM job_steps WHERE job_id=1 AND step_seq=3 ORDER BY step_id") == [('done',)] else ['step 3 was touched']
failed += [] if sql("SELECT status FROM job_steps WHERE job_id=1 AND role='review' ORDER BY step_id") == [('rejected',), ('waiting',)] else ['review step not made again']
failed += [] if sql("SELECT judge_role FROM verdicts WHERE verdict_id IN (SELECT MAX(verdict_id) FROM verdicts GROUP BY validation_id) ORDER BY validation_id") == [('reviewer',), ('script',), ('reviewer',)] else ['judge roles wrong: %r' % (sql("SELECT judge_role FROM verdicts"),)]
expect('redo shows the failed ids', 0, 'it failed before: failed:', 'job', 'step_begin', '1', sid='ses_worker2')
expect('redo step 2 completes (a gate)', 0, 'wait:', 'job', 'step_complete', '1', '--note', 'b again', sid='ses_worker2')
expect('assistant gates the redo', 0, 'is judging', 'job', 'step_gate', '1', 'pass')
review_says('PASS R901 f.txt\nJUDGE R902: Looks clean\n')
expect('reviewer begins again', 0, 'step 4 [review]', 'job', 'step_begin', '1', sid='ses_rev2')
expect('a fail with MAX_TRIES left works; all pass finishes the job', 0, 'job 1 is done', 'job', 'judge', '1', 'R902,%d' % dflt, 'pass',
       '--reason', 'f.txt line 1; steps done', sid='ses_rev2')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=1") == [('done',)] else ['job did not reach done']
expect('reviewer cannot reopen a done job', 1, 'only the reviewer who started', 'job', 'judge', '1', 'R902', 'fail', '--reason', 'x', sid='ses_rev2')
expect('the user overrules through the assistant', 0, 'job 1 is failed', 'job', 'judge', '1', 'R902', 'fail', '--approved', '--reason', 'user said: no, it is not clean')
failed += [] if sql("SELECT judge, judge_role FROM verdicts ORDER BY verdict_id DESC LIMIT 1") == [('assistant', 'assistant')] else ['user verdict not recorded as the assistant']
expect('and back', 0, 'job 1 is done', 'job', 'judge', '1', 'R902', 'pass', '--approved', '--reason', 'user said: yes')
failed += [] if sql("SELECT COUNT(*) FROM verdicts WHERE judge_role='human'") == [(0,)] else ['a human verdict was written']
review_says('PASS R901 f.txt\nPASS R902 f.txt\n')

# --- redo path on a fresh job: step_gate fail creates a new row, keeps the old ---
out = expect('dispatch 2', 0, 'job: 2', 'job', *dispatch(title='Redo'))
run('job', 'step_begin', '2'); run('job', 'step_complete', '2', '--note', 'a done')
run('job', 'step_begin', '2'); run('job', 'step_complete', '2', '--note', 'bad b')
expect('gate fail needs reason', 1, '--reason is needed', 'job', 'step_gate', '2', 'fail')
expect('gate fail', 0, 'redo created', 'job', 'step_gate', '2', 'fail', '--reason', 'not good enough')
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=2 AND step_seq=2") == [(2,)] else ['no redo row created']
failed += [] if sql("SELECT status FROM job_steps WHERE job_id=2 AND step_seq=2 ORDER BY step_id LIMIT 1") == [('rejected',)] else ['old attempt not marked rejected']
expect('begin after redo', 0, 'step 2/3 [gate]', 'job', 'step_begin', '2')
expect('redo shows old reason', 0, 'it failed before: not good enough', 'job', 'step_begin', '2')

# MAX_TRIES: fail the same step body repeatedly (2 rows exist already: original + 1 redo)
run('job', 'step_complete', '2', '--note', 'still bad')
expect('2nd redo (tries=2, under max)', 0, 'redo created', 'job', 'step_gate', '2', 'fail', '--reason', 'try 1')
run('job', 'step_begin', '2'); run('job', 'step_complete', '2', '--note', 'still bad')
expect('max tries', 1, 'failed 3 times', 'job', 'step_gate', '2', 'fail', '--reason', 'try 2')

# --- backlog: a job with no steps yet ---
expect('backlog dispatch', 0, 'status: backlog', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
       '--difficulty', '1', '--title', 'Later', '--status', 'backlog')
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=(SELECT job_id FROM jobs WHERE title='Later')") == [(0,)] else ['backlog job got steps']

# --- private never a free model ---
expect('private refuses free model', 1, 'never goes to one', 'job', *dispatch(
    title='Priv', model='google/gemini-3.5-flash-lite', private='yes'))

# --- usage.pick ---
env['AIDE_MODELS_FILE'] = write('use.md', rung('m/sum', use='summary') + rung('m/code', use='code') + rung('m/easy', use='research, easy'))
expect('matches the task type', 0, 'm/code', 'usage', 'pick', 'code', '3')
expect('easy tasks take easy rows', 0, 'm/easy', 'usage', 'pick', 'chore', '1')
expect('no match: ladder order', 0, 'm/sum', 'usage', 'pick', 'chore', '4')
env['AIDE_MODELS_FILE'] = fixed

# --- usage.check readings ---
expect('check reading', 0, 'anthropic', 'usage', 'check', 'anthropic', 'weekly', '42')
expect('check shows reading', 0, '42%', 'usage', 'check')

# --- backlog activation: dispatch --job JOB_ID attaches steps instead of creating a new job ---
out = expect('backlog dispatch 2', 0, 'status: backlog', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '2', '--title', 'Later2', '--status', 'backlog')
backlog_job = out.split('job: ')[1].split('\n')[0].strip()
expect('activate needs steps', 1, '--steps is needed', 'job', 'dispatch', '--job', backlog_job)
expect('activate', 0, 'model:', 'job', 'dispatch', '--job', backlog_job, '--steps', steps)
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % backlog_job) == [('waiting',)] else ['activate did not move status to waiting']
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=%s" % backlog_job) == [(4,)] else ['activate did not add steps']
expect('activate twice refused', 1, 'not backlog', 'job', 'dispatch', '--job', backlog_job, '--steps', steps)

# --- depends_on: a backlog job blocked on another job cannot be activated ---
out = expect('backlog dispatch 3 (blocker)', 0, 'status: backlog', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Blocker', '--status', 'backlog')
blocker = out.split('job: ')[1].split('\n')[0].strip()
out = expect('backlog dispatch 4 (blocked)', 0, 'status: backlog', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Blocked', '--status', 'backlog')
blocked = out.split('job: ')[1].split('\n')[0].strip()
run('staffdb', 'edit', blocked, 'title', 'Blocked')   # no-op edit, just to prove edit still works pre-dependency
sql_conn_path = os.path.join(env['AIDE_STATE_DIR'], 'staff.db')
c2 = sqlite3.connect(sql_conn_path)
c2.execute("UPDATE jobs SET meta = ? WHERE job_id = ?", ('{"depends_on": [%s]}' % blocker, blocked))
c2.commit(); c2.close()
expect('blocked activation refused', 1, 'not yet done', 'job', 'dispatch', '--job', blocked, '--steps', steps)

# --- step_reset: a running, not-yet-completed step whose worker is gone ---
out = expect('dispatch 5', 0, 'model:', 'job', *dispatch(title='Reset'))
rj = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', rj, sid='ses_worker5')
expect('reset needs reason', 1, '--reason is needed', 'job', 'step_reset', rj)
expect('reset', 0, 'reset %s step 1' % rj, 'job', 'step_reset', rj, '--reason', 'provider failed before any work')
failed += [] if sql("SELECT status, session_id FROM job_steps WHERE job_id=%s AND step_seq=1 ORDER BY step_id DESC LIMIT 1" % rj) == [('waiting', '')] else ['reset did not create a clean new row']
failed += [] if sql("SELECT outcome FROM usage_runs WHERE job_id=%s" % rj) == [('stalled',)] else ['reset did not close the old run as stalled']
expect('reset again refused: nothing running', 1, 'no running step', 'job', 'step_reset', rj, '--reason', 'again')
expect('a fresh worker can begin after reset', 0, 'step 1/3', 'job', 'step_begin', rj, sid='ses_worker5b')
run('job', 'step_complete', rj, '--note', 'a done', sid='ses_worker5b')
run('job', 'step_begin', rj, sid='ses_worker5b'); run('job', 'step_complete', rj, '--note', 'b done', sid='ses_worker5b')   # gate step -> waiting_approval
expect('reset refuses a gated (waiting_approval) step: use step_gate fail instead', 1, 'no running step',
       'job', 'step_reset', rj, '--reason', 'x')

# --- bugs found by independent review (2026-12-22), confirmed and fixed ---
# cost_pct sign: begin at 50, complete at 48 must store +2 (quota spent), not -2
out = expect('dispatch 6', 0, 'model:', 'job', *dispatch(title='CostSign'))
rj = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', rj, '--quota', '50')
run('job', 'step_complete', rj, '--note', 'a', '--quota', '48')
failed += [] if sql("SELECT cost_pct FROM usage_runs WHERE job_id=%s" % rj) == [(2.0,)] else ['cost_pct sign is wrong']
# only one side given: cost stays NULL (unknown), not a nonsense number
run('job', 'step_begin', rj)
run('job', 'step_complete', rj, '--note', 'b')
failed += [] if sql("SELECT cost_pct FROM usage_runs WHERE job_id=%s ORDER BY run_id DESC LIMIT 1" % rj) == [(None,)] else ['cost_pct should be NULL when only one reading exists']
# usage_runs carries type/difficulty/provider from the start, not only when usage.record runs
failed += [] if sql("SELECT type, difficulty, provider FROM usage_runs WHERE job_id=%s LIMIT 1" % rj) == [('code', 2, 'claude-agent')] else ['usage_runs missing type/difficulty/provider at step_begin']

# empty --steps on activate is refused, not silently left waiting with no steps
out = expect('backlog dispatch 6', 0, 'status: backlog', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'EmptySteps', '--status', 'backlog')
eb = out.split('job: ')[1].split('\n')[0].strip()
expect('activate with empty steps file refused', 1, 'no real lines', 'job', 'dispatch', '--job', eb,
       '--steps', write('empty2.txt', '# only comments\n\n'))

# a job judged by the assistant with --approved reaches done (used below for the usage record)
out = expect('dispatch 7', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Approved', '--steps', write('onestep.txt', 'Do one thing\n'))
nr = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', nr)
expect('last step makes the job judging', 0, 'is judging', 'job', 'step_complete', nr, '--note', 'done')
expect('the assistant judges all with --approved', 0, 'job %s is done' % nr, 'job', 'judge', nr, 'R901,R902,%s' % sql("SELECT validation_id FROM job_validations WHERE job_id=%s AND requirement_id=''" % nr)[0][0],
       'pass', '--approved', '--reason', 'user said: yes')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % nr) == [('done',)] else ['job did not reach done']

# a bad validation id refuses cleanly instead of crashing (needs a job actually in judging)
out = expect('dispatch 8, for judge crash test', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'JudgeCrash', '--steps', write('onestep2.txt', 'Do one thing\n'))
jc = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', jc); run('job', 'step_complete', jc, '--note', 'done')
expect('bad validation id refused, not a crash', 1, 'bad requirement id', 'job', 'judge', jc, 'notanumber', 'pass', '--approved', '--reason', 'x')

# --- step_reset must work even when the ASSISTANT's own session accidentally claimed the step ---
# (the real incident: the assistant ran step_begin itself to inspect state, claiming it)
out = expect('dispatch 9, for self-claim test', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'SelfClaim', '--steps', write('onestep3.txt', 'Do one thing\n'))
sc = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', sc)   # no sid kwarg: this is "the assistant's own session" in this test harness
expect('assistant can reset its own accidental claim', 0, 'reset %s step 1' % sc, 'job', 'step_reset', sc, '--reason', 'accidental claim')
expect('a worker can begin after the assistant self-resets', 0, 'step 1/1', 'job', 'step_begin', sc, sid='ses_fresh')

# Known, bounded limitation (also flagged by independent review): step_reset cannot perfectly tell
# the assistant's own accidental claim apart from a worker resetting its own step, since both share
# the same session-id signal. It IS bounded: the same session self-resetting the SAME step a second
# time is refused (the earlier rejected row still carries that session), and the shared MAX_TRIES
# budget caps how many times any one step_seq can be redone at all, by either path.
out = expect('dispatch 10, bounded self-reset', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'RealWorker', '--steps', write('onestep4.txt', 'Do one thing\n'))
rw = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', rw, sid='ses_realworker')
expect('a session may reset the one step it just began (bounded, not a security boundary)', 0, 'reset %s step 1' % rw,
       'job', 'step_reset', rw, '--reason', 'retrying', sid='ses_realworker')
run('job', 'step_begin', rw, sid='ses_realworker')
expect('the SAME session cannot reset the same step a second time', 1, 'this session worked on job',
       'job', 'step_reset', rw, '--reason', 'again', sid='ses_realworker')

# --- the user overrules a finished job: the assistant, with --approved and the user's words ---
out = expect('dispatch 11, for override test', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Override', '--steps', write('onestep5.txt', 'Do one thing\n'))
ov = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', ov); run('job', 'step_complete', ov, '--note', 'done')
expect('the reviewer begins', 0, 'step 2 [review]', 'job', 'step_begin', ov, sid='ses_ovrev')
ovids = ','.join(str(r[0]) for r in sql("SELECT validation_id FROM job_validations WHERE job_id=%s AND status='open'" % ov))
expect('the reviewer passes all', 0, 'job %s is done' % ov, 'job', 'judge', ov, ovids, 'pass', '--reason', 'f.txt line 1', sid='ses_ovrev')
expect('the assistant fails it for the user', 0, 'job %s is failed' % ov, 'job', 'judge', ov, 'R902', 'fail', '--approved', '--reason', 'user said: no')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % ov) == [('failed',)] else ['job did not fail']
expect('without --approved nobody reopens it', 1, 'only the reviewer who started', 'job', 'judge', ov, 'R902', 'pass', '--reason', 'x', sid='ses_ovrev')
expect('the assistant flips it back for the user', 0, 'job %s is done' % ov, 'job', 'judge', ov, 'R902', 'pass', '--approved', '--reason', 'user said: yes')

# --- 3 failed reviews of one step: the job is failed, the user decides ---
out = expect('dispatch 13, review loop', 0, 'model:', 'job', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Loop', '--steps', write('onestep6.txt', 'Do one thing\n'))
lp = out.split('job: ')[1].split('\n')[0].strip()
review_says('FAIL R901 f.txt: bad\nFAIL R902 f.txt: bad\n')
for n in (1, 2, 3):
    run('job', 'step_begin', lp, sid='ses_lw%d' % n); run('job', 'step_complete', lp, '--note', 'n', sid='ses_lw%d' % n)
    run('job', 'step_begin', lp, sid='ses_lr%d' % n)
    out = expect('review %d: the script failed it, the reviewer closes it' % n, 0, 'review failed' if n < 3 else 'ask the user', 'job', 'judge', lp,
                 str(sql("SELECT validation_id FROM job_validations WHERE job_id=%s AND requirement_id=''" % lp)[0][0]), 'pass', '--reason', 'seen', sid='ses_lr%d' % n)
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % lp) == [('failed',)] else ['3 failed reviews did not fail the job']
review_says('PASS R901 f.txt\nPASS R902 f.txt\n')

# --- old verdicts: marked once, kept; the migration is idempotent ---
mig = os.path.join(tmp, 'old')
env_old = dict(env, AIDE_STATE_DIR=mig)
os.makedirs(mig)
oldc = sqlite3.connect(os.path.join(mig, 'staff.db'))
oldc.executescript("""
CREATE TABLE jobs(job_id INTEGER PRIMARY KEY, parent_job_id INT, title TEXT NOT NULL DEFAULT '', skill_name TEXT NOT NULL DEFAULT '',
  git_commit_sha TEXT NOT NULL DEFAULT '', type TEXT NOT NULL DEFAULT '', difficulty INTEGER NOT NULL DEFAULT 0, agent TEXT NOT NULL DEFAULT '',
  assignment TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'waiting', model TEXT NOT NULL DEFAULT '', time_start TEXT NOT NULL DEFAULT '',
  time_finished TEXT, updated TEXT NOT NULL DEFAULT '', meta TEXT);
CREATE TABLE job_validations(validation_id INTEGER PRIMARY KEY, job_id INTEGER NOT NULL, requirement TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'judged',
  status TEXT NOT NULL DEFAULT 'open', evidence TEXT NOT NULL DEFAULT '', updated TEXT NOT NULL DEFAULT '', meta TEXT);
CREATE TABLE verdicts(verdict_id INTEGER PRIMARY KEY, validation_id INTEGER NOT NULL, judge TEXT NOT NULL, verdict TEXT NOT NULL,
  reason TEXT NOT NULL DEFAULT '', at TEXT NOT NULL);
INSERT INTO job_validations(validation_id, job_id, requirement) VALUES (1, 83, 'a'), (2, 84, 'b');
INSERT INTO verdicts(validation_id, judge, verdict, at) VALUES (1, 'human', 'pass', 'x'), (2, 'human', 'pass', 'x');
""")
oldc.commit(); oldc.close()
for n in (1, 2):
    p = subprocess.run([sys.executable, '-I', TOOLS['job'], 'list'], env=env_old, capture_output=True, text=True, cwd=repo)
oldc = sqlite3.connect(os.path.join(mig, 'staff.db'))
got = oldc.execute('SELECT verdict_id, judge, judge_role FROM verdicts ORDER BY verdict_id').fetchall()
oldc.close()
failed += [] if got == [(1, 'human', 'human'), (2, 'human', 'assistant')] else ['old verdicts not marked: %r' % (got,)]

# --- end-to-end: usage_estimates must reflect real begin()/complete() writes, not just hand-seeded rows ---
# (the independent review found the earlier tests only ever hand-inserted usage_runs rows with
# type/difficulty already set, which hid the real bug: step_begin itself wrote neither)
run('usage', 'record', nr, '5')   # nr: the earlier 'NoReqs' job, already done
failed += [] if sql("SELECT model, type, difficulty, n FROM usage_estimates WHERE model='claude-agent/sonnet'") else \
    ['usage_estimates has no row from a real dispatch+begin+complete+record flow']

# --- --private is persisted in meta, not just checked at dispatch time and forgotten ---
out = expect('private job persists it', 0, 'model:', 'job', *dispatch(title='PrivJob', model='claude-agent/sonnet', private='yes'))
pj = out.split('job: ')[1].split('\n')[0].strip()
failed += [] if sql("SELECT meta FROM jobs WHERE job_id=%s" % pj) == [('{"private": true}',)] else ['--private yes was not persisted in meta']
out = expect('non-private job persists it too', 0, 'model:', 'job', *dispatch(title='NotPriv'))
npj = out.split('job: ')[1].split('\n')[0].strip()
failed += [] if sql("SELECT meta FROM jobs WHERE job_id=%s" % npj) == [('{"private": false}',)] else ['private: false was not persisted']

# --- interrupted workflow: a row inserted at an active step_seq (direct DB edit, not an API
# path run_job.py exposes) must never orphan the real worker or send the job backwards ---
out = expect('dispatch 12, interrupt probe', 0, 'model:', 'job', *dispatch(title='Interrupt',
             steps=write('threestep.txt', 'Step A\nStep B\nStep C\n')))
ip = out.split('job: ')[1].split('\n')[0].strip()
run('job', 'step_begin', ip)
c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
c.execute("INSERT INTO job_steps (job_id, step_seq, step, status, updated) VALUES (?, 1, 'INSERTED mid-flight', 'waiting', ?)",
          (ip, '2026-01-01T00:00:00Z'))
c.commit(); c.close()
expect('the real worker can still complete its genuinely running step', 0, 'continue', 'job',
       'step_complete', ip, '--note', 'done with Step A')
expect('the job does not go backwards to the inserted zombie row', 0, 'step 2/3: Step B', 'job', 'step_begin', ip)

# --- ported from test_task.py (Job 89): cases the old tool covered and this file did not ---
import concurrent.futures


def as_session(sid, name, code, text, *args):
    return expect(name, code, text, *args, sid=sid)


def new_job(title, **o):
    out = expect('dispatch ' + title, 0, 'job: ', 'job', *dispatch(title=title, **o))
    return out.split('job: ')[1].split('\n')[0].strip()


oc = sqlite3.connect(env['AIDE_OPENCODE_DB'])
oc.execute('CREATE TABLE session_v2 (id TEXT, tokens_input INT, tokens_output INT, tokens_reasoning INT, '
           'tokens_cache_read INT, tokens_cache_write INT)')
oc.execute('CREATE TABLE session_message (session_id TEXT, time_updated INT)')
oc.execute("INSERT INTO session_v2 VALUES ('ses_worker', 10, 20, 0, 100, 5)")
oc.commit()

# gate order, usage error, no options, amend, ownership, tokens, close
gj = new_job('Ported', steps=write('g1.txt', 'Gated [gate]\nLast\n'))
as_session('ses_worker', 'worker begins', 0, 'step 1/2', 'job', 'step_begin', gj)
oc.execute("UPDATE session_v2 SET tokens_input = 17, tokens_output = 70, tokens_cache_read = 1100")
oc.commit()
as_session('ses_other', 'second worker cannot finish it', 1, 'another session', 'job', 'step_complete', gj, '--note', 'n')
as_session('ses_worker', 'worker completes', 0, 'wait', 'job', 'step_complete', gj, '--note', 'n')
expect('cannot walk past gate', 1, 'waits for the assistant', 'job', 'step_begin', gj)
expect('cannot complete gate', 1, 'step is not running', 'job', 'step_complete', gj, '--note', 'b')
expect('usage error', 2, 'run_job.py', 'job', 'step_gate', gj)
expect('pass takes no options', 1, 'no options', 'job', 'step_gate', gj, 'pass', '--amend', 'x')
as_session('ses_worker', 'worker cannot fail itself', 1, 'only the assistant', 'job', 'step_gate', gj, 'fail',
           '--reason', 'r', '--amend', 'easy')
expect('fail with amend', 0, 'redo created', 'job', 'step_gate', gj, 'fail', '--reason', 'r', '--amend', 'Write b.txt with one line')
expect('amended is sent', 0, 'Write b.txt with one line', 'job', 'step_begin', gj)
run('job', 'step_complete', gj, '--note', 'b2')
expect('pass', 0, 'resume the subagent', 'job', 'step_gate', gj, 'pass')
expect('pass twice', 1, 'no step of job', 'job', 'step_gate', gj, 'pass')
run('job', 'step_begin', gj)
expect('last step', 0, 'is judging', 'job', 'step_complete', gj, '--note', 'c')
expect('close before validation', 1, 'not done', 'job', 'close', gj)
run('job', 'step_begin', gj, sid='ses_gjrev')
vids = [r[0] for r in sql("SELECT validation_id FROM job_validations WHERE job_id=%s AND status='open' ORDER BY validation_id" % gj)]
run('job', 'judge', gj, ','.join(str(v) for v in vids), 'pass', '--reason', 'f.txt line 1', sid='ses_gjrev')
expect('close without score', 1, 'no quality score', 'job', 'close', gj)
run('usage', 'record', gj, '4')
out = expect('close', 0, 'closed %s' % gj, 'job', 'close', gj)
failed += [] if 'input=7 output=50 reasoning=0 cache_read=1000 cache_write=0' in out \
    else ['tokens are not the difference: %s' % out]
expect('close twice', 1, 'not done', 'job', 'close', gj)
expect('gate after close', 1, 'is closed', 'job', 'step_gate', gj, 'fail', '--reason', 'r')
expect('begin after close', 1, 'is closed', 'job', 'step_begin', gj)

# broken token source does not block
oc.execute('DROP TABLE session_v2')
oc.commit()
nj = new_job('NoToken')
as_session('ses_worker', 'broken token source does not block', 0, 'step 1/3', 'job', 'step_begin', nj)

# stall and stop
sj = new_job('Slow')
as_session('ses_a', 'slow begins', 0, 'step 1/3', 'job', 'step_begin', sj)
out = expect('fresh is not stalled', 0, 'Slow', 'staffdb', 'read', sj)
failed += [] if 'STALLED' not in out else ['fresh run flagged as stalled']
w = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
w.execute("UPDATE job_steps SET updated = '2020-01-01T00:00:00Z' WHERE job_id = ? AND status = 'running'", (sj,))
w.commit()
w.close()
expect('old and silent is stalled', 0, 'STALLED? step', 'staffdb', 'read', sj)
oc.execute("INSERT INTO session_message VALUES ('ses_a', CAST(strftime('%s','now') AS INT) * 1000)")
oc.commit()
oc.close()
out = expect('recent activity', 0, 'Slow', 'staffdb', 'read', sj)
failed += [] if 'STALLED' not in out else ['busy run flagged as stalled']
as_session('ses_b', 'second worker cannot finish it (slow)', 1, 'another session', 'job', 'step_complete', sj, '--note', 'n')
expect('stop an active step', 0, 'a worker may step_begin', 'job', 'step_reset', sj, '--reason', 'stalled')
expect('new worker restarts it', 0, 'step 1/3', 'job', 'step_begin', sj, sid='ses_b')
as_session('ses_a', 'old worker cannot take over', 1, 'another session', 'job', 'step_complete', sj, '--note', 'n')

# free models refuse secrets and personal data in the prompt
env['AIDE_MODELS_FILE'] = write('pii.md', rung('m/free', cost='free') + rung('m/paid', cost='paid, cheapest') + rung('m/paid2', cost='paid'))
secret = 'Task for alice.smith@example.co.uk'
n0 = sql("SELECT COUNT(*) FROM jobs")
expect('free refuses a secret in the prompt', 1, 'personal data or a secret in the prompt: use --private yes',
       'job', *dispatch(type='x', title=secret, model='m/free'))
failed += [] if sql("SELECT COUNT(*) FROM jobs") == n0 else ['refused pii left a row']
expect('private uses a paid model for the same prompt', 0, 'model: m/paid',
       'job', *dispatch(type='x', title=secret, model='m/paid', private='yes'))
expect('paid model allows the same prompt', 0, 'model: m/paid', 'job', *dispatch(type='x', title=secret, model='m/paid'))
expect('free model allows clean text', 0, 'model: m/free', 'job', *dispatch(type='x', title='Clean', model='m/free'))
env['AIDE_MODELS_FILE'] = fixed

# race: ten workers, one step
rj = new_job('Race')
with concurrent.futures.ThreadPoolExecutor(10) as ex:
    codes = [r[0] for r in ex.map(lambda _: run('job', 'step_begin', rj), range(10))]
failed += [] if codes == [0] * 10 and sql("SELECT COUNT(*) FROM usage_runs WHERE job_id=%s" % rj) == [(1,)] else ['race begin %s' % codes]
with concurrent.futures.ThreadPoolExecutor(10) as ex:
    codes = sorted(r[0] for r in ex.map(lambda _: run('job', 'step_complete', rj, '--note', 'n'), range(10)))
failed += [] if codes == [0] + [1] * 9 else ['race complete %s' % codes]

# --- ported from test_task.py (Job 89): usage ladder and quota cases, run against usage.py ---
env["AIDE_MODELS_FILE"] = fixed
expect('other difficulty, ladder', 0, 'ladder order', 'usage', 'pick', 'code', '5')
expect('reading', 0, '5% left', 'usage', 'check', 'anthropic', 'week', '5', '2099-01-01T00:00:00Z')
expect('exhausted skipped', 0, 'google/', 'usage', 'pick', 'code', '2')
expect('reset passed', 0, 'left', 'usage', 'check', 'anthropic', 'week', '5', '2000-01-01T00:00:00Z')
expect('reset counts again', 0, 'claude-agent', 'usage', 'pick', 'code', '2')
run('usage', 'check', 'anthropic', 'week', '1')
run('usage', 'check', 'google', 'day', '0')
expect('nothing left', 1, 'no model has usage left', 'usage', 'pick', 'code', '2')
for bad in ('101', '-1', 'inf', 'nan', 'x'):
    expect('pct %r' % bad, 1, 'percent', 'usage', 'check', 'x', 'y', bad)
expect('bad time', 1, 'bad time', 'usage', 'check', 'x', 'y', '5', 'tomorrow')

# gemini calls are counted per Pacific day
oc = sqlite3.connect(env['AIDE_OPENCODE_DB'])
oc.execute('DROP TABLE IF EXISTS session_message')
oc.execute('CREATE TABLE session_message (session_id TEXT, type TEXT, time_created INT, time_updated INT, data TEXT)')


def calls(model, n, days_ago=0):
    for _ in range(n):
        oc.execute("INSERT INTO session_message VALUES ('s', 'assistant', (CAST(strftime('%s','now') AS INT) - ?) * 1000, 0, ?)",
                   (days_ago * 86400, '{"model": {"id": "%s", "providerID": "google"}}' % model))
    oc.commit()


calls('gemini-3.8-flash', 15)
calls('gemini-3.5-flash-lite', 3)
calls('gemini-3.5-flash-lite', 900, days_ago=3)
expect('counts today only', 0, 'google/gemini-3.5-flash-lite: 3 of 500', 'usage', 'check')
expect('3.8 count', 0, 'google/gemini-3.8-flash: 15 of 20', 'usage', 'check')
run('usage', 'check', 'anthropic', 'week', '1')
run('usage', 'check', 'google', 'day', '100')
expect('lite still free', 0, 'flash-lite', 'usage', 'pick', 'other', '1')
calls('gemini-3.5-flash-lite', 472)   # 475 of 500: the 95% stop of usage.py
expect('lite at 95%', 0, 'gemini-3.8-flash', 'usage', 'pick', 'other', '1')
import datetime, zoneinfo
day = datetime.datetime.now(zoneinfo.ZoneInfo('America/Los_Angeles')).strftime('%Y-%m-%d')
box = os.path.join(tmp, 'box')
os.makedirs(os.path.join(box, 'out'))
write('box/out/status', '0\n')
write('box/out/result.log', 'x\n')
write('box/out/usage.tsv', 'gemini-3.8-flash 1\ngemini-evil $(id) 1\nbig-pickle 9\ngemini-3.8-flash -500\n')
env['AIDE_SANDBOX_DIR'] = box
box_sh = os.path.join(SKILLS, 'aide-core-skill-sandbox', 'scripts', 'sandbox.sh')
for n in (1, 2):   # reading the result twice counts once
    p = subprocess.run(['sh', box_sh, 'result'], env=env, capture_output=True, text=True)
    failed += [] if p.returncode == 0 else ['sandbox result: %s' % p.stderr]
with open(os.path.join(env['AIDE_STATE_DIR'], 'sandbox-calls.tsv')) as f:
    got = f.read()
failed += [] if got == '%s\tgemini-3.8-flash\t1\n' % day else ['bad sandbox sources: %r' % got]
expect('sandbox calls counted', 0, 'gemini-3.8-flash: 16 of 20', 'usage', 'check')
calls('gemini-3.8-flash', 3)   # 16 + 3 = 19 of 20: the 95% stop
expect('all spent', 1, 'no model has usage left', 'usage', 'pick', 'other', '1')
oc.close()
run('usage', 'check', 'anthropic', 'week', '90')

env['AIDE_OPENCODE_DB'], keep = os.path.join(tmp, 'none.db'), env['AIDE_OPENCODE_DB']
expect('sources counts without opencode db', 0, 'gemini-3.8-flash: 1 of 20', 'usage', 'check')
env['AIDE_OPENCODE_DB'] = keep
poor = write('poor.md', rung('m/a') + rung('m/b'))
w = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
for i, (model, q) in enumerate((('m/a', 2), ('m/b', 1))):
    w.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, quality) VALUES ('m', ?, 'poor', 2, 'x', ?)", (model, q))
w.commit()
w.close()
env['AIDE_MODELS_FILE'] = poor
expect('all poor: best of them', 0, 'm/a (every model scored under 3', 'usage', 'pick', 'poor', '2')
env['AIDE_MODELS_FILE'] = write('later.md', rung('m/free', '2099-01-01') + rung('m/paid'))
expect('blocked until its reset', 0, 'm/paid', 'usage', 'pick', 'new', '1')
env['AIDE_MODELS_FILE'] = write('past.md', rung('m/gone', 'never until re-tested') + rung('m/free', '2000-01-01') + rung('m/paid'))
expect('used after its reset', 0, 'm/free', 'usage', 'pick', 'new', '1')
del env['AIDE_MODELS_FILE']
expect('the real ladder', 0, '(no good scored run', 'usage', 'pick', 'new', '1')
env['AIDE_MODELS_FILE'] = fixed

# one model name at two providers, and ':free' names
env['AIDE_MODELS_FILE'] = write('two.md', rung('a/oss:free', note='3 RPD') + rung('b/oss:free', note='3 RPD') + rung('c/oss:free', note='3 RPD'))
env['AIDE_OPENCODE_DB'] = two = os.path.join(tmp, 'two.db')
z = sqlite3.connect(two)
z.execute('CREATE TABLE session_message (session_id TEXT, type TEXT, time_created INT, data TEXT)')
for _ in range(3):
    z.execute("INSERT INTO session_message VALUES ('s', 'assistant', CAST(strftime('%s','now') AS INT) * 1000, ?)",
              ('{"model": {"id": "oss:free", "providerID": "a"}}',))
z.commit()
z.close()
expect('counted per provider', 0, 'b/oss:free: 0 of 3', 'usage', 'check')
expect('spent provider skipped', 0, 'b/oss:free (', 'usage', 'pick', 'new', '1')
expect('colon name can be dispatched', 0, 'model: b/oss:free', 'job', *dispatch(type='new', title='Colon', model='b/oss:free'))
env['AIDE_MODELS_FILE'], env['AIDE_OPENCODE_DB'] = fixed, os.path.join(tmp, 'oc.db')

# private tasks never go to a free model
env['AIDE_MODELS_FILE'] = write('priv.md', rung('m/free', cost='free') + rung('m/paid', cost='paid, cheapest') + rung('m/paid2', cost='paid'))
expect('normal takes the free one', 0, 'm/free', 'usage', 'pick', 'x', '1')
expect('private skips it', 0, 'm/paid', 'usage', 'pick', 'x', '1', '--private')
expect('private dispatch', 0, 'model: m/paid', 'job', *dispatch(type='x', title='Pv1', model='m/paid', private='yes'))
expect('private with a free model named', 1, 'never goes to one', 'job', *dispatch(type='x', title='Pv2', model='m/free', private='yes'))

# --- ported from test_task.py (Job 89): history levels, refusal logging, worker bypass, staffdb edit/clear ---
env['AIDE_MODELS_FILE'] = fixed
env.pop('AIDE_OPENCODE_DB', None)
env['AIDE_OPENCODE_DB'] = os.path.join(tmp, 'oc.db')
lj = new_job('Levels', steps=write('levs.txt', 'One\nTwo [gate]\nThree\n'))
failed += [] if sql("SELECT level FROM job_history WHERE job_id=%s AND event='dispatch'" % lj) in ([('info',)], []) else ['dispatch level']
expect('close refused', 1, 'not done', 'job', 'close', lj)
failed += [] if sql("SELECT level, event FROM job_history WHERE job_id=%s AND event='close'" % lj) == [('warning', 'close')] \
    else ['refusal warning missing: %r' % (sql("SELECT level, event FROM job_history WHERE job_id=%s" % lj),)]
expect('unknown refused', 1, 'no such job', 'job', 'step_begin', '4242')
wj = new_job('Bypass', steps=write('wbs.txt', 'Do\n'))
as_session('ses_wb', 'wb begin', 0, 'step 1/1', 'job', 'step_begin', wj)
as_session('ses_wb', 'wb complete', 0, 'is judging', 'job', 'step_complete', wj, '--note', 'n')
as_session('ses_wb', 'worker cannot close', 1, 'only the assistant', 'job', 'close', wj)
failed += [] if sql("SELECT level FROM job_history WHERE job_id=%s AND event='close' ORDER BY 1 LIMIT 1" % wj) == [('critical',)] \
    else ['worker bypass not critical']
as_session('ses_wb', 'worker cannot edit', 1, 'only the assistant', 'staffdb', 'edit', wj, 'difficulty', '1')
as_session('ses_wb', 'worker cannot clear', 1, 'only the assistant', 'staffdb', 'clear', wj)
expect('clear', 0, '', 'staffdb', 'clear', gj)
failed += [] if sql("SELECT cleared FROM job_dashboard WHERE job_id=%s" % gj) == [(1,)] else ['clear did not set the flag']
expect('edit state refused', 1, 'only', 'staffdb', 'edit', gj, 'status', 'open')
expect('edit column injection', 1, 'only', 'staffdb', 'edit', gj, "title=1, status", 'x')
failed += [] if sql('PRAGMA integrity_check') == [('ok',)] else ['integrity']

# --- Job 128 (D151, R258): dispatch picks the model itself; no manual usage call, no --model ---
# a type with no past scores, so the pick follows the ladder order
env['AIDE_MODELS_FILE'] = write('auto.md', rung('auto/first') + rung('auto/second') + rung('auto/third'))
readings_before = sql("SELECT COUNT(*) FROM usage_readings")
auto = [x for x in dispatch(title='AutoPick', type='autotype') if x not in ('--model', 'claude-agent/sonnet')]
out = expect('dispatch picks with no --model and no earlier usage call', 0, 'model: auto/first', 'job', *auto)
auto_id = out.split('job: ')[1].split()[0]
failed += [] if sql("SELECT COUNT(*) FROM usage_readings") == readings_before else ['dispatch needed or wrote a usage reading']
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % auto_id) == [('auto/first',)] else ['picked model not stored on the job']
# the first ladder model is on cooldown: dispatch skips it by itself (the old tool picked it)
_c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
_c.execute("INSERT OR REPLACE INTO model_cooldowns(model, until, reason) VALUES (?, ?, ?)", ('auto/first', '2999-01-01T00:00:00Z', 'test'))
_c.commit(); _c.close()
auto2 = [x for x in dispatch(title='AutoPickCooldown', type='autotype') if x not in ('--model', 'claude-agent/sonnet')]
expect('dispatch skips a model on cooldown', 0, 'model: auto/second', 'job', *auto2)
failed += [] if sql("SELECT review_model FROM jobs WHERE title='AutoPickCooldown'") == [('auto/third',)] else ['the reviewer model is not another model']
env['AIDE_MODELS_FILE'] = fixed

# --- Job 125: failover moves a failed job to the next model by code ---
def sqlw(q):
    c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
    c.execute(q)
    c.commit()
    c.close()


def job_of(out):
    return out.split('job: ')[1].split()[0]


env['AIDE_MODELS_FILE'] = write('fo.md', rung('fo/one') + rung('fo/two') + rung('fo/three'))
fo = job_of(expect('failover job dispatched', 0, 'model: fo/one', 'job', *dispatch(type='fotype', model='fo/one', title='Fo')))
expect('failover needs a reason', 1, '--reason', 'job', 'failover', fo)
expect('step runs', 0, 'step 1/3', 'job', 'step_begin', fo)
out = expect('failover moves a running job', 0, 'model: fo/two', 'job', 'failover', fo, '--reason', 'stream error')
failed += [] if 'step_begin %s' % fo in out and '--- prompt ---' in out else ['failover did not print the launch prompt']
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % fo) == [('fo/two',)] else ['jobs.model not moved']
failed += [] if sql("SELECT COUNT(*) FROM model_cooldowns WHERE model='fo/one' AND reason LIKE '%%stream error%%'") == [(1,)] else ['no cooldown row']
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % fo) == [('waiting',)] else ['running step not reset']
failed += [] if sql("SELECT outcome FROM usage_runs WHERE job_id=%s" % fo) == [('failover',)] else ['run not marked failover']
expect('new worker begins the same step', 0, 'step 1/3', 'job', 'step_begin', fo)
# the first model leaves its cooldown; it is still never picked again for this job
sqlw("DELETE FROM model_cooldowns WHERE model='fo/one'")
expect('old model is not picked again', 0, 'model: fo/three', 'job', 'failover', fo, '--reason', 'rate limit')
run('job', 'step_begin', fo)   # fo/three starts its run first: a second move needs that (see the refusal test below)
out = expect('nothing left: cooldown kept, job keeps its model', 0, 'no next model', 'job', 'failover', fo, '--reason', 'again')
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % fo) == [('fo/three',)] else ['model changed with no next model']
failed += [] if sql("SELECT COUNT(*) FROM model_cooldowns WHERE model='fo/three'") == [(1,)] else ['no cooldown for the last model']

# a waiting job moves too
env['AIDE_MODELS_FILE'] = write('fo2.md', rung('fw/one') + rung('fw/two'))
fw = job_of(expect('waiting job dispatched', 0, 'model: fw/one', 'job', *dispatch(type='fwtype', model='fw/one', title='Fw')))
expect('failover moves a waiting job', 0, 'model: fw/two', 'job', 'failover', fw, '--reason', 'provider error')
# a job that is neither running nor waiting is refused
expect('failover refuses a judging job', 1, 'running or waiting', 'job', 'failover', '1', '--reason', 'x')

# a private job never gets a free model
env['AIDE_MODELS_FILE'] = write('fo3.md', rung('pv/free', cost='free') + rung('pv/paid1') + rung('pv/paid2'))
pv = job_of(expect('private job dispatched', 0, 'model: pv/paid1', 'job', *dispatch(type='pvtype', model='pv/paid1', private='yes', title='Pv')))
expect('private failover picks the paid model', 0, 'model: pv/paid2', 'job', 'failover', pv, '--reason', 'error')
run('job', 'step_begin', pv)   # pv/paid2 starts its run before any second move
expect('private failover never picks the free model', 0, 'no next model', 'job', 'failover', pv, '--reason', 'error')
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % pv) == [('pv/paid2',)] else ['private job got another model']

# a free model refuses a prompt with a secret; the refusal changes nothing
env['AIDE_MODELS_FILE'] = write('fo4.md', rung('sx/paid') + rung('sx/free', cost='free'))
sx = job_of(expect('secret job dispatched', 0, 'model: sx/paid', 'job', *dispatch(type='sxtype', model='sx/paid', title=secret)))
expect('failover to a free model refuses a secret', 1, 'personal data or a secret', 'job', 'failover', sx, '--reason', 'error')
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % sx) == [('sx/paid',)] else ['refused failover moved the model']
failed += [] if sql("SELECT COUNT(*) FROM model_cooldowns WHERE model='sx/paid'") == [(0,)] else ['refused failover left a cooldown']

# the cooldown command: explicit date, default date, bad input; shown in check
expect('cooldown with a date', 0, 'cooldown cd/x until 2999-01-01T00:00:00Z', 'usage', 'cooldown', 'cd/x', '2999-01-01T00:00:00Z', 'rate limit')
expect('cooldown shown in check', 0, 'cooldown cd/x until 2999-01-01T00:00:00Z: rate limit', 'usage', 'check')
out = expect('cooldown default is the end of the UTC day', 0, 'cooldown cd/y until', 'usage', 'cooldown', 'cd/y', 'free limit')
failed += [] if sql("SELECT until FROM model_cooldowns WHERE model='cd/y'")[0][0].endswith('T00:00:00Z') else ['default is not midnight UTC']
expect('cooldown in the past', 1, 'past', 'usage', 'cooldown', 'cd/z', '2000-01-01T00:00:00Z', 'x')
expect('cooldown bad time', 1, 'bad time', 'usage', 'cooldown', 'cd/z', 'tomorrow', 'x')
expect('cooldown no reason', 1, 'reason', 'usage', 'cooldown', 'cd/z', '2999-01-01T00:00:00Z', '  ')

# list: a silent running step is STALLED? and shows its failover command
env['AIDE_MODELS_FILE'] = write('fo5.md', rung('ls/one') + rung('ls/two'))
ls = job_of(expect('list job dispatched', 0, 'model: ls/one', 'job', *dispatch(type='lstype', model='ls/one', title='Ls')))
expect('list job begins', 0, 'step 1/3', 'job', 'step_begin', ls)
out = expect('list: a fresh run is not stalled', 0, 'ls/one', 'job', 'list')
failed += [] if 'STALLED' not in out else ['list flagged a fresh run']
sqlw("UPDATE job_steps SET updated='2020-01-01T00:00:00Z' WHERE job_id=%s AND status='running'" % ls)
out = expect('list: an old silent run is stalled', 0, 'STALLED? step', 'job', 'list')
failed += [] if 'failover %s --reason stalled' % ls in out else ['list did not print the failover command']
expect('list takes no arguments', 2, 'run_job.py', 'job', 'list', 'x')
env['AIDE_MODELS_FILE'] = fixed

# audit: read only; OPEN-RUN, NO-BEGIN, NO-RUN, ORPHAN-RUN in a state folder of its own
real_state = env['AIDE_STATE_DIR']
env['AIDE_STATE_DIR'] = os.path.join(tmp, 'audit-state')
out = expect('audit with no database prints nothing and passes', 0, '', 'job', 'audit')
failed += [] if out.strip() == '' else ['audit with no database printed: ' + out]
expect('audit takes no arguments', 2, 'run_job.py', 'job', 'audit', 'x')
au = job_of(expect('audit job dispatched', 0, 'model:', 'job', *dispatch(type='autype', title='Au')))
expect('audit job begins', 0, 'step 1/3', 'job', 'step_begin', au)
out = expect('audit: a fresh run is not a problem', 0, '', 'job', 'audit')
failed += [] if out.strip() == '' else ['audit flagged a fresh run: ' + out]
sqlw("UPDATE job_steps SET updated='2020-01-01T00:00:00Z' WHERE job_id=%s" % au)
sqlw("UPDATE usage_runs SET started='2020-01-01T00:00:00Z' WHERE job_id=%s" % au)
db_file = os.path.join(env['AIDE_STATE_DIR'], 'staff.db')
before = open(db_file, 'rb').read()
out = expect('audit: an old open run is OPEN-RUN', 1, 'OPEN-RUN job %s step 1 run' % au, 'job', 'audit')
failed += [] if open(db_file, 'rb').read() == before else ['audit changed the database file']
sqlw("UPDATE job_steps SET status='waiting' WHERE job_id=%s" % au)
sqlw("UPDATE jobs SET updated='2020-01-01T00:00:00Z' WHERE job_id=%s" % au)
out = expect('audit: an open run of a waiting step is ORPHAN-RUN', 1, 'ORPHAN-RUN run', 'job', 'audit')
failed += [] if 'NO-BEGIN job %s step 1' % au in out else ['audit missed NO-BEGIN: ' + out]
sqlw("UPDATE job_steps SET status='done' WHERE job_id=%s AND step_seq=1" % au)
sqlw("DELETE FROM usage_runs WHERE job_id=%s" % au)
expect('audit: a done step with no run is NO-RUN', 1, 'NO-RUN job %s step 1' % au, 'job', 'audit')
sqlw("INSERT INTO usage_runs (step_id, job_id, started, ended) SELECT step_id, job_id, '2020-01-01T00:00:00Z', '2020-01-01T00:01:00Z' FROM job_steps WHERE job_id=%s AND step_seq=1" % au)
out = expect('audit: only the waiting next step is left', 1, 'NO-BEGIN job %s step 2' % au, 'job', 'audit')
failed += [] if 'NO-RUN' not in out and 'OPEN-RUN' not in out else ['audit kept a fixed problem: ' + out]
env['AIDE_STATE_DIR'] = real_state

# --- Job 217: a step held by a dead session is released by step_release; a busy holder is refused; the job's
# state is printed; a second failover waits for the model it moved to; a wrong cooldown can be cleared ---
# OpenCode's turn record: ses_busy is in a turn, ses_dead's turn ended (interrupted), ses_nobody has no record.
hold_db = os.path.join(tmp, 'hold.db')
hc = sqlite3.connect(hold_db)
hc.execute('CREATE TABLE session_v2 (id TEXT, tokens_input INT, tokens_output INT, tokens_reasoning INT, '
           'tokens_cache_read INT, tokens_cache_write INT, time_busy INT, time_idle INT, idle_outcome TEXT)')
hc.execute('CREATE TABLE session_message (session_id TEXT, time_updated INT)')
hc.executemany('INSERT INTO session_v2 (id, time_busy, time_idle, idle_outcome) VALUES (?, ?, ?, ?)',
               [('ses_busy', 1000, None, None), ('ses_dead', 1000, 2000, 'interrupted')])
hc.commit()
hc.close()
env['AIDE_OPENCODE_DB'] = hold_db
env['AIDE_MODELS_FILE'] = fixed
ASST = 'ses_asst'   # the assistant: a session that never worked on these jobs


# The job number from the output of dispatch, so that the next command can name it.
def job_id_of(out):
    return out.split('job: ')[1].split()[0]


# Run one write on the scratch staff.db of this test, with its arguments.
def sql_do(q, args=()):
    c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
    c.execute(q, args)
    c.commit()
    c.close()


hsteps = write('hold2.txt', 'Step one\nStep two\n')

# a busy holder: its step is not released, by anyone
bj = job_id_of(expect('busy: dispatch', 0, 'model:', 'job', *dispatch(title='Busy', steps=hsteps)))
expect('busy: the holder begins step 1', 0, 'step 1/2', 'job', 'step_begin', bj, sid='ses_busy')
expect('busy: the assistant cannot release it', 1, 'is busy', 'job', 'step_release', bj, '--reason', 'try', sid=ASST)
expect('busy: the holder cannot release its own step', 1, 'is busy', 'job', 'step_release', bj, '--reason', 'try', sid='ses_busy')
failed += [] if sql("SELECT status, session_id FROM job_steps WHERE job_id=%s AND step_seq=1 ORDER BY step_id DESC LIMIT 1" % bj) \
    == [('running', 'ses_busy')] else ['a refused release changed the step']

# a dead holder: step 1 done, step 2 begun, then the turn ended without step_complete
dj = job_id_of(expect('dead: dispatch', 0, 'model:', 'job', *dispatch(title='Dead', steps=hsteps)))
expect('dead: holder begins step 1', 0, 'step 1/2', 'job', 'step_begin', dj, sid='ses_dead')
expect('dead: holder completes step 1, with evidence', 0, 'continue', 'job', 'step_complete', dj, '--note', 'wrote a.txt',
       '--evidence', evid, sid='ses_dead')
expect('dead: holder begins step 2, then its turn ends', 0, 'step 2/2', 'job', 'step_begin', dj, sid='ses_dead')
expect('dead: the assistant cannot complete it: the refusal names the release', 1, 'step_release', 'job',
       'step_complete', dj, '--note', 'x', sid=ASST)
expect('dead: a new step_begin is refused with the release', 1, 'step_release', 'job', 'step_begin', dj, sid=ASST)

# the attempt limit: two resets are under it, the third is refused, and the refusal names the release
expect('dead: reset 1 (under the limit)', 0, 'state of job %s so far' % dj, 'job', 'step_reset', dj, '--reason', 'first', sid=ASST)
expect('dead: the holder begins again', 0, 'step 2/2', 'job', 'step_begin', dj, sid='ses_dead')
expect('dead: reset 2 (under the limit)', 0, 'reset %s step 2' % dj, 'job', 'step_reset', dj, '--reason', 'second', sid=ASST)
expect('dead: the holder begins a third time', 0, 'step 2/2', 'job', 'step_begin', dj, sid='ses_dead')
expect('dead: reset 3 is refused, and names the release', 1, 'step_release', 'job', 'step_reset', dj, '--reason', 'third', sid=ASST)
expect('dead: release needs a reason', 1, '--reason is needed', 'job', 'step_release', dj, sid=ASST)
out = expect('dead: the idle holder is released past the limit', 0, 'released %s step 2' % dj, 'job', 'step_release', dj,
             '--reason', 'worker interrupted before step_complete', sid=ASST)
failed += [] if all(x in out for x in ('state of job %s so far' % dj, 'wrote a.txt', 'continue this step 2', ' M f.txt')) \
    else ['release did not print the state of the job: ' + out]
row = sql("SELECT status, reason FROM job_steps WHERE job_id=%s AND step_seq=2 ORDER BY step_id DESC LIMIT 1" % dj)[0]
failed += [] if row[0] == 'waiting' and row[1] == ('released: holder session ses_dead is idle (last turn interrupted): '
                                                    'worker interrupted before step_complete') \
    else ['the released step row does not keep the reason: %r' % (row,)]
failed += [] if sql("SELECT outcome FROM usage_runs WHERE job_id=%s ORDER BY run_id DESC LIMIT 1" % dj) == [('released',)] \
    else ['the held run was not closed as released']
failed += [] if sql("SELECT COUNT(*) FROM job_history WHERE job_id=%s AND event='release'" % dj) == [(1,)] else ['no history entry for the release']
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % dj) == [('waiting',)] else ['the job is not waiting after the release']
expect('dead: nothing running after the release', 1, 'is waiting', 'job', 'step_release', dj, '--reason', 'again', sid=ASST)
expect('dead: a new worker begins the released step, which says why', 0, 'it failed before: released', 'job', 'step_begin', dj, sid='ses_new')
expect('dead: the new worker completes the last step', 0, 'is judging', 'job', 'step_complete', dj, '--note', 'done', sid='ses_new')

# a holder with no turn record is not released: the tool cannot tell that it is gone
uj = job_id_of(expect('unknown: dispatch', 0, 'model:', 'job', *dispatch(title='Unknown', steps=hsteps)))
expect('unknown: the holder begins', 0, 'step 1/2', 'job', 'step_begin', uj, sid='ses_nobody')
expect('unknown: the holder is not released', 1, 'cannot tell', 'job', 'step_release', uj, '--reason', 'x', sid=ASST)

# a failover prints the state; a second failover waits until the model it moved to has started a run
env['AIDE_MODELS_FILE'] = write('dr.md', rung('dr/one') + rung('dr/two') + rung('dr/three'))
dr = job_id_of(expect('double: dispatch on dr/one', 0, 'model: dr/one', 'job', *dispatch(type='drtype', model='dr/one', title='Double', steps=hsteps)))
out = expect('double: first failover moves to dr/two, with the state', 0, 'model: dr/two', 'job', 'failover', dr, '--reason', 'stream error')
failed += [] if 'state of job %s so far' % dr in out and '--- prompt ---' in out else ['failover printed no state: ' + out]
out = expect('double: a second failover is refused until dr/two starts a run', 1, 'has not started a run', 'job', 'failover', dr, '--reason', 'again')
failed += [] if 'Launch the prompt that the failover printed, on dr/two' in out and 'step_begin %s' % dr in out else ['the refusal does not say what to do: ' + out]
failed += [] if sql("SELECT COUNT(*) FROM model_cooldowns WHERE model='dr/two'") == [(0,)] else ['the refused failover put dr/two on cooldown']
failed += [] if sql("SELECT model FROM jobs WHERE job_id=%s" % dr) == [('dr/two',)] else ['the refused failover moved the job']
run('job', 'step_begin', dr)   # dr/two starts its run
expect('double: once dr/two has started, the next failover is allowed', 0, 'model: dr/three', 'job', 'failover', dr, '--reason', 'timeout')

# usage clear: a wrong cooldown is removed, logged; a model that really failed today keeps its cooldown
env['AIDE_MODELS_FILE'] = fixed
expect('clear: cooldown set', 0, 'cooldown cl/x until', 'usage', 'cooldown', 'cl/x', '2999-01-01T00:00:00Z', 'rate limit')
expect('clear: --reason is needed', 2, 'usage.py', 'usage', 'clear', 'cl/x')
expect('clear: a model with no cooldown is refused', 1, 'has no cooldown', 'usage', 'clear', 'cl/none', '--reason', 'x')
now_ = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')   # the stored UTC form
sql_do("INSERT INTO usage_runs (step_id, job_id, provider, model, type, difficulty, started, ended, outcome, error) "
       "VALUES (NULL, ?, 'cl', 'cl/bad', 'x', 1, ?, ?, 'failover', 'cl/bad: payment required (billing)')", (dj, now_, now_))
sql_do("INSERT OR REPLACE INTO model_cooldowns (model, until, reason) VALUES ('cl/bad', '2999-01-01T00:00:00Z', 'failover')")
expect('clear: a model that really failed today keeps its cooldown', 1, 'really failed', 'usage', 'clear', 'cl/bad', '--reason', 'not wrong')
sql_do("INSERT INTO usage_runs (step_id, job_id, provider, model, type, difficulty, started, ended, outcome, error) "
       "VALUES (NULL, ?, 'cl', 'cl/haiku', 'x', 1, ?, ?, 'failover', 'cl/other: payment required (billing error)')", (dj, now_, now_))
sql_do("INSERT OR REPLACE INTO model_cooldowns (model, until, reason) VALUES ('cl/haiku', '2999-01-01T00:00:00Z', 'failover job 215')")
expect('clear: a wrong cooldown is removed, with the reason', 0, 'cooldown cl/haiku cleared', 'usage', 'clear', 'cl/haiku',
       '--reason', 'billing error of cl/other, not of this model')
failed += [] if sql("SELECT COUNT(*) FROM model_cooldowns WHERE model='cl/haiku'") == [(0,)] else ['the cooldown is still there']
failed += [] if sql("SELECT text FROM job_history WHERE event='cooldown-clear' ORDER BY history_id DESC LIMIT 1") \
    and 'billing error of cl/other' in sql("SELECT text FROM job_history WHERE event='cooldown-clear' ORDER BY history_id DESC LIMIT 1")[0][0] \
    else ['the clear is not in the history']

if failed:
    print('FAILED %d of %d' % (len(failed), len(failed) + passed))
    for f in failed:
        print(' -', f)
    sys.exit(1)
print('passed %d' % passed)
