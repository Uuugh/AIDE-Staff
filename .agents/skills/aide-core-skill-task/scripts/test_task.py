#!/usr/bin/env python3
"""Known results and attacks. Run: python3 -I test_task.py  (AIDE_REAL_DB=copy.db also checks an upgrade)"""
import concurrent.futures
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SKILLS = os.path.join(HERE, '..', '..')
TOOLS = {n: os.path.join(SKILLS, 'aide-core-skill-%s' % n, 'scripts', f)
         for n, f in (('task', 'task.py'), ('usage', 'usage.py'), ('staffdb', 'staffdb.py'))}
OLD = os.path.join(SKILLS, 'aide-assistant-skill-todo', 'scripts', 'staffdb.py')
failed, passed = [], 0
tmp = tempfile.mkdtemp()
env = dict(os.environ, AIDE_STATE_DIR=os.path.join(tmp, 'state'), AIDE_OPENCODE_DB=os.path.join(tmp, 'oc.db'))
env.pop('OPENCODE_SESSION_ID', None)


def run(tool, *args):
    p = subprocess.run([sys.executable, '-I', TOOLS.get(tool, tool), *args], env=env, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def expect(name, code, text, tool, *args):
    global passed
    got, out = run(tool, *args)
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


def dispatch(task, **o):
    d = dict(agent='coder', type='code', difficulty='2', title='Demo', steps=steps)
    d.update(o)
    return ['dispatch', task] + [x for k, v in d.items() for x in ('--' + k, v)]


def old_lines(text):
    """The old status output without the tasks this test adds (they have no old workflow)."""
    return [x for x in text.splitlines() if not x.endswith('no workflow loaded') and not x.startswith('old1 ')]


# the whole suite runs on a copy of the real database when one is given
real = os.environ.get('AIDE_REAL_DB')
if real:
    os.makedirs(env['AIDE_STATE_DIR'])
    shutil.copy(real, os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
    before = old_lines(run(OLD, 'status')[1])

def rung(model, after='none', note='', use='any', cost='cost'):
    return '| 1 | `%s` | %s | %s | %s | %s |\n' % (model, use, cost, note, after)


env['AIDE_MODELS_FILE'] = fixed = write('ladder.md', rung('claude-agent/haiku#low') + rung('claude-agent/sonnet#low')
    + rung('google/gemini-3.5-flash-lite#low', note='500 RPD') + rung('google/gemini-3.8-flash#low', note='20 RPD'))

# the "Use for" column
env['AIDE_MODELS_FILE'] = write('use.md', rung('m/sum', use='summary') + rung('m/code', use='code') + rung('m/easy', use='research, easy'))
expect('matches the task type', 0, 'm/code', 'usage', 'pick', 'code', '3')
expect('easy tasks take easy rows', 0, 'm/easy', 'usage', 'pick', 'chore', '1')
expect('no match: ladder order', 0, 'm/sum', 'usage', 'pick', 'chore', '4')
env['AIDE_MODELS_FILE'] = fixed

# dispatch
out = expect('dispatch', 0, 'model: claude-agent/haiku', 'task', *dispatch('t1'))
assert_hidden = 'Write b.txt' not in out
failed += [] if assert_hidden else ['prompt leaks the subtask list']
failed += [] if sql("SELECT cleared FROM dashboard WHERE task_id='t1'") == [(0,)] else ['no dashboard row']
expect('duplicate', 1, 'task exists', 'task', *dispatch('t1'))
for bad in ('6', '-1', '2.5', '', 'x', '02'):
    expect('difficulty %r' % bad, 1, '', 'task', *dispatch('bad', difficulty=bad))
for bad in ('a b', '../x', "x';DROP TABLE task;--", '', '-x', 'a.b', 'a#checks', 'x' * 200):
    expect('task id %r' % bad[:20], 1, 'refused', 'task', *dispatch(bad))
expect('empty steps', 1, 'at least one', 'task', *dispatch('e', steps=write('empty', '# only\n\n')))
expect('gate-only line', 1, 'empty', 'task', *dispatch('e', steps=write('g', '[gate]\n')))
expect('missing file', 1, 'store error', 'task', *dispatch('e', steps='/no/such'))
failed += [] if sql("SELECT COUNT(*) FROM task WHERE flow='task'") == [(1,)] else ['a refused dispatch left rows']
failed += [] if sql("SELECT COUNT(*) FROM dashboard") == [(1,)] else ['a refused dispatch left a dashboard row']

# order: nothing out of turn
expect('complete before begin', 1, 'subtask_begin first', 'task', 'subtask_complete', 't1', '--note', 'n')
expect('gate before work', 1, 'waits for a gate', 'task', 'subtask_gate', 't1', 'pass')
expect('close early', 1, 'is open', 'task', 'close', 't1')
expect('score early', 1, 'after its last', 'usage', 'record', 't1', '5')
expect('unknown task', 1, 'no such task', 'task', 'subtask_begin', 'nope')
out = expect('begin 1', 0, 'subtask 1/3: Write a.txt', 'task', 'subtask_begin', 't1', '--quota', '50')
expect('begin again', 0, 'subtask 1/3', 'task', 'subtask_begin', 't1', '--quota', '50')
failed += [] if sql("SELECT COUNT(*) FROM run") == [(1,)] else ['repeated begin started a second run']
expect('bad quota', 1, 'percent', 'task', 'subtask_complete', 't1', '--note', 'n', '--quota', 'nan')
expect('empty note', 1, '--note', 'task', 'subtask_complete', 't1', '--note', '   ')
expect('false evidence', 1, 'no such evidence', 'task', 'subtask_complete', 't1', '--note', 'n', '--evidence', '/no')
expect('complete 1', 0, 'continue', 'task', 'subtask_complete', 't1', '--note', "it's\ndone; DROP", '--evidence', evid,
       '--quota', '48')
failed += [] if sql("SELECT pct_start - pct_end FROM run") == [(2.0,)] else ['cost not recorded']
expect('double complete', 1, 'subtask_begin first', 'task', 'subtask_complete', 't1', '--note', 'again')
expect('begin 2', 0, 'subtask 2/3 [gate]', 'task', 'subtask_begin', 't1')
expect('complete 2 gated', 0, 'wait', 'task', 'subtask_complete', 't1', '--note', 'b')
expect('cannot walk past gate', 1, 'waits for the assistant', 'task', 'subtask_begin', 't1')
expect('cannot complete gate', 1, 'is waiting', 'task', 'subtask_complete', 't1', '--note', 'b')
expect('fail needs cause', 1, '--cause', 'task', 'subtask_gate', 't1', 'fail', '--reason', 'r')
expect('fail needs reason', 1, '--reason', 'task', 'subtask_gate', 't1', 'fail', '--cause', 'work')
expect('pass takes no options', 1, 'no options', 'task', 'subtask_gate', 't1', 'pass', '--amend', 'x')
expect('fail with amend', 0, 'cause: subtask', 'task', 'subtask_gate', 't1', 'fail', '--cause', 'subtask',
       '--reason', 'vague', '--amend', 'Write b.txt with one line')
out = expect('amended is sent', 0, 'Write b.txt with one line', 'task', 'subtask_begin', 't1')
failed += [] if 'it failed before: vague' in out else ['reason not sent']
expect('complete 2', 0, 'wait', 'task', 'subtask_complete', 't1', '--note', 'b2')
expect('pass', 0, 'resume the subagent', 'task', 'subtask_gate', 't1', 'pass')
expect('pass twice', 1, 'waits for a gate', 'task', 'subtask_gate', 't1', 'pass')
run('task', 'subtask_begin', 't1')
expect('last subtask', 0, 'start the reviewer on task t1.validate', 'task', 'subtask_complete', 't1', '--note', 'c')

# validation
expect('close before validation', 1, 'validation has not passed', 'task', 'close', 't1')
expect('reviewer sees work', 0, 'work under review', 'task', 'subtask_begin', 't1.validate')
expect('verdict is gated', 0, 'wait', 'task', 'subtask_complete', 't1.validate', '--note', 'FAIL b is wrong')
expect('cannot pass a FAIL verdict', 1, 'verdict is FAIL', 'task', 'subtask_gate', 't1.validate', 'pass')
expect('validation fail needs pos', 1, '--pos', 'task', 'subtask_gate', 't1', 'fail', '--cause', 'work', '--reason', 'r')
expect('validation fail', 0, 'failed t1 2', 'task', 'subtask_gate', 't1', 'fail', '--cause', 'work', '--reason', 'b',
       '--pos', '2')
failed += [] if sql("SELECT COUNT(*) FROM task WHERE id='t1.validate'") == [(0,)] else ['old verdict kept']
for note in ('b3', 'c3'):
    run('task', 'subtask_begin', 't1')
    run('task', 'subtask_complete', 't1', '--note', note)
    run('task', 'subtask_gate', 't1', 'pass')
run('task', 'subtask_begin', 't1.validate')
expect('verdict word needed', 1, 'PASS or FAIL', 'task', 'subtask_complete', 't1.validate', '--note', 'looks fine')
run('task', 'subtask_complete', 't1.validate', '--note', 'PASS ran it')
expect('pass verdict', 0, 'validation passed', 'task', 'subtask_gate', 't1.validate', 'pass')
expect('close without score', 1, 'no quality score', 'task', 'close', 't1')
for bad in ('0', '6', '3.5', 'good'):
    expect('quality %r' % bad, 1, 'quality', 'usage', 'record', 't1', bad)
expect('record', 0, 'quality 4', 'usage', 'record', 't1', '4')
expect('close validate child', 1, 'not t1.validate', 'task', 'close', 't1.validate')
expect('close', 0, 'closed t1', 'task', 'close', 't1')
expect('close twice', 1, 'is closed', 'task', 'close', 't1')
expect('gate after close', 1, 'is closed', 'task', 'subtask_gate', 't1', 'fail', '--cause', 'work', '--reason', 'r', '--pos', '1')
expect('begin after close', 1, 'is closed', 'task', 'subtask_begin', 't1')

# usage
expect('pick uses score', 0, 'quality 4.0', 'usage', 'pick', 'code', '2')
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

# staffdb and dashboard
expect('read', 0, 't1 [closed]', 'staffdb', 'read', 't1')
expect('clear', 0, '', 'staffdb', 'clear', 't1')
failed += [] if sql("SELECT cleared, (SELECT phase FROM task WHERE id='t1') FROM dashboard WHERE task_id='t1'") == [(1, 'closed')] else ['clear changed more than the view']
expect('edit state refused', 1, 'only title', 'staffdb', 'edit', 't1', 'state', 'open')
expect('edit column injection', 1, 'only title', 'staffdb', 'edit', 't1', "title=1, state", 'x')
expect('usage error', 2, 'usage', 'task', 'subtask_gate', 't1')

# race: ten workers, one subtask
run('usage', 'check', 'anthropic', 'week', '90')
run('task', *dispatch('race'))
with concurrent.futures.ThreadPoolExecutor(10) as ex:
    codes = [r[0] for r in ex.map(lambda _: run('task', 'subtask_begin', 'race'), range(10))]
failed += [] if codes == [0] * 10 and sql("SELECT COUNT(*) FROM run WHERE task_id='race'") == [(1,)] else ['race begin %s' % codes]
with concurrent.futures.ThreadPoolExecutor(10) as ex:
    codes = sorted(r[0] for r in ex.map(lambda _: run('task', 'subtask_complete', 'race', '--note', 'n'), range(10)))
failed += [] if codes == [0] + [1] * 9 else ['race complete %s' % codes]

# own checks: they become the validate task, the last one gated, and survive a failed validation
checks = write('checks.txt', 'Check one\nCheck two\n')
run('task', *dispatch('own', steps=write('one', 'Only step\n'), checks=checks))
for attempt in (1, 2):
    run('task', 'subtask_begin', 'own')
    expect('own checks %d' % attempt, 0, 'start the reviewer', 'task', 'subtask_complete', 'own', '--note', 'n')
    expect('first check %d' % attempt, 0, 'subtask 1/2: Check one', 'task', 'subtask_begin', 'own.validate')
    expect('first check passes %d' % attempt, 0, 'continue', 'task', 'subtask_complete', 'own.validate', '--note', 'PASS')
    expect('second is gated %d' % attempt, 0, 'subtask 2/2 [gate]: Check two', 'task', 'subtask_begin', 'own.validate')
    run('task', 'subtask_complete', 'own.validate', '--note', 'FAIL')
    expect('reject work %d' % attempt, 0, 'failed own 1', 'task', 'subtask_gate', 'own', 'fail', '--cause', 'work',
           '--reason', 'r', '--pos', '1')

# automatic cost, and no self-approval
oc = sqlite3.connect(env['AIDE_OPENCODE_DB'])
oc.execute('CREATE TABLE session_v2 (id TEXT, tokens_input INT, tokens_output INT, tokens_reasoning INT, '
           'tokens_cache_read INT, tokens_cache_write INT)')
oc.execute("INSERT INTO session_v2 VALUES ('ses_worker', 10, 20, 0, 100, 5)")
oc.commit()


def as_session(sid, name, code, text, tool, *args):
    env['OPENCODE_SESSION_ID'] = sid
    out = expect(name, code, text, tool, *args)
    del env['OPENCODE_SESSION_ID']
    return out


run('task', *dispatch('auto', steps=write('g1', 'Gated [gate]\n')))
as_session('ses_worker', 'worker begins', 0, 'subtask 1/1', 'task', 'subtask_begin', 'auto')
oc.execute("UPDATE session_v2 SET tokens_input = 17, tokens_output = 70, tokens_cache_read = 1100")
oc.commit()
as_session('ses_worker', 'worker completes', 0, 'wait', 'task', 'subtask_complete', 'auto', '--note', 'n')
as_session('ses_worker', 'worker cannot pass itself', 1, 'only the assistant', 'task', 'subtask_gate', 'auto', 'pass')
as_session('ses_worker', 'worker cannot fail itself', 1, 'only the assistant', 'task', 'subtask_gate', 'auto', 'fail',
           '--cause', 'subtask', '--reason', 'r', '--amend', 'easy')
as_session('ses_boss', 'assistant passes', 0, 'start the reviewer', 'task', 'subtask_gate', 'auto', 'pass')
expect('tokens are the difference', 0, 'tokens (1 of 1 runs): input=7 output=50 reasoning=0 cache_read=1000 cache_write=0',
       'staffdb', 'read', 'auto')
as_session('ses_review', 'reviewer begins', 0, 'PASS or FAIL', 'task', 'subtask_begin', 'auto.validate')
as_session('ses_review', 'reviewer completes', 0, 'wait', 'task', 'subtask_complete', 'auto.validate', '--note', 'PASS x')
as_session('ses_review', 'reviewer cannot pass itself', 1, 'only the assistant', 'task', 'subtask_gate', 'auto.validate', 'pass')
as_session('ses_worker', 'worker cannot pass validation', 1, 'only the assistant', 'task', 'subtask_gate', 'auto.validate', 'pass')
as_session('ses_boss', 'assistant passes verdict', 0, 'validation passed', 'task', 'subtask_gate', 'auto.validate', 'pass')
as_session('ses_worker', 'worker cannot score', 1, 'only the assistant', 'usage', 'record', 'auto', '5')
as_session('ses_boss', 'assistant scores', 0, 'recorded', 'usage', 'record', 'auto', '3')
as_session('ses_worker', 'worker cannot close', 1, 'only the assistant', 'task', 'close', 'auto')
as_session('ses_boss', 'close shows tokens', 0, 'input=7 output=50', 'task', 'close', 'auto')
oc.execute('DROP TABLE session_v2')
oc.commit()
oc.close()
run('task', *dispatch('noc'))
as_session('ses_worker', 'broken token source does not block', 0, 'subtask 1/3', 'task', 'subtask_begin', 'noc')

# stall and stop
oc = sqlite3.connect(env['AIDE_OPENCODE_DB'])
oc.execute('CREATE TABLE session_message (session_id TEXT, time_updated INT)')
oc.commit()
run('task', *dispatch('slow'))
as_session('ses_a', 'slow begins', 0, 'subtask 1/3', 'task', 'subtask_begin', 'slow')
out = expect('fresh is not stalled', 0, 'slow [open]', 'staffdb', 'read', 'slow')
failed += [] if 'STALLED' not in out else ['fresh run flagged as stalled']
w = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
w.execute("UPDATE run SET started = '2020-01-01T00:00:00Z' WHERE task_id = 'slow'")
w.commit()
w.close()
expect('old and silent is stalled', 0, 'STALLED? subtask 1', 'staffdb', 'read', 'slow')
oc.execute("INSERT INTO session_message VALUES ('ses_a', CAST(strftime('%s','now') AS INT) * 1000)")
oc.commit()
oc.close()
out = expect('recent activity', 0, 'slow [open]', 'staffdb', 'read', 'slow')
failed += [] if 'STALLED' not in out else ['busy run flagged as stalled']
as_session('ses_b', 'second worker cannot finish it', 1, 'another session', 'task', 'subtask_complete', 'slow', '--note', 'n')
as_session('ses_boss', 'stop an active subtask', 0, 'failed slow 1', 'task', 'subtask_gate', 'slow', 'fail', '--cause',
           'work', '--reason', 'stalled', '--pos', '1')
as_session('ses_a', 'stopped worker cannot complete', 1, 'subtask_begin first', 'task', 'subtask_complete', 'slow', '--note', 'n')
as_session('ses_b', 'new worker restarts it', 0, 'it failed before: stalled', 'task', 'subtask_begin', 'slow')
as_session('ses_a', 'old worker cannot take over', 1, 'another session', 'task', 'subtask_complete', 'slow', '--note', 'n')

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
calls('gemini-3.5-flash-lite', 397)
expect('lite at 80%, 3.8 at 75%', 0, 'gemini-3.8-flash', 'usage', 'pick', 'other', '1')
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
failed += [] if got == '%s\tgemini-3.8-flash\t1\n' % day else ['bad sandbox ledger: %r' % got]
expect('sandbox calls counted', 0, 'gemini-3.8-flash: 16 of 20', 'usage', 'check')
expect('all spent', 1, 'no model has usage left', 'usage', 'pick', 'other', '1')
oc.close()
run('usage', 'check', 'anthropic', 'week', '90')

# attempts are capped
run('task', *dispatch('loop', steps=write('l', 'Loop [gate]\n')))
for n in (1, 2, 3):
    run('task', 'subtask_begin', 'loop')
    run('task', 'subtask_complete', 'loop', '--note', 'n')
    if n < 3:
        expect('try %d fails' % n, 0, 'failed loop 1', 'task', 'subtask_gate', 'loop', 'fail', '--cause', 'work', '--reason', 'r')
expect('third unchanged retry refused', 1, 'failed 3 times', 'task', 'subtask_gate', 'loop', 'fail', '--cause', 'work',
       '--reason', 'r')
expect('adjusted retry allowed', 0, 'failed loop 1', 'task', 'subtask_gate', 'loop', 'fail', '--cause', 'subtask',
       '--reason', 'r', '--amend', 'Smaller loop')

# findings of the hostile review
run('task', *dispatch('rev', steps=write('r', 'Do\n')))
as_session('ses_w', 'w begins', 0, 'subtask 1/1', 'task', 'subtask_begin', 'rev')
as_session('ses_w', 'w completes', 0, 'start the reviewer', 'task', 'subtask_complete', 'rev', '--note', 'n')
as_session('ses_boss', 'no score before validation', 1, 'has not passed', 'usage', 'record', 'rev', '5')
as_session('ses_w', 'worker cannot edit', 1, 'only the assistant', 'staffdb', 'edit', 'rev', 'difficulty', '5')
as_session('ses_w', 'worker cannot hide', 1, 'only the assistant', 'staffdb', 'clear', 'rev')

# second hostile review
run('task', *dispatch('amd', steps=write('am', 'First text [gate]\n')))


def attempt(*extra):
    run('task', 'subtask_begin', 'amd')
    run('task', 'subtask_complete', 'amd', '--note', 'n')
    return ['task', 'subtask_gate', 'amd', 'fail', '--cause', 'work', '--reason', 'r', *extra]


expect('fail 1', 0, 'failed', *attempt())
expect('fail 2', 0, 'failed', *attempt())
expect('fail 3 with new text', 0, 'failed', *attempt('--amend', 'Second text'))
expect('new text, first fail', 0, 'failed', *attempt())
expect('new text, second fail', 0, 'failed', *attempt())
expect('new text, third refused', 1, 'failed 3 times', *attempt())
env['AIDE_OPENCODE_DB'], keep = os.path.join(tmp, 'none.db'), env['AIDE_OPENCODE_DB']
expect('ledger counts without opencode db', 0, 'gemini-3.8-flash: 1 of 20', 'usage', 'check')
env['AIDE_OPENCODE_DB'] = keep
poor = write('poor.md', rung('m/a') + rung('m/b'))
w = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
for i, (model, q) in enumerate((('m/a', 2), ('m/b', 1))):
    w.execute("INSERT INTO task (id, agent, created, flow, type, difficulty, model) VALUES (?, 'a', 'x', 'task', 'poor', 2, ?)", ('poor%d' % i, model))
    w.execute("INSERT INTO score VALUES (?, ?, ?, 'x')", ('poor%d' % i, model, q))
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
env['AIDE_MODELS_FILE'] = write('two.md', rung('a/oss:free', note='3 RPD') + rung('b/oss:free', note='3 RPD'))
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
expect('colon name can be dispatched', 0, 'model: b/oss:free', 'task', *dispatch('colon', type='new'))
env['AIDE_MODELS_FILE'], env['AIDE_OPENCODE_DB'] = fixed, os.path.join(tmp, 'oc.db')

# private tasks never go to a free model
env['AIDE_MODELS_FILE'] = write('priv.md', rung('m/free', cost='free') + rung('m/paid', cost='paid, cheapest'))
expect('normal takes the free one', 0, 'm/free', 'usage', 'pick', 'x', '1')
expect('private skips it', 0, 'm/paid', 'usage', 'pick', 'x', '1', '--private')
expect('private dispatch', 0, 'model: m/paid', 'task', *dispatch('pv1', type='x'), '--private', 'yes')
expect('private with a free model named', 1, 'never goes to one', 'task', *dispatch('pv2', type='x', model='m/free'), '--private', 'yes')
env['AIDE_MODELS_FILE'] = write('priv2.md', rung('m/free', cost='free'))
expect('private with only free', 1, 'no paid model', 'usage', 'pick', 'x', '1', '--private')

# free models refuse secrets and personal data in the prompt
env['AIDE_MODELS_FILE'] = write('pii.md', rung('m/free', cost='free') + rung('m/paid', cost='paid, cheapest'))
secret = 'Task for alice.smith@example.co.uk'
expect('free refuses a secret in the prompt', 1, 'personal data or a secret in the prompt: use --private yes',
       'task', *dispatch('pii1', type='x', title=secret))
failed += [] if sql("SELECT COUNT(*) FROM task WHERE id='pii1'") == [(0,)] else ['refused pii left a row']
expect('private uses a paid model for the same prompt', 0, 'model: m/paid',
       'task', *dispatch('pii2', type='x', title=secret), '--private', 'yes')
expect('paid model allows the same prompt', 0, 'model: m/paid',
       'task', *dispatch('pii3', type='x', title=secret, model='m/paid'))
expect('free model allows clean text', 0, 'model: m/free',
       'task', *dispatch('pii4', type='x', title='Clean title'))
env['AIDE_MODELS_FILE'] = fixed

# history levels and refusal logging (brief 3)
# levels of normal events
run('task', *dispatch('lev', steps=write('levs', 'One\nTwo [gate]\nThree\n')))
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='create'") == [('info',)] else ['create level']
run('task', 'subtask_begin', 'lev')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='begin'") == [('info',)] else ['begin level']
run('task', 'subtask_begin', 'lev')  # repeated begin
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='begin' ORDER BY id") == [('info',), ('debug',)] else ['repeated begin debug']
run('task', 'subtask_complete', 'lev', '--note', 'done')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='complete'") == [('info',)] else ['complete level']
run('task', 'subtask_begin', 'lev')
run('task', 'subtask_complete', 'lev', '--note', 'done')
expect('gate fail', 0, 'failed lev 2', 'task', 'subtask_gate', 'lev', 'fail', '--cause', 'work', '--reason', 'r')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='fail'") == [('warning',)] else ['fail level']
run('task', 'subtask_begin', 'lev')
run('task', 'subtask_complete', 'lev', '--note', 'done')
expect('amend', 0, 'failed lev 2', 'task', 'subtask_gate', 'lev', 'fail', '--cause', 'subtask', '--reason', 'r', '--amend', 'Two fixed [gate]')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='amend' ORDER BY id DESC LIMIT 1") == [('warning',)] else ['amend level']
run('task', 'subtask_begin', 'lev')
run('task', 'subtask_complete', 'lev', '--note', 'done')
expect('gate pass', 0, 'passed lev 2', 'task', 'subtask_gate', 'lev', 'pass')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev' AND event='pass'") == [('info',)] else ['pass level']
run('task', 'subtask_begin', 'lev')
run('task', 'subtask_complete', 'lev', '--note', 'done')
# validation FAIL gives error-level complete
run('task', 'subtask_begin', 'lev.validate')
run('task', 'subtask_complete', 'lev.validate', '--note', 'FAIL bad')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev.validate' AND event='complete'") == [('error',)] else ['failed validation level']
# close happy path for score/close levels
run('task', *dispatch('lev2', steps=write('lev2s', 'Only\n')))
run('task', 'subtask_begin', 'lev2')
run('task', 'subtask_complete', 'lev2', '--note', 'ok')
run('task', 'subtask_begin', 'lev2.validate')
run('task', 'subtask_complete', 'lev2.validate', '--note', 'PASS good')
run('task', 'subtask_gate', 'lev2.validate', 'pass')
expect('score recorded', 0, 'recorded lev2 quality 4', 'usage', 'record', 'lev2', '4')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev2' AND event='score'") == [('info',)] else ['score level']
expect('close lev2', 0, 'closed lev2', 'task', 'close', 'lev2')
failed += [] if sql("SELECT level FROM history WHERE task_id='lev2' AND event='close'") == [('info',)] else ['close level']
# quota reading is debug
run('usage', 'check', 'testprov', 'week', '50')
c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
try:
    q = c.execute("SELECT level, event, text, source FROM history_all WHERE event='quota'").fetchall()
finally:
    c.close()
failed += [] if any(r[0] == 'debug' and r[2].startswith('testprov') for r in q) else ['quota debug level: %r' % (q,)]
# old rows default to info (simulate old row with no level by checking default on fresh insert path is covered; check schema gives default)
c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
try:
    cols = {r[1]: r for r in c.execute("PRAGMA table_info(history)").fetchall()}
    failed += [] if 'level' in cols else ['no level column']
    # default is info
    failed += [] if cols['level'][4] == "'info'" else ['level default not info: %r' % (cols['level'][4],)]
finally:
    c.close()

# refusal warning present after a refusal (rolled back command, warning logged on second connection)
# use a bad transition that is refused: close early on t1-like task
run('task', *dispatch('ref1', steps=write('ref1s', 'Do\n')))
before = sql("SELECT COUNT(*) FROM history WHERE task_id='ref1'")
expect('close refused', 1, 'is open', 'task', 'close', 'ref1')
after = sql("SELECT level, event FROM history WHERE task_id='ref1' ORDER BY id")
# only create + refusal warning should exist (close was rolled back / never wrote)
failed += [] if after == [('info', 'create'), ('warning', 'close')] else ['refusal warning missing or close leaked: %r' % (after,)]

# unknown task refusal goes to log table with empty task_id (history FK would reject)
expect('unknown refused', 1, 'no such task', 'task', 'subtask_begin', 'ghost_task')
c = sqlite3.connect(os.path.join(env['AIDE_STATE_DIR'], 'staff.db'))
try:
    log_rows = c.execute("SELECT task_id, level, event, source FROM history_all WHERE source='log' AND event='subtask_begin' ORDER BY id DESC LIMIT 1").fetchall()
    failed += [] if log_rows and log_rows[0][0] == '' and log_rows[0][1] == 'warning' else ['unknown refusal not in log: %r' % (log_rows,)]
finally:
    c.close()

# critical on worker bypass (not_the_worker)
run('task', *dispatch('wb', steps=write('wbs', 'Do\n')))
as_session('ses_wb', 'wb begin', 0, 'subtask 1/1', 'task', 'subtask_begin', 'wb')
as_session('ses_wb', 'wb complete', 0, 'start the reviewer', 'task', 'subtask_complete', 'wb', '--note', 'n')
as_session('ses_wb', 'worker cannot close', 1, 'only the assistant', 'task', 'close', 'wb')
failed += [] if sql("SELECT level FROM history WHERE task_id='wb' AND event='close' ORDER BY id DESC LIMIT 1") == [('critical',)] else ['worker bypass not critical']
# worker cannot edit/clear also critical
as_session('ses_wb', 'worker cannot edit', 1, 'only the assistant', 'staffdb', 'edit', 'wb', 'difficulty', '1')
failed += [] if sql("SELECT level FROM history WHERE task_id='wb' AND event='edit' ORDER BY id DESC LIMIT 1") == [('critical',)] else ['worker edit not critical']
as_session('ses_wb', 'worker cannot clear', 1, 'only the assistant', 'staffdb', 'clear', 'wb')
# clear logs refusal on second connection too
failed += [] if sql("SELECT level FROM history WHERE task_id='wb' AND event='clear' ORDER BY id DESC LIMIT 1") == [('critical',)] else ['worker clear not critical']

# old tool and new on one database
expect('old tool still runs', 0, '', OLD, 'status')
expect('old assign', 0, '', OLD, 'assign', 'old1', 'aide-coder', 'x')

failed += [] if sql('PRAGMA integrity_check') == [('ok',)] else ['integrity']
if real:
    failed += [] if old_lines(run(OLD, 'status')[1]) == before else ['the run changed old tasks']
    print('real db: %d old status lines unchanged' % len(before))

shutil.rmtree(tmp)
print('pass=%d fail=%d' % (passed, len(failed)))
print('\n'.join(failed))
sys.exit(1 if failed else 0)
