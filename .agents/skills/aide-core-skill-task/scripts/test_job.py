#!/usr/bin/env python3
"""Known results and attacks for job.py / staffdb_v2.py / usage.py. Run: python3 -I test_job.py"""
import os
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SKILLS = os.path.join(HERE, '..', '..')
TOOLS = {n: os.path.join(SKILLS, 'aide-core-skill-%s' % n, 'scripts', f)
         for n, f in (('task', 'job.py'), ('usage', 'usage_v2.py'), ('staffdb', 'staffdb_v2.py'))}
failed, passed = [], 0
tmp = tempfile.mkdtemp()
env = dict(os.environ, AIDE_STATE_DIR=os.path.join(tmp, 'state'), AIDE_OPENCODE_DB=os.path.join(tmp, 'oc.db'))
env.pop('OPENCODE_SESSION_ID', None)


def run(tool, *args, sid=None):
    e = dict(env)
    if sid is not None:
        e['OPENCODE_SESSION_ID'] = sid
    p = subprocess.run([sys.executable, '-I', TOOLS.get(tool, tool), *args], env=e, capture_output=True, text=True)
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
reqs = write('reqs.txt', '# comment\na.txt exists [mechanical]\nLooks clean\n')
evid = write('a.txt', 'x')


def rung(model, after='none', note='', use='any', cost='cost'):
    return '| 1 | `%s` | %s | %s | %s | %s |\n' % (model, use, cost, note, after)


env['AIDE_MODELS_FILE'] = fixed = write('ladder.md', rung('claude-agent/haiku#low') + rung('claude-agent/sonnet#low')
    + rung('google/gemini-3.5-flash-lite#low', note='500 RPD', cost='free tier') + rung('google/gemini-3.8-flash#low', note='20 RPD', cost='free tier'))


def dispatch(**o):
    d = dict(agent='coder', type='code', difficulty='2', title='Demo', steps=steps, requirements=reqs,
              model='claude-agent/sonnet')
    d.update(o)
    return ['dispatch'] + [x for k, v in d.items() for x in ('--' + k, v)]


# --- dispatch ---
out = expect('dispatch', 0, 'model: claude-agent/sonnet', 'task', *dispatch())
assert_hidden = 'Write b.txt' not in out.split('--- prompt ---')[0]
failed += [] if assert_hidden else ['dispatch leaks the step list before the prompt section']
failed += [] if sql("SELECT cleared FROM job_dashboard WHERE job_id=1") == [(0,)] else ['no dashboard row']
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=1") == [(3,)] else ['wrong step count']
failed += [] if sql("SELECT COUNT(*) FROM job_validations WHERE job_id=1") == [(2,)] else ['wrong requirement count']

for bad in ('6', '-1', '2.5', '', 'x', '02'):
    expect('difficulty %r' % bad, 1, '', 'task', *dispatch(difficulty=bad, title='bad%s' % bad))
expect('empty steps', 1, 'at least one', 'task', *dispatch(steps=write('empty.txt', '# only\n\n'), title='e1'))
expect('missing file', 1, 'store error', 'task', *dispatch(steps='/no/such', title='e2'))
failed += [] if sql("SELECT COUNT(*) FROM jobs") == [(1,)] else ['a refused dispatch left rows']
failed += [] if sql("SELECT COUNT(*) FROM job_dashboard") == [(1,)] else ['a refused dispatch left a dashboard row']

# --- order: nothing out of turn ---
expect('complete before begin', 1, 'job 1 is waiting', 'task', 'step_complete', '1', '--note', 'n')
expect('gate before work', 1, 'no step of job', 'task', 'step_gate', '1', 'pass')
expect('close early', 1, 'not done', 'task', 'close', '1')
expect('score early', 1, 'after it is done', 'usage', 'record', '1', '5')
expect('unknown job', 1, 'no such job', 'task', 'step_begin', '999')
expect('bad job id', 1, 'bad job id', 'task', 'step_begin', 'nope')

