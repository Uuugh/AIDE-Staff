#!/usr/bin/env python3
"""Run one task from dispatch to close. staff.db hands out one subtask at a time.

assistant:
  task.py dispatch TASK --agent A --type T --difficulty 0-5 --title TEXT --steps FILE
                        [--checks FILE] [--model M] [--private yes]
  task.py subtask_gate TASK pass
  task.py subtask_gate TASK fail --cause work|subtask --reason TEXT [--amend TEXT] [--pos N]
  task.py close TASK
subagent:
  task.py subtask_begin TASK [--quota PCT_LEFT]
  task.py subtask_complete TASK --note TEXT [--evidence PATH] [--quota PCT_LEFT]
FILE: one subtask per line; a line ending in [gate] waits for the assistant. # starts a comment.
The validate task TASK.validate appears after the last subtask. Its last subtask is a gate.
Exit: 0 ok, 1 refused or store error, 2 usage error.
A free model refuses a prompt with a secret or personal data.
"""
import os
import shlex
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PII_CHECK = os.path.join(HERE, '..', '..', 'aide-reviewer-skill-security-pii', 'scripts', 'pii-check.sh')
for _s in ('staffdb', 'usage'):
    sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-%s' % _s, 'scripts'))
import staffdb  # noqa: E402
import usage  # noqa: E402
from staffdb import Refuse, line, log, subtasks, task_row  # noqa: E402

MAX_TRIES = 3   # our choice; queues set a cap, none gives a right number
DEFAULT_CHECKS = [('Check each subtask note and evidence against what the subtask asked. '
                   'Run every test it names. Report pass or fail with the proof.', True)]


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


def steps_from(path):
    with open(path, 'rb') as f:
        text = f.read(200000).decode('utf-8', 'replace')
    out = []
    for raw in text.split('\n'):
        s = raw.strip()
        if not s or s.startswith('#'):
            continue
        gate = s.endswith('[gate]')
        out.append((s[:-6].strip() if gate else s, gate))
    return out


def prompt(task, title):
    me = shlex.quote(os.path.join(HERE, 'task.py'))
    base = os.environ.get('AIDE_STATE_DIR')
    run = ('AIDE_STATE_DIR=%s ' % shlex.quote(base) if base else '') + 'python3 -I ' + me
    return '\n'.join([
        'Task %s: %s' % (task, title),
        'You get one subtask at a time. Do only that one.',
        '1. Run: %s subtask_begin %s' % (run, task),
        '2. Do the subtask it prints.',
        '3. Run: %s subtask_complete %s --note "what you did" --evidence PATH' % (run, task),
        '4. continue: go to 1. wait or done: return what it printed, and stop.',
        'Never run subtask_gate or close: only the assistant does.'])


def child(task):
    return task + '.validate'


def current(c, task):
    return next((s for s in subtasks(c, task) if s['state'] != 'passed'), None)


def open_validation(c, t):
    """All work subtasks passed: the task waits for its validate task and a score."""
    task = t['id']
    c.execute("UPDATE task SET phase = 'validating' WHERE id = ?", (task,))
    if t['parent'] is None:
        checks = c.execute('SELECT body, gate FROM subtask WHERE task_id = ? ORDER BY pos',
                           (task + '#checks',)).fetchall()
        steps = [(r['body'], r['gate']) for r in checks] or DEFAULT_CHECKS
        steps[-1] = (steps[-1][0], True)   # the verdict is always gated
        staffdb.create(c, child(task), 'Validate %s' % task, 'aide-reviewer', steps, 'validate',
                       t['difficulty'], t['model'], task)


def finish_if_done(c, task):
    """Return the word for the caller after a subtask passed."""
    if current(c, task) is not None:
        return 'continue'
    t = task_row(c, task)
    if t['parent'] is not None:
        c.execute("UPDATE task SET phase = 'closed', state = 'filed' WHERE id = ?", (task,))
        log(c, task, 'staff.db', 'validated', level='info')
        return 'done: validation passed; record the score and close %s' % t['parent']
    open_validation(c, t)
    return 'done: start the reviewer on task %s' % child(task)


