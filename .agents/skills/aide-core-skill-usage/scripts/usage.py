#!/usr/bin/env python3
"""What is left per provider, which model to use, and how good each run was.

usage: usage.py check [PROVIDER WINDOW PCT_LEFT [RESETS_AT]]   record a reading, or show all
       usage.py pick TYPE DIFFICULTY [--private]   (private: never a free model)
       usage.py record TASK QUALITY(1-5)
Exit: 0 ok, 1 refused or store error, 2 usage error.
"""
import datetime
import os
import re
import subprocess
import sys
import zoneinfo

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-staffdb', 'scripts'))
import staffdb  # noqa: E402

MIN_LEFT = 15.0   # a provider with less than this in any window is not picked


def pct(text):
    try:
        v = float(text)
    except (TypeError, ValueError):
        raise staffdb.Refuse('percent must be a number, got %r' % text)
    if not 0 <= v <= 100:     # also refuses nan and inf
        raise staffdb.Refuse('percent must be 0 to 100, got %r' % text)
    return v


def moment(text):
    try:
        t = datetime.datetime.fromisoformat(text.replace('Z', '+00:00'))
    except ValueError:
        raise staffdb.Refuse('bad time: %r' % text)
    return t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)


def exhausted(c):
    """Providers under MIN_LEFT in a window that has not reset yet."""
    t = datetime.datetime.now(datetime.timezone.utc)
    return {r['provider'] for r in c.execute('SELECT * FROM quota')
            if r['pct_left'] < MIN_LEFT and not (r['resets_at'] and moment(r['resets_at']) <= t)}


STOP_AT = 0.8     # stop a model at this part of its daily calls


def calls_today():
    """{model id: requests of this Pacific day} from OpenCode's database, or None when it cannot be read."""
    cmd = ['sh', os.path.join(HERE, 'count-requests.sh'), '--by-provider', '--db', staffdb.opencode_db()]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    if p.returncode != 0:
        return None
    return {m: int(n) for m, n in (x.rsplit(' ', 1) for x in p.stdout.splitlines() if ' ' in x)}


def sandbox_calls():
    """[(model id, requests)] that sandbox runs reported for this Pacific day."""
    path = os.path.join(os.path.dirname(staffdb.db_path()), 'sandbox-calls.tsv')
    today = datetime.datetime.now(zoneinfo.ZoneInfo('America/Los_Angeles')).strftime('%Y-%m-%d')
    try:
        with open(path, encoding='utf-8', errors='replace') as f:
            rows = [x.split('\t') for x in f.read().splitlines()]
    except OSError:
        return []
    return [(r[1], int(r[2])) for r in rows if len(r) == 3 and r[0] == today and r[2].isdigit() and len(r[2]) < 6]


PROVIDERS = {'github-copilot': 'copilot', 'claude-agent': 'anthropic'}


def rows_of_ladder():
    """[(model, provider, calls a day or None, not before or None, uses)] from the table of usage-ladder.md, in its order.
    A row counts when its model cell names one model in backticks. "Retry after" is none, a date, or never."""
    path = os.environ.get('AIDE_MODELS_FILE') or os.path.join(HERE, '..', 'usage-ladder.md')
    out = []
    with open(path, encoding='utf-8') as f:
        for text in f:
            cell = [x.strip() for x in text.strip().strip('|').split('|')]
            name = re.match(r'`([A-Za-z0-9._/#:-]+)`', cell[1]) if len(cell) >= 6 else None
            if not name or cell[-1].startswith('never'):
                continue
            model = re.sub(r'#low$', '', name.group(1))
            prefix = model.split('/', 1)[0]
            limit = re.search(r'(\d+) RPD', cell[4])
            day = re.match(r'\d{4}-\d{2}-\d{2}', cell[-1])
            out.append((model, PROVIDERS.get(prefix, prefix), int(limit.group(1)) if limit else None,
                        day.group(0) + 'T00:00:00Z' if day else None,
                        {w.strip() for w in cell[2].lower().split(',')},
                        cell[3].lower().startswith('free')))
    return out


def daily():
    """[(model, calls today or None, limit)] of each model with a daily limit."""
    used, extra = calls_today(), sandbox_calls()
    if used is None and extra:
        used = {}   # a lower bound is better than no count
    for model, n in extra:   # the sandbox reports bare Gemini names
        used['google/' + model] = used.get('google/' + model, 0) + n
    return [(m, None if used is None else used.get(m.split('#', 1)[0], 0), limit)
            for m, _, limit, _, _, _ in rows_of_ladder() if limit]


