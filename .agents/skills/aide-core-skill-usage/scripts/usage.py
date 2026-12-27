#!/usr/bin/env python3
"""What is left per provider, which model to use, and how good each run was.

usage: usage.py check [PROVIDER WINDOW PCT_LEFT [RESETS_AT]]   record a reading, or show all
       usage.py pick TYPE DIFFICULTY [--private]   (private: never a free model)
       usage.py record JOB_ID QUALITY(1-5)
       usage.py clear MODEL --reason TEXT   remove a wrong cooldown (logged); refused if MODEL really failed today
       usage.py schedule   predictive: assign each backlog job the cheapest model that still fits
Exit: 0 ok, 1 refused or store error, 2 usage error.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import zoneinfo

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-staffdb', 'scripts'))
import staffdb_v2 as staffdb  # noqa: E402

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


def latest_readings(c):
    """The newest reading per (provider, window)."""
    return c.execute(
        'SELECT r.* FROM usage_readings r JOIN '
        '(SELECT provider, window, MAX(reading_id) AS id FROM usage_readings GROUP BY provider, window) m '
        'ON r.reading_id = m.id').fetchall()


def exhausted(c):
    """Providers under MIN_LEFT in a window that has not reset yet."""
    t = datetime.datetime.now(datetime.timezone.utc)
    return {r['provider'] for r in latest_readings(c)
            if r['pct_left'] < MIN_LEFT and not (r['resets_at'] and moment(r['resets_at']) <= t)}


STOP_AT = 0.95    # stop a model at this part of its daily calls (effective ceiling)


def effective_limit(limit):
    """95% of a stated daily limit, rounded down (minimum 0)."""
    return max(0, int(limit * STOP_AT))


def parse_retry_duration(text):
    """Parse 'retry in 7h47m41s' (any subset of h/m/s) from an error message; return timedelta or None."""
    if not isinstance(text, str):
        return None
    m = re.search(r'retry in\s+(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?', text, re.IGNORECASE)
    if not m or not any(m.groups()):
        return None
    hours = int(m.group(1) or 0)
    minutes = int(m.group(2) or 0)
    seconds = int(m.group(3) or 0)
    return datetime.timedelta(hours=hours, minutes=minutes, seconds=seconds)


LIMIT_ERROR_TYPES = ('provider.rate-limit', 'provider.free-limit')   # Google 429 / OpenCode Zen free models


def rate_limit_hits(db_path=None, day=None):
    """{provider/model: reset_at_iso} for models that hit provider.rate-limit (429) or provider.free-limit on the Pacific day.

    Read-only scan of OpenCode's session_message table, same source as count-requests.sh.
    Returns {} when the database cannot be read. reset_at is row time_created + parsed retry duration,
    or '' when the duration cannot be parsed.
    """
    db = db_path or staffdb.opencode_db()
    if not db or not os.path.exists(db):
        return {}
    try:
        import sqlite3
        from urllib.parse import quote
        pt = zoneinfo.ZoneInfo('America/Los_Angeles')
        target = datetime.date.fromisoformat(day) if day else datetime.datetime.now(pt).date()
        uri = 'file:' + quote(os.path.abspath(db)) + '?mode=ro'
        conn = sqlite3.connect(uri, uri=True)
    except Exception:
        return {}
    hits = {}
    try:
        cur = conn.execute("SELECT data, time_created FROM session_message WHERE type = ?", ('assistant',))
        for text, created in cur:
            if created is None or not isinstance(text, str):
                continue
            try:
                obj = json.loads(text)
            except ValueError:
                continue
            if not isinstance(obj, dict):
                continue
            err = obj.get('error')
            if not isinstance(err, dict) or err.get('type') not in LIMIT_ERROR_TYPES:
                continue
            pacific_day = datetime.datetime.fromtimestamp(created / 1000, tz=datetime.timezone.utc).astimezone(pt).date()
            if pacific_day != target:
                continue
            m = obj.get('model')
            if not isinstance(m, dict):
                continue
            model = m.get('id')
            if not isinstance(model, str) or not model:
                continue
            provider = m.get('providerID')
            key = (provider + '/' + model) if isinstance(provider, str) and provider else model
            # parse reset time from error message; prefer the latest seen reset_at for the day
            msg = err.get('message') if isinstance(err.get('message'), str) else ''
            data_msg = err.get('data', {}).get('message') if isinstance(err.get('data'), dict) else ''
            dur = parse_retry_duration(msg) or parse_retry_duration(data_msg if isinstance(data_msg, str) else '')
            reset_at = ''
            created_utc = datetime.datetime.fromtimestamp(created / 1000, tz=datetime.timezone.utc)
            if err.get('type') == 'provider.free-limit':
                # no parseable duration: next 00:00 UTC is the best-known reset boundary
                reset_at = (created_utc.replace(hour=0, minute=0, second=0, microsecond=0)
                            + datetime.timedelta(days=1)).isoformat()
            elif dur is not None:
                reset_at = (created_utc + dur).isoformat()
            prev = hits.get(key)
            if prev is None or reset_at > prev:
                hits[key] = reset_at
    except Exception:
        return hits
    finally:
        conn.close()
    return hits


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
    """[(model, provider, calls a day or None, not before or None, uses, is_free)] from the table of usage-ladder.md,
    in its order. A row counts when its model cell names one model in backticks."""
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


def end_of_utc_day():
    """The next 00:00 UTC, in the form that staff.db stores."""
    d = datetime.datetime.now(datetime.timezone.utc).date() + datetime.timedelta(days=1)
    return d.strftime('%Y-%m-%dT00:00:00Z')


def cooldown(c, model, until, reason):
    """Record that MODEL is skipped until UNTIL. The only writer of model_cooldowns (D152): the
    cooldown command and failover both call it. A new row replaces the old one for that model."""
    model, reason = staffdb.line(model, 200), staffdb.line(reason, 500)
    if not model:
        raise staffdb.Refuse('model is empty')
    if not reason:
        raise staffdb.Refuse('reason is empty')
    until = until or end_of_utc_day()
    until = moment(until).astimezone(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    if until <= staffdb.now():
        raise staffdb.Refuse('until is in the past: %s' % until)
    c.execute('INSERT OR REPLACE INTO model_cooldowns (model, until, reason) VALUES (?, ?, ?)', (model, until, reason))
    staffdb.log(c, None, 'usage', 'cooldown', '%s until %s: %s' % (model, until, reason), 'warning')
    return until


def failed_today(c, model):
    """The first failure of MODEL recorded in a job today (UTC), or ''. A failure counts when its text names the
    model: a failover row written for another model's error (Job 215: haiku, billing of sambanova) is not this
    model's failure, so its cooldown can be cleared."""
    short = model.split('/', 1)[-1]
    today = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
    rows = c.execute("SELECT outcome, error FROM usage_runs WHERE model = ? AND started LIKE ? "
                     "AND outcome IN ('failover', 'error', 'rate_limit', 'overload')", (model, today + '%')).fetchall()
    for r in rows:
        if short and short in (r['error'] or ''):
            return '%s: %s' % (r['outcome'], r['error'])
    return ''