def quota_of(o):
    return usage.pct(o['quota']) if 'quota' in o else None


def refuse_pii(text):
    """Refuse a free-model prompt when the local PII check finds anything."""
    fd, path = tempfile.mkstemp(prefix='aide-pii-')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8', errors='surrogateescape') as f:
            f.write(text)
        p = subprocess.run(['sh', PII_CHECK, path], stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
    finally:
        os.unlink(path)
    if p.returncode == 10:
        raise Refuse('personal data or a secret in the prompt: use --private yes')
    if p.returncode != 0:
        raise Refuse('pii check failed')


def dispatch(c, task, o):
    if '.' in task:
        raise Refuse('a task id has no dot; a dot marks its validate task')
    private = o.get('private', 'no')
    if private not in ('yes', 'no'):
        raise Refuse('--private is yes or no')
    if private == 'yes' and o.get('model') and usage.is_free(o['model']):
        raise Refuse('%s is a free model; a private task never goes to one' % o['model'])
    model = o.get('model') or usage.pick(c, o['type'], o['difficulty'], private == 'yes')[0]
    out = ['task: %s' % task, 'agent: %s' % o['agent'], 'model: %s' % model, '--- prompt ---',
           prompt(task, line(o['title'], 200))]
    if usage.is_free(model):
        refuse_pii('\n'.join(out))
    staffdb.create(c, task, o['title'], o['agent'], steps_from(o['steps']), o['type'], o['difficulty'], model)
    if 'checks' in o:
        for pos, (body, gate) in enumerate(steps_from(o['checks']), 1):
            c.execute('INSERT INTO subtask (task_id, pos, body, gate) VALUES (?, ?, ?, ?)',
                      (task + '#checks', pos, line(body), int(gate)))
    return out


def begin(c, task, o):
    t = task_row(c, task)
    if t['flow'] != 'task' or t['phase'] != 'open':
        raise Refuse('task %s is %s' % (task, t['phase']))
    s = current(c, task)
    if s['state'] == 'waiting':
        raise Refuse('subtask %d waits for the assistant' % s['pos'])
    out = ['subtask %d/%d%s: %s' % (s['pos'], len(subtasks(c, task)), ' [gate]' if s['gate'] else '', s['body'])]
    if s['reason']:
        out.append('it failed before: %s' % s['reason'])
    if t['parent'] is not None:
        out.append('start your note with PASS or FAIL')
        out.append('work under review:')
        out += ['  %d %s | note: %s | evidence: %s' % (w['pos'], w['body'], w['note'], w['evidence'])
                for w in subtasks(c, t['parent'])]
    if s['state'] == 'open':   # a repeated begin shows the same subtask and starts no second run
        c.execute("UPDATE subtask SET state = 'active' WHERE task_id = ? AND pos = ?", (task, s['pos']))
        c.execute('INSERT INTO run (task_id, pos, model, started, pct_start, session, tok_start) VALUES (?, ?, ?, ?, ?, ?, ?)',
                  (task, s['pos'], t['model'], staffdb.now(), quota_of(o), staffdb.session(), staffdb.token_count()))
        log(c, task, t['agent'], 'begin', str(s['pos']), 'info')
    else:
        log(c, task, t['agent'], 'begin', str(s['pos']), 'debug')
    return out


def complete(c, task, o):
    t = task_row(c, task)
    if t['flow'] != 'task' or t['phase'] != 'open':
        raise Refuse('task %s is %s' % (task, t['phase']))
    s = current(c, task)
    if s['state'] != 'active':
        raise Refuse('subtask %d is %s; run subtask_begin first' % (s['pos'], s['state']))
    run = c.execute('SELECT session FROM run WHERE task_id = ? AND pos = ? AND ended IS NULL', (task, s['pos'])).fetchone()
    if run and run['session'] and staffdb.session() and run['session'] != staffdb.session():
        raise Refuse('another session works on subtask %d; the assistant can stop it with subtask_gate fail' % s['pos'])
    note, evidence = line(o['note'], 500), line(o.get('evidence', ''), 500)
    if not note:
        raise Refuse('--note is empty')
    if t['parent'] is not None and not note.startswith(('PASS', 'FAIL')):
        raise Refuse('a validation note starts with PASS or FAIL')
    if evidence and not os.path.exists(evidence):
        raise Refuse('no such evidence: %s' % evidence)
    evidence = os.path.abspath(evidence) if evidence else ''
    c.execute('UPDATE run SET ended = ?, pct_end = ?, tok_end = ? WHERE task_id = ? AND pos = ? AND ended IS NULL',
              (staffdb.now(), quota_of(o), staffdb.token_count(), task, s['pos']))
    c.execute('UPDATE subtask SET state = ?, note = ?, evidence = ? WHERE task_id = ? AND pos = ?',
              ('waiting' if s['gate'] else 'passed', note, evidence, task, s['pos']))
    level = 'error' if (t['parent'] is not None and note.startswith('FAIL')) else 'info'
    log(c, task, t['agent'], 'complete', '%d: %s' % (s['pos'], note), level)
    if s['gate']:
        return ['wait: subtask %d needs the assistant (subtask_gate %s pass|fail)' % (s['pos'], task)]
    return [finish_if_done(c, task)]


def gate(c, task, verdict, o):
    t = task_row(c, task)
    staffdb.not_the_worker(c, task)
    if t['flow'] != 'task' or t['phase'] == 'closed':
        raise Refuse('task %s is %s' % (task, t['phase']))
    if verdict == 'pass':
        s = current(c, task)
        if o or s is None or s['state'] != 'waiting':
            raise Refuse('no subtask of %s waits for a gate (pass takes no options)' % task)
        if t['parent'] is not None and any(x['note'].startswith('FAIL') for x in subtasks(c, task)):
            raise Refuse('the verdict is FAIL: run subtask_gate %s fail --pos N, or fail %s to redo the check'
                         % (t['parent'], task))
        c.execute("UPDATE subtask SET state = 'passed', reason = '' WHERE task_id = ? AND pos = ?", (task, s['pos']))
        log(c, task, 'assistant', 'pass', str(s['pos']), 'info')
        word = finish_if_done(c, task)
        return ['passed %s %d' % (task, s['pos']),
                'resume the subagent: run subtask_begin %s' % task if word == 'continue' else word]
    if o.get('cause') not in ('work', 'subtask'):
        raise Refuse('--cause must be work or subtask')
    reason = line(o.get('reason', ''), 500)
    if not reason:
        raise Refuse('--reason is needed')
    s = current(c, task)
    if 'pos' in o:
        s = next((x for x in subtasks(c, task) if str(x['pos']) == o['pos']), None)
    elif s is None or s['state'] != 'waiting':
        raise Refuse('name the failed subtask with --pos N')
    if s is None or s['state'] not in ('active', 'waiting', 'passed'):
        raise Refuse('only a started subtask can fail')
    body = line(o['amend']) if 'amend' in o else s['body']
    if not body:
        raise Refuse('--amend is empty')
    tries = c.execute("SELECT COUNT(*) FROM history WHERE task_id = ? AND event = 'fail' AND text LIKE ? AND id > "
                      "COALESCE((SELECT MAX(id) FROM history WHERE task_id = ? AND event = 'amend' AND text LIKE ?), 0)",
                      (task, '%d cause=%%' % s['pos'], task, '%d was:%%' % s['pos'])).fetchone()[0]
    if tries + 1 >= MAX_TRIES and body == s['body']:
        raise Refuse('subtask %d failed %d times: change it with --amend, or ask the user' % (s['pos'], tries + 1))
    # Later subtasks built on the failed one, so they run again too.
    c.execute("UPDATE subtask SET state = 'open' WHERE task_id = ? AND pos >= ?", (task, s['pos']))
    c.execute('UPDATE subtask SET body = ?, reason = ? WHERE task_id = ? AND pos = ?', (body, reason, task, s['pos']))
    c.execute('UPDATE run SET ended = ? WHERE task_id = ? AND ended IS NULL', (staffdb.now(), task))
    c.execute("UPDATE task SET phase = 'open' WHERE id = ?", (task,))
    for table, column in (('task', 'id'), ('subtask', 'task_id'), ('dashboard', 'task_id'), ('score', 'task_id')):
        # The old verdict and score are void. History keeps them.
        c.execute('DELETE FROM %s WHERE %s = ?' % (table, column), (child(task) if table != 'score' else task,))
    log(c, task, 'assistant', 'fail', '%d cause=%s: %s' % (s['pos'], o['cause'], reason), 'warning')
    if body != s['body']:   # after the fail, so the new text starts with no tries against it
        log(c, task, 'assistant', 'amend', '%d was: %s' % (s['pos'], s['body']), 'warning')
    return ['failed %s %d (cause: %s)' % (task, s['pos'], o['cause']),
            'resume the subagent: run subtask_begin %s' % task]


def close(c, task):
    t = task_row(c, task)
    staffdb.not_the_worker(c, task)
    if t['flow'] != 'task' or t['parent'] is not None:
        raise Refuse('close takes a dispatched task, not %s' % task)
    if t['phase'] != 'validating':
        raise Refuse('task %s is %s' % (task, t['phase']))
    v = c.execute('SELECT phase FROM task WHERE id = ?', (child(task),)).fetchone()
    if v is None or v['phase'] != 'closed':
        raise Refuse('validation has not passed: %s' % child(task))
    if not c.execute('SELECT 1 FROM score WHERE task_id = ?', (task,)).fetchone():
        raise Refuse('no quality score: usage.py record %s 1-5' % task)
    c.execute("UPDATE task SET phase = 'closed', state = 'filed' WHERE id = ?", (task,))
    log(c, task, 'assistant', 'close', 'info')
    paths = [s['evidence'] for s in subtasks(c, task) if s['evidence']]
    return ['closed %s' % task, staffdb.tokens_line(c, task)] + ['evidence: %s' % p for p in dict.fromkeys(paths)]


def main(a):
    cmd, rest = (a[0], a[1:]) if a else ('', [])
    if cmd not in ('dispatch', 'subtask_begin', 'subtask_complete', 'subtask_gate', 'close') or not rest:
        sys.stderr.write(__doc__)
        return 2
    task, rest = staffdb.check_id(rest[0]), rest[1:]
    with staffdb.transaction() as c:
        if cmd == 'dispatch':
            out = dispatch(c, task, options(rest, ('agent', 'type', 'difficulty', 'title', 'steps', 'checks', 'model', 'private'),
                                            ('agent', 'type', 'difficulty', 'title', 'steps')))
        elif cmd == 'subtask_begin':
            out = begin(c, task, options(rest, ('quota',)))
        elif cmd == 'subtask_complete':
            out = complete(c, task, options(rest, ('note', 'evidence', 'quota'), ('note',)))
        elif cmd == 'subtask_gate' and rest[:1] in (['pass'], ['fail']):
            out = gate(c, task, rest[0], options(rest[1:], ('cause', 'reason', 'amend', 'pos')))
        elif cmd == 'close' and not rest:
            out = close(c, task)
        else:
            sys.stderr.write(__doc__)
            return 2
    print('\n'.join(out))   # after the commit, so printed means stored


if __name__ == '__main__':
    staffdb.run_cli(main)