out = expect('begin 1', 0, 'step 1/3: Write a.txt', 'task', 'step_begin', '1', '--quota', '50')
expect('begin again', 0, 'step 1/3', 'task', 'step_begin', '1', '--quota', '50')
failed += [] if sql("SELECT COUNT(*) FROM usage_runs WHERE job_id=1") == [(1,)] else ['repeated begin started a second run']
expect('bad quota', 1, 'percent', 'task', 'step_complete', '1', '--note', 'n', '--quota', 'nan')
expect('empty note', 1, '--note', 'task', 'step_complete', '1', '--note', '   ')
expect('false evidence', 1, 'no such evidence', 'task', 'step_complete', '1', '--note', 'n', '--evidence', '/no')
expect('complete 1', 0, 'continue', 'task', 'step_complete', '1', '--note', "it's\ndone; DROP", '--evidence', evid, '--quota', '48')
expect('double complete', 1, 'run step_begin first', 'task', 'step_complete', '1', '--note', 'again')

# --- self-approval: the session that worked a step cannot gate/judge/close/score it ---
expect('begin 2 as worker', 0, 'step 2/3 [gate]', 'task', 'step_begin', '1', sid='ses_worker1')
expect('complete 2 as worker', 0, 'wait:', 'task', 'step_complete', '1', '--note', 'b done', sid='ses_worker1')
expect('same session cannot gate', 1, 'only the assistant', 'task', 'step_gate', '1', 'pass', sid='ses_worker1')
expect('assistant (no session) can gate', 0, 'passed 1 step 2', 'task', 'step_gate', '1', 'pass')
expect('begin 3', 0, 'step 3/3: Write c.txt', 'task', 'step_begin', '1')
expect('complete 3: job judging', 0, 'is judging', 'task', 'step_complete', '1', '--note', 'c done')

# --- judging ---
expect('judge needs --judge', 1, '--judge is needed', 'task', 'judge', '1', '1', 'pass')
expect('judge req 1', 0, 'judged 1: passed', 'task', 'judge', '1', '1', 'pass', '--judge', 'script')
expect('judge req 2 fails job', 0, 'job 1 is failed', 'task', 'judge', '1', '2', 'fail', '--judge', 'claude-agent/sonnet', '--reason', 'messy')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=1") == [('failed',)] else ['job did not fail when a requirement failed']
expect('score a failed job', 1, 'job 1 is failed', 'usage', 'record', '1', '5')

# --- redo path on a fresh job: step_gate fail creates a new row, keeps the old ---
out = expect('dispatch 2', 0, 'job: 2', 'task', *dispatch(title='Redo'))
run('task', 'step_begin', '2'); run('task', 'step_complete', '2', '--note', 'a done')
run('task', 'step_begin', '2'); run('task', 'step_complete', '2', '--note', 'bad b')
expect('gate fail needs reason', 1, '--reason is needed', 'task', 'step_gate', '2', 'fail')
expect('gate fail', 0, 'redo created', 'task', 'step_gate', '2', 'fail', '--reason', 'not good enough')
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=2 AND step_seq=2") == [(2,)] else ['no redo row created']
failed += [] if sql("SELECT status FROM job_steps WHERE job_id=2 AND step_seq=2 ORDER BY step_id LIMIT 1") == [('rejected',)] else ['old attempt not marked rejected']
expect('begin after redo', 0, 'step 2/3 [gate]', 'task', 'step_begin', '2')
expect('redo shows old reason', 0, 'it failed before: not good enough', 'task', 'step_begin', '2')

# MAX_TRIES: fail the same step body repeatedly (2 rows exist already: original + 1 redo)
run('task', 'step_complete', '2', '--note', 'still bad')
expect('2nd redo (tries=2, under max)', 0, 'redo created', 'task', 'step_gate', '2', 'fail', '--reason', 'try 1')
run('task', 'step_begin', '2'); run('task', 'step_complete', '2', '--note', 'still bad')
expect('max tries', 1, 'failed 3 times', 'task', 'step_gate', '2', 'fail', '--reason', 'try 2')