def clear(c, model, reason):
    """Remove the cooldown of MODEL, logged with the reason. Refused when no cooldown exists, or when MODEL really
    failed in a job today: that cooldown stands until its own time. Returns the cooldown that was removed."""
    model, reason = staffdb.line(model, 200), staffdb.line(reason, 500)
    if not model:
        raise staffdb.Refuse('model is empty')
    if not reason:
        raise staffdb.Refuse('--reason is needed: say why the cooldown is wrong')
    row = c.execute('SELECT until FROM model_cooldowns WHERE model = ?', (model,)).fetchone()
    if row is None:
        raise staffdb.Refuse('%s has no cooldown' % model)
    fail = failed_today(c, model)
    if fail:
        raise staffdb.Refuse('%s really failed in a job today (%s): its cooldown stands until %s' % (model, fail, row['until']))
    c.execute('DELETE FROM model_cooldowns WHERE model = ?', (model,))
    staffdb.log(c, None, 'usage', 'cooldown-clear', '%s cleared (was until %s): %s' % (model, row['until'], reason), 'warning')
    return row['until']


def pick(c, type_, difficulty, private=False, exclude=()):
    """(model, why). Best scored quality for this type and difficulty, then the cheaper (earlier) ladder entry, else the ladder.
    exclude: models that are never picked (a model that already failed in this job)."""
    staffdb.check_word(type_, 'type')
    difficulty = staffdb.check_difficulty(difficulty)
    out_of = exhausted(c)
    limited = {m: limit for m, _, limit, _, _, _ in rows_of_ladder() if limit}
    hit429 = rate_limit_hits()
    # exhausted for rest of Pacific day if a 429 was seen today, or at/over 95% of stated daily limit
    spent = {m for m, n, limit in daily() if n is not None and n >= effective_limit(limit)}
    spent.update(hit429)   # also models with no stated daily limit (opencode/* free)
    cooling = {r['model'] for r in c.execute("SELECT model FROM model_cooldowns WHERE until > ?", (staffdb.now(),))}
    free = [(m, uses) for m, p, uses, is_free in ladder()
            if p not in out_of and m not in spent and m not in cooling and m not in exclude
            and not (private and is_free)]
    if not free:
        raise staffdb.Refuse('no %smodel has usage left: under %d%% or at the daily limit' % ('paid ' if private else '', MIN_LEFT))
    # rows meant for this kind of job first, each group in ladder order; easy jobs also take the "easy" rows
    wanted = {type_, 'any'} | ({'easy'} if difficulty <= 1 else set())
    allowed = [m for m, uses in sorted(free, key=lambda f: not f[1] & wanted)]
    rows = c.execute(
        'SELECT model, AVG(quality) AS q, COUNT(*) AS n FROM usage_runs '
        'WHERE type = ? AND difficulty = ? AND quality IS NOT NULL GROUP BY model', (type_, difficulty)).fetchall()
    good = [r for r in rows if r['model'] in allowed and r['q'] >= 3]
    if good:
        best = min(good, key=lambda r: (-r['q'], allowed.index(r['model'])))
        return best['model'], 'quality %.1f over %d run(s)' % (best['q'], best['n'])
    bad = {r['model']: r['q'] for r in rows if r['q'] < 3}
    model = next((m for m in allowed if m not in bad), None)
    if model:
        return model, 'no good scored run; ladder order'
    return max(allowed, key=lambda m: bad[m]), 'every model scored under 3; the best of them'