def ladder():
    t = datetime.datetime.now(datetime.timezone.utc)
    return [(m, p, uses, free) for m, p, _, since, uses, free in rows_of_ladder() if not since or moment(since) <= t]


def is_free(model):
    return any(m == model and free for m, _, _, _, _, free in rows_of_ladder())


def pick(c, type_, difficulty, private=False):
    """(model, why). Best scored quality for this type and difficulty, then the cheaper (earlier) ladder entry, else the ladder."""
    staffdb.check_word(type_, 'type')
    difficulty = staffdb.check_difficulty(difficulty)
    out_of = exhausted(c)
    spent = {m for m, n, limit in daily() if n is not None and n >= limit * STOP_AT}
    free = [(m, uses) for m, p, uses, is_free in ladder()
            if p not in out_of and m not in spent and not (private and is_free)]
    if not free:
        raise staffdb.Refuse('no %smodel has usage left: under %d%% or at the daily limit' % ('paid ' if private else '', MIN_LEFT))
    # rows meant for this kind of task first, each group in ladder order; easy tasks also take the "easy" rows
    wanted = {type_, 'any'} | ({'easy'} if difficulty <= 1 else set())
    allowed = [m for m, uses in sorted(free, key=lambda f: not f[1] & wanted)]
    rows = c.execute(
        'SELECT s.model AS model, AVG(s.quality) AS q, COUNT(*) AS n FROM score s JOIN task t ON t.id = s.task_id '
        'WHERE t.type = ? AND t.difficulty = ? GROUP BY s.model', (type_, difficulty)).fetchall()
    good = [r for r in rows if r['model'] in allowed and r['q'] >= 3]
    if good:
        best = min(good, key=lambda r: (-r['q'], allowed.index(r['model'])))
        return best['model'], 'quality %.1f over %d run(s)' % (best['q'], best['n'])
    bad = {r['model']: r['q'] for r in rows if r['q'] < 3}
    model = next((m for m in allowed if m not in bad), None)
    if model:
        return model, 'no good scored run; ladder order'
    return max(allowed, key=lambda m: bad[m]), 'every model scored under 3; the best of them'


def record(c, task, quality):
    t = staffdb.task_row(c, task)
    staffdb.not_the_worker(c, task)
    if str(quality) not in ('1', '2', '3', '4', '5'):
        raise staffdb.Refuse('quality must be 1 to 5, got %r' % quality)
    if t['phase'] != 'validating':
        raise staffdb.Refuse('task %s is %s; score it after its last subtask' % (task, t['phase']))
    v = c.execute('SELECT phase FROM task WHERE id = ?', (task + '.validate',)).fetchone()
    if v is None or v['phase'] != 'closed':
        raise staffdb.Refuse('validation of %s has not passed; score it after that' % task)
    c.execute('INSERT OR REPLACE INTO score (task_id, model, quality, at) VALUES (?, ?, ?, ?)',
              (task, t['model'], int(quality), staffdb.now()))
    staffdb.log(c, task, 'usage', 'score', str(quality), 'info')


def main(a):
    if a[:1] == ['check'] and len(a) in (1, 4, 5):
        with staffdb.transaction() as c:
            if len(a) > 1:
                resets = a[4] if len(a) == 5 else ''
                if resets:
                    moment(resets)
                c.execute('INSERT OR REPLACE INTO quota VALUES (?, ?, ?, ?, ?)', (
                    staffdb.check_word(a[1], 'provider'), staffdb.check_word(a[2], 'window'), pct(a[3]),
                    resets, staffdb.now()))
                staffdb.log(c, a[1], 'usage', 'quota', '%s %s=%s' % (a[1], a[2], a[3]), 'debug')
            rows = c.execute('SELECT * FROM quota ORDER BY provider, win').fetchall()
        for r in rows:
            print('%s %s: %g%% left, resets %s, read %s' % (
                r['provider'], r['win'], r['pct_left'], r['resets_at'] or 'unknown', r['read_at']))
        if not rows:
            print('no reading')
        for model, n, limit in daily():
            print('%s: %s of %d calls today' % (model, 'unknown' if n is None else n, limit))
    elif a[:1] == ['pick'] and len(a) in (3, 4) and a[3:] in ([], ['--private']):
        with staffdb.transaction() as c:
            model, why = pick(c, a[1], a[2], len(a) == 4)
        print('%s (%s)' % (model, why))
    elif a[:1] == ['record'] and len(a) == 3:
        with staffdb.transaction() as c:
            record(c, a[1], a[2])
        print('recorded %s quality %s' % (a[1], a[2]))
    else:
        sys.stderr.write(__doc__)
        return 2


if __name__ == '__main__':
    staffdb.run_cli(main)