# --- backlog: a job with no steps yet ---
expect('backlog dispatch', 0, 'status: backlog', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
       '--difficulty', '1', '--title', 'Later', '--status', 'backlog')
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=(SELECT job_id FROM jobs WHERE title='Later')") == [(0,)] else ['backlog job got steps']

# --- private never a free model ---
expect('private refuses free model', 1, 'never goes to one', 'task', *dispatch(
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
out = expect('backlog dispatch 2', 0, 'status: backlog', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '2', '--title', 'Later2', '--status', 'backlog')
backlog_job = out.split('job: ')[1].split('\n')[0].strip()
expect('activate needs steps', 1, '--steps is needed', 'task', 'dispatch', '--job', backlog_job)
expect('activate', 0, 'model:', 'task', 'dispatch', '--job', backlog_job, '--steps', steps, '--requirements', reqs)
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % backlog_job) == [('waiting',)] else ['activate did not move status to waiting']
failed += [] if sql("SELECT COUNT(*) FROM job_steps WHERE job_id=%s" % backlog_job) == [(3,)] else ['activate did not add steps']
expect('activate twice refused', 1, 'not backlog', 'task', 'dispatch', '--job', backlog_job, '--steps', steps)

# --- depends_on: a backlog job blocked on another job cannot be activated ---
out = expect('backlog dispatch 3 (blocker)', 0, 'status: backlog', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Blocker', '--status', 'backlog')
blocker = out.split('job: ')[1].split('\n')[0].strip()
out = expect('backlog dispatch 4 (blocked)', 0, 'status: backlog', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Blocked', '--status', 'backlog')
blocked = out.split('job: ')[1].split('\n')[0].strip()
run('staffdb', 'edit', blocked, 'title', 'Blocked')   # no-op edit, just to prove edit still works pre-dependency
sql_conn_path = os.path.join(env['AIDE_STATE_DIR'], 'staff.db')
c2 = sqlite3.connect(sql_conn_path)
c2.execute("UPDATE jobs SET meta = ? WHERE job_id = ?", ('{"depends_on": [%s]}' % blocker, blocked))
c2.commit(); c2.close()
expect('blocked activation refused', 1, 'not yet done', 'task', 'dispatch', '--job', blocked, '--steps', steps)

# --- step_reset: a running, not-yet-completed step whose worker is gone ---
out = expect('dispatch 5', 0, 'model:', 'task', *dispatch(title='Reset'))
rj = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', rj, sid='ses_worker5')
expect('reset needs reason', 1, '--reason is needed', 'task', 'step_reset', rj)
expect('reset', 0, 'reset %s step 1' % rj, 'task', 'step_reset', rj, '--reason', 'provider failed before any work')
failed += [] if sql("SELECT status, session_id FROM job_steps WHERE job_id=%s AND step_seq=1 ORDER BY step_id DESC LIMIT 1" % rj) == [('waiting', '')] else ['reset did not create a clean new row']
failed += [] if sql("SELECT outcome FROM usage_runs WHERE job_id=%s" % rj) == [('stalled',)] else ['reset did not close the old run as stalled']
expect('reset again refused: nothing running', 1, 'no running step', 'task', 'step_reset', rj, '--reason', 'again')
expect('a fresh worker can begin after reset', 0, 'step 1/3', 'task', 'step_begin', rj, sid='ses_worker5b')
run('task', 'step_complete', rj, '--note', 'a done', sid='ses_worker5b')
run('task', 'step_begin', rj, sid='ses_worker5b'); run('task', 'step_complete', rj, '--note', 'b done', sid='ses_worker5b')   # gate step -> waiting_approval
expect('reset refuses a gated (waiting_approval) step: use step_gate fail instead', 1, 'no running step',
       'task', 'step_reset', rj, '--reason', 'x')

# --- bugs found by independent review (2026-12-22), confirmed and fixed ---
# cost_pct sign: begin at 50, complete at 48 must store +2 (quota spent), not -2
out = expect('dispatch 6', 0, 'model:', 'task', *dispatch(title='CostSign'))
rj = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', rj, '--quota', '50')
run('task', 'step_complete', rj, '--note', 'a', '--quota', '48')
failed += [] if sql("SELECT cost_pct FROM usage_runs WHERE job_id=%s" % rj) == [(2.0,)] else ['cost_pct sign is wrong']
# only one side given: cost stays NULL (unknown), not a nonsense number
run('task', 'step_begin', rj)
run('task', 'step_complete', rj, '--note', 'b')
failed += [] if sql("SELECT cost_pct FROM usage_runs WHERE job_id=%s ORDER BY run_id DESC LIMIT 1" % rj) == [(None,)] else ['cost_pct should be NULL when only one reading exists']
# usage_runs carries type/difficulty/provider from the start, not only when usage.record runs
failed += [] if sql("SELECT type, difficulty, provider FROM usage_runs WHERE job_id=%s LIMIT 1" % rj) == [('code', 2, 'claude-agent')] else ['usage_runs missing type/difficulty/provider at step_begin']

# empty --steps on activate is refused, not silently left waiting with no steps
out = expect('backlog dispatch 6', 0, 'status: backlog', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'EmptySteps', '--status', 'backlog')
eb = out.split('job: ')[1].split('\n')[0].strip()
expect('activate with empty steps file refused', 1, 'no real lines', 'task', 'dispatch', '--job', eb,
       '--steps', write('empty2.txt', '# only comments\n\n'))

# a job with zero requirements goes straight to done, not stuck in judging forever
out = expect('dispatch 7, no requirements file', 0, 'model:', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'NoReqs', '--steps', write('onestep.txt', 'Do one thing\n'), '--requirements',
             write('noreqs.txt', '# nothing here\n'))
nr = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', nr)
expect('finishes straight to done with no requirements', 0, 'no requirements to judge', 'task', 'step_complete', nr, '--note', 'done')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % nr) == [('done',)] else ['job with 0 requirements did not reach done']

# a bad validation id refuses cleanly instead of crashing (needs a job actually in judging)
out = expect('dispatch 8, for judge crash test', 0, 'model:', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'JudgeCrash', '--steps', write('onestep2.txt', 'Do one thing\n'))
jc = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', jc); run('task', 'step_complete', jc, '--note', 'done')
expect('bad validation id refused, not a crash', 1, 'bad requirement id', 'task', 'judge', jc, 'notanumber', 'pass', '--judge', 'human')

# --- step_reset must work even when the ASSISTANT's own session accidentally claimed the step ---
# (the real incident: the assistant ran step_begin itself to inspect state, claiming it)
out = expect('dispatch 9, for self-claim test', 0, 'model:', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'SelfClaim', '--steps', write('onestep3.txt', 'Do one thing\n'))
sc = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', sc)   # no sid kwarg: this is "the assistant's own session" in this test harness
expect('assistant can reset its own accidental claim', 0, 'reset %s step 1' % sc, 'task', 'step_reset', sc, '--reason', 'accidental claim')
expect('a worker can begin after the assistant self-resets', 0, 'step 1/1', 'task', 'step_begin', sc, sid='ses_fresh')

# Known, bounded limitation (also flagged by independent review): step_reset cannot perfectly tell
# the assistant's own accidental claim apart from a worker resetting its own step, since both share
# the same session-id signal. It IS bounded: the same session self-resetting the SAME step a second
# time is refused (the earlier rejected row still carries that session), and the shared MAX_TRIES
# budget caps how many times any one step_seq can be redone at all, by either path.
out = expect('dispatch 10, bounded self-reset', 0, 'model:', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'RealWorker', '--steps', write('onestep4.txt', 'Do one thing\n'))
rw = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', rw, sid='ses_realworker')
expect('a session may reset the one step it just began (bounded, not a security boundary)', 0, 'reset %s step 1' % rw,
       'task', 'step_reset', rw, '--reason', 'retrying', sid='ses_realworker')
run('task', 'step_begin', rw, sid='ses_realworker')
expect('the SAME session cannot reset the same step a second time', 1, 'this session worked on job',
       'task', 'step_reset', rw, '--reason', 'again', sid='ses_realworker')

# --- human override after a job already reached done or failed ---
out = expect('dispatch 11, for override test', 0, 'model:', 'task', 'dispatch', '--agent', 'coder', '--type', 'code',
             '--difficulty', '1', '--title', 'Override', '--steps', write('onestep5.txt', 'Do one thing\n'),
             '--requirements', write('onereq.txt', 'Looks right\n'))
ov = out.split('job: ')[1].split('\n')[0].strip()
ovv = sql("SELECT validation_id FROM job_validations WHERE job_id=%s" % ov)[0][0]
run('task', 'step_begin', ov); run('task', 'step_complete', ov, '--note', 'done')
expect('model judge fails it', 0, 'job %s is failed' % ov, 'task', 'judge', ov, str(ovv), 'fail', '--judge', 'some-model')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % ov) == [('failed',)] else ['job did not fail']
expect('a model cannot reopen a failed job', 1, 'only --judge human may revise', 'task', 'judge', ov, str(ovv), 'pass', '--judge', 'some-model')
expect('a human CAN reopen it and flip it to done', 0, 'job %s is done' % ov, 'task', 'judge', ov, str(ovv), 'pass', '--judge', 'human')
failed += [] if sql("SELECT status FROM jobs WHERE job_id=%s" % ov) == [('done',)] else ['human override did not flip the job back to done']

# --- end-to-end: usage_estimates must reflect real begin()/complete() writes, not just hand-seeded rows ---
# (the independent review found the earlier tests only ever hand-inserted usage_runs rows with
# type/difficulty already set, which hid the real bug: step_begin itself wrote neither)
run('usage', 'record', nr, '5')   # nr: the earlier 'NoReqs' job, already done
failed += [] if sql("SELECT model, type, difficulty, n FROM usage_estimates WHERE model='claude-agent/sonnet'") else \
    ['usage_estimates has no row from a real dispatch+begin+complete+record flow']

# --- --private is persisted in meta, not just checked at dispatch time and forgotten ---
out = expect('private job persists it', 0, 'model:', 'task', *dispatch(title='PrivJob', model='claude-agent/sonnet', private='yes'))
pj = out.split('job: ')[1].split('\n')[0].strip()
failed += [] if sql("SELECT meta FROM jobs WHERE job_id=%s" % pj) == [('{"private": true}',)] else ['--private yes was not persisted in meta']
out = expect('non-private job persists it too', 0, 'model:', 'task', *dispatch(title='NotPriv'))
npj = out.split('job: ')[1].split('\n')[0].strip()
failed += [] if sql("SELECT meta FROM jobs WHERE job_id=%s" % npj) == [('{"private": false}',)] else ['private: false was not persisted']

# --- interrupted workflow: a row inserted at an active step_seq (direct DB edit, not an API
# path job.py exposes) must never orphan the real worker or send the job backwards ---
out = expect('dispatch 12, interrupt probe', 0, 'model:', 'task', *dispatch(title='Interrupt',
             steps=write('threestep.txt', 'Step A\nStep B\nStep C\n')))
ip = out.split('job: ')[1].split('\n')[0].strip()
run('task', 'step_begin', ip)
c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
c.execute("INSERT INTO job_steps (job_id, step_seq, step, status, updated) VALUES (?, 1, 'INSERTED mid-flight', 'waiting', ?)",
          (ip, '2026-01-01T00:00:00Z'))
c.commit(); c.close()
expect('the real worker can still complete its genuinely running step', 0, 'continue', 'task',
       'step_complete', ip, '--note', 'done with Step A')
expect('the job does not go backwards to the inserted zombie row', 0, 'step 2/3: Step B', 'task', 'step_begin', ip)

if failed:
    print('FAILED %d of %d' % (len(failed), len(failed) + passed))
    for f in failed:
        print(' -', f)
    sys.exit(1)
print('passed %d' % passed)