MIN_SAMPLE = 3     # an estimate with fewer runs than this is not trusted
MARGIN_PCT = 2.0    # a job must fit with this much room to spare


def group_pct_left(c, group_name):
    """pct_left (0-1) of one quota group, or None when it cannot be normalized (no known signal: excluded)."""
    rows = c.execute('SELECT * FROM quota_groups WHERE group_name = ?', (group_name,)).fetchall()
    if not rows:
        return None
    unit = rows[0]['unit']
    if unit == 'pct':
        provider, window = rows[0]['provider'], rows[0]['window']
        hit = [r for r in latest_readings(c) if r['provider'] == provider and r['window'] == window]
        return hit[0]['pct_left'] / 100.0 if hit else None
    if unit == 'requests':
        models = [r['model'] for r in rows]
        hits = rate_limit_hits()
        if any(m in hits or m.split('#', 1)[0] in hits for m in models):
            return 0.0   # 429 / free-limit seen today: exhausted, even with no stated limit
        used = calls_today()
        if used is None:
            return None
        limit = max((r['limit_per_window'] or 0) for r in rows) or None
        if not limit:
            return None
        spent = sum(used.get(m.split('#', 1)[0], 0) for m in models)
        ceiling = effective_limit(limit)
        if spent >= ceiling:
            return 0.0   # at/over 95% of stated daily limit: treat as exhausted
        return max(0.0, (ceiling - spent) / limit)
    return None   # e.g. cloudflare neurons: no per-call cost known yet


def candidate_models(c, type_, difficulty):
    """Every model with a trusted estimate for this type and difficulty, cheapest first."""
    rows = c.execute('SELECT model, mean_cost_pct, n FROM usage_estimates WHERE type = ? AND difficulty = ? '
                     'AND n >= ? ORDER BY mean_cost_pct ASC', (type_, difficulty, MIN_SAMPLE)).fetchall()
    return [dict(r) for r in rows]


def schedule(c, now_=None, margin_pct=MARGIN_PCT):
    """Greedy predictive scheduler: assign each backlog job the cheapest model whose quota
    group still has room, hardest jobs first. Returns a plan; writes nothing (a render reads it)."""
    now_ = now_ or staffdb.now()
    groups = {r['group_name'] for r in c.execute('SELECT DISTINCT group_name FROM quota_groups')}
    pct_left = {g: v for g in groups if (v := group_pct_left(c, g)) is not None}
    cooling = {r['model'] for r in c.execute('SELECT model FROM model_cooldowns WHERE until > ?', (now_,))}
    jobs = c.execute("SELECT job_id, type, difficulty, title, meta FROM jobs WHERE status = 'backlog' "
                     "ORDER BY difficulty DESC, job_id ASC").fetchall()
    plan = []
    for j in jobs:
        unmet = staffdb.unmet_dependencies(c, j['job_id'])
        if unmet:
            plan.append({'job_id': j['job_id'], 'title': j['title'], 'model': None, 'group': None, 'cost_pct': None,
                        'reason': 'blocked_on %s' % ','.join(str(d) for d in unmet)})
            continue
        is_private = False
        if j['meta']:
            try:
                is_private = bool(json.loads(j['meta']).get('private'))
            except (ValueError, AttributeError):
                pass
        chosen = None
        for cand in candidate_models(c, j['type'], j['difficulty']):
            model = cand['model']
            if model in cooling or (is_private and is_free(model)):
                continue
            # a model can draw on more than one window (Claude: five_hour AND weekly): it
            # must fit in ALL of them, since using it spends from every window at once
            rows = c.execute('SELECT group_name FROM quota_groups WHERE model = ?', (model,)).fetchall()
            groups = [r['group_name'] for r in rows if r['group_name'] in pct_left]
            if not groups or len(groups) != len(rows):
                continue   # at least one of this model's windows has no known room: skip it
            cost = cand['mean_cost_pct'] + margin_pct
            if all(pct_left[g] * 100.0 >= cost for g in groups):
                chosen = {'model': model, 'group': '+'.join(groups), 'cost_pct': cand['mean_cost_pct']}
                for g in groups:
                    pct_left[g] -= cost / 100.0
                break
        plan.append({'job_id': j['job_id'], 'title': j['title'], **(chosen or {'model': None, 'group': None, 'cost_pct': None}),
                    'reason': 'fits' if chosen else 'wait_for_reset'})
    return plan


def record(c, job_id, quality):
    job_id = staffdb.check_job_id(job_id)
    j = staffdb.job_row(c, job_id)
    staffdb.not_the_worker(c, job_id)
    if str(quality) not in ('1', '2', '3', '4', '5'):
        raise staffdb.Refuse('quality must be 1 to 5, got %r' % quality)
    if j['status'] != 'done':
        raise staffdb.Refuse('job %s is %s; score it after it is done (all steps and requirements passed)' % (job_id, j['status']))
    c.execute('INSERT INTO usage_runs (job_id, provider, model, type, difficulty, started, ended, quality, session_id) '
              'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
              (job_id, j['model'].split('/', 1)[0], j['model'], j['type'], j['difficulty'],
               staffdb.now(), staffdb.now(), int(quality), 'score'))
    staffdb.log(c, job_id, 'usage', 'score', str(quality), 'info')


def main(a):
    """Read the command, then run it: check, pick, cooldown, clear, record or schedule."""
    if a[:1] == ['check'] and len(a) in (1, 4, 5):
        with staffdb.transaction() as c:
            if len(a) > 1:
                resets = a[4] if len(a) == 5 else ''
                if resets:
                    moment(resets)
                c.execute('INSERT INTO usage_readings (provider, window, pct_left, resets_at, at, source) '
                          'VALUES (?, ?, ?, ?, ?, ?)',
                          (staffdb.check_word(a[1], 'provider'), staffdb.check_word(a[2], 'window'), pct(a[3]),
                           resets, staffdb.now(), 'manual'))
                staffdb.log(c, None, 'usage', 'quota', '%s %s=%s' % (a[1], a[2], a[3]), 'debug')
            rows = latest_readings(c)
            c_cool = c.execute('SELECT * FROM model_cooldowns WHERE until > ? ORDER BY model', (staffdb.now(),)).fetchall()
        for r in sorted(rows, key=lambda r: (r['provider'], r['window'])):
            print('%s %s: %g%% left, resets %s, read %s' % (
                r['provider'], r['window'], r['pct_left'], r['resets_at'] or 'unknown', r['at']))
        if not rows:
            print('no reading')
        for r in c_cool:
            print('cooldown %s until %s: %s' % (r['model'], r['until'], r['reason']))
        for model, n, limit in daily():
            print('%s: %s of %d calls today' % (model, 'unknown' if n is None else n, limit))
    elif a[:1] == ['pick'] and len(a) in (3, 4) and a[3:] in ([], ['--private']):
        with staffdb.transaction() as c:
            model, why = pick(c, a[1], a[2], len(a) == 4)
        print('%s (%s)' % (model, why))
    elif a[:1] == ['cooldown'] and len(a) in (3, 4):
        until, reason = (a[2], a[3]) if len(a) == 4 else ('', a[2])
        with staffdb.transaction() as c:
            until = cooldown(c, a[1], until, reason)
        print('cooldown %s until %s' % (a[1], until))
    elif a[:1] == ['clear'] and len(a) == 4 and a[2] == '--reason':
        with staffdb.transaction() as c:
            was = clear(c, a[1], a[3])
        print('cooldown %s cleared (was until %s)' % (a[1], was))
    elif a[:1] == ['record'] and len(a) == 3:
        with staffdb.transaction() as c:
            record(c, a[1], a[2])
        print('recorded %s quality %s' % (a[1], a[2]))
    elif a[:1] == ['schedule'] and len(a) == 1:
        with staffdb.transaction() as c:
            plan = schedule(c)
        if not plan:
            print('no backlog jobs')
        for p in plan:
            print('job %s "%s": %s' % (p['job_id'], p['title'],
                  'wait for reset' if p['model'] is None else '%s (group %s, ~%.1f%%)' % (p['model'], p['group'], p['cost_pct'])))
    else:
        sys.stderr.write(__doc__)
        return 2


if __name__ == '__main__':
    staffdb.run_cli(main)
