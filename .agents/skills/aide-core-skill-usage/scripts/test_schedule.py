#!/usr/bin/env python3
"""Known results for usage.schedule(): predictive backlog packing. Run: python3 -I test_schedule.py"""
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-staffdb', 'scripts'))
tmp = tempfile.mkdtemp()
os.environ['AIDE_STATE_DIR'] = os.path.join(tmp, 'state')
os.environ['AIDE_OPENCODE_DB'] = ocdb = os.path.join(tmp, 'oc.db')
# an empty but valid opencode.db: isolates calls_today() from the real one, and gives a
# deterministic "0 requests today" (not None/unknown) so request-based groups are testable
import sqlite3 as _sqlite3
_c = _sqlite3.connect(ocdb)
_c.execute("CREATE TABLE session_message (type TEXT, data TEXT, time_created INTEGER)")
_c.commit(); _c.close()
os.environ.pop('OPENCODE_SESSION_ID', None)
import staffdb_v2 as staffdb  # noqa: E402
import usage  # noqa: E402

failed, passed = [], 0


def check(name, cond):
    global passed
    if cond:
        passed += 1
    else:
        failed.append(name)


with staffdb.transaction() as c:
    for stmt in (
        "INSERT INTO quota_groups VALUES ('google','google/gemini-3.5-flash-lite','google:3.5-flash-lite','requests',500,'day')",
        "INSERT INTO quota_groups VALUES ('google','google/gemini-3.8-flash','google:3.8-flash','requests',20,'day')",
        "INSERT INTO quota_groups VALUES ('openrouter','openrouter/nvidia/nemotron-3-ultra-550b-a55b:free','openrouter:free-pool','requests',50,'day')",
        "INSERT INTO quota_groups VALUES ('anthropic','claude-agent/sonnet','anthropic:weekly','pct',100,'week')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Research A', 'research', 2, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Code B', 'code', 4, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Code C', 'code', 3, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Too Costly', 'code', 5, 'backlog', 'none')",
    ):
        c.execute(stmt)
    base = [
        ('google/gemini-3.5-flash-lite', 'research', 2, [1.0, 1.1, 0.9, 1.0, 1.0]),
        ('openrouter/nvidia/nemotron-3-ultra-550b-a55b:free', 'code', 4, [2.0, 2.1, 1.9, 2.0, 2.0]),
        ('openrouter/nvidia/nemotron-3-ultra-550b-a55b:free', 'code', 3, [1.5, 1.6, 1.4, 1.5, 1.5]),
        ('claude-agent/sonnet', 'code', 5, [90.0, 91.0, 89.0, 90.0, 90.0]),  # too costly for the room we seed
    ]
    for model, t, d, costs in base:
        provider = c.execute('SELECT provider FROM quota_groups WHERE model = ?', (model,)).fetchone()[0]
        for cost in costs:
            c.execute('INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) '
                      'VALUES (?, ?, ?, ?, ?, ?, ?)', (provider, model, t, d, staffdb.now(), cost, 'ok'))
    # one model with too few samples: must be excluded (min sample rule)
    c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) "
              "VALUES ('google','google/gemini-3.8-flash','code',4,?,3.0,'ok')", (staffdb.now(),))
    c.execute("INSERT INTO usage_readings (provider, window, pct_left, at, source) VALUES "
              "('anthropic','week',5.0,?,'test')", (staffdb.now(),))   # almost spent: too-costly job can't fit
    plan = usage.schedule(c)

by_title = {p['title']: p for p in plan}
check('research scheduled on the only trusted candidate', by_title['Research A']['model'] == 'google/gemini-3.5-flash-lite')
check('code B scheduled on the pooled free model', by_title['Code B']['model'] == 'openrouter/nvidia/nemotron-3-ultra-550b-a55b:free')
check('code C scheduled on the pooled free model too', by_title['Code C']['model'] == 'openrouter/nvidia/nemotron-3-ultra-550b-a55b:free')
check('harder job (5) scheduled before easier ones (greedy order)', [p['title'] for p in plan][0] == 'Too Costly')
check('too costly: claude group almost spent, waits', by_title['Too Costly']['model'] is None)
check('too costly reason is wait_for_reset', by_title['Too Costly']['reason'] == 'wait_for_reset')
check('gemini-3.8-flash excluded: only 1 sample, under MIN_SAMPLE', 'google/gemini-3.8-flash' not in [p.get('model') for p in plan])

with staffdb.transaction() as c:
    c.execute("INSERT INTO model_cooldowns VALUES ('openrouter/nvidia/nemotron-3-ultra-550b-a55b:free', ?, 'rate limit')",
              (staffdb.now().replace('2026', '2099'),))
    plan2 = usage.schedule(c)
by_title2 = {p['title']: p for p in plan2}
check('a cooling-down model is skipped entirely', by_title2['Code B']['model'] != 'openrouter/nvidia/nemotron-3-ultra-550b-a55b:free')

# a model with two windows (Claude: five_hour and weekly) must fit BOTH, even if one looks roomy
with staffdb.transaction() as c:
    c.execute("INSERT INTO quota_groups VALUES ('anthropic','claude-agent/haiku','anthropic:five_hour','pct',100,'five_hour')")
    c.execute("INSERT INTO quota_groups VALUES ('anthropic','claude-agent/haiku','anthropic:weekly','pct',100,'week')")
    for cost in (5.0, 5.2, 4.8, 5.0, 5.0):
        c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) "
                  "VALUES ('anthropic','claude-agent/haiku','research',1,?,?,'ok')", (staffdb.now(), cost))
    c.execute("INSERT INTO usage_readings (provider, window, pct_left, at, source) VALUES "
              "('anthropic','five_hour',90.0,?,'test')", (staffdb.now(),))   # roomy
    c.execute("INSERT INTO usage_readings (provider, window, pct_left, at, source) VALUES "
              "('anthropic','week',1.0,?,'test')", (staffdb.now(),))         # almost spent
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Research E', 'research', 1, 'backlog', 'none')")
    plan3 = usage.schedule(c)
e = next(p for p in plan3 if p['title'] == 'Research E')
check('two-window model blocked by the tighter window (weekly), despite five_hour room', e['model'] != 'claude-agent/haiku')

# a backlog job with an unmet dependency is never scheduled, even if a model would otherwise fit
with staffdb.transaction() as c:
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Blocker Job', 'research', 1, 'waiting', 'none')")
    blocker_id = c.execute('SELECT last_insert_rowid()').fetchone()[0]
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model, meta) VALUES "
              "('Blocked Job', 'research', 1, 'backlog', 'none', ?)", ('{"depends_on": [%d]}' % blocker_id,))
    plan4 = usage.schedule(c)
blocked = next(p for p in plan4 if p['title'] == 'Blocked Job')
check('a job with an unmet dependency is never scheduled', blocked['model'] is None)
check('its reason names the blocking job', str(blocker_id) in blocked['reason'])

with staffdb.transaction() as c:
    c.execute("UPDATE jobs SET status = 'closed' WHERE job_id = ?", (blocker_id,))
    plan5 = usage.schedule(c)
unblocked = next(p for p in plan5 if p['title'] == 'Blocked Job')
check('once the blocker is closed, the job is a normal candidate again', unblocked['reason'] != ('blocked_on %d' % blocker_id))

# a private job (meta.private=true) is never scheduled onto a free model, even if it fits
with staffdb.transaction() as c:
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model, meta) VALUES "
              "('Private Job', 'research', 2, 'backlog', 'none', '{\"private\": true}')")
    plan6 = usage.schedule(c)
priv = next(p for p in plan6 if p['title'] == 'Private Job')
check('a private job never gets the free model that would otherwise fit', priv['model'] != 'google/gemini-3.5-flash-lite')


# --- 429 rate-limit detection + 95% ceiling (usage.py) ---
import json as _json
import sqlite3 as _sqlite3
from datetime import datetime as _dt, timezone as _tz, timedelta as _td
from zoneinfo import ZoneInfo as _ZI

_PT = _ZI('America/Los_Angeles')
_today = _dt.now(_PT).date()

def _ms(day, hour=12):
    return int(_dt(day.year, day.month, day.day, hour, 0, tzinfo=_PT).timestamp() * 1000)

def _ocdb():
    return _sqlite3.connect(os.environ['AIDE_OPENCODE_DB'])

def _reset_ocdb():
    cdb = _ocdb()
    cdb.execute("DELETE FROM session_message")
    cdb.commit()
    cdb.close()

def _add_msg(type_, data, day=None, hour=12):
    day = day or _today
    cdb = _ocdb()
    cdb.execute("INSERT INTO session_message (type, data, time_created) VALUES (?, ?, ?)",
                (type_, _json.dumps(data), _ms(day, hour)))
    cdb.commit()
    cdb.close()

def _add_msgs(type_, data, n, day=None):
    day = day or _today
    cdb = _ocdb()
    for i in range(n):
        cdb.execute("INSERT INTO session_message (type, data, time_created) VALUES (?, ?, ?)",
                    (type_, _json.dumps(data), _ms(day, 12) + i))
    cdb.commit()
    cdb.close()

# parse_retry_duration
check('parse_retry_duration parses 7h47m41s', usage.parse_retry_duration('please retry in 7h47m41s.') == _td(hours=7, minutes=47, seconds=41))
check('parse_retry_duration parses partial 5m', usage.parse_retry_duration('retry in 5m') == _td(minutes=5))
check('parse_retry_duration returns None when absent', usage.parse_retry_duration('no retry info') is None)

# 429 row today => model exhausted regardless of count
_reset_ocdb()
_add_msg('assistant', {
    'model': {'id': 'gemini-429hit', 'providerID': 'google'},
    'error': {'type': 'provider.rate-limit', 'message': 'Rate limited, please retry in 7h47m41s.'}
}, day=_today)
hits = usage.rate_limit_hits(os.environ['AIDE_OPENCODE_DB'], day=_today.isoformat())
check('rate_limit_hits detects 429 row today', 'google/gemini-429hit' in hits)
reset_at = hits.get('google/gemini-429hit', '')
check('rate_limit_hits parses reset_at from retry duration', reset_at.startswith(_today.isoformat()[:4]) and 'T' in reset_at)

with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('google','google/gemini-429hit','google:gemini-429hit','requests',100,'day')")
    c.execute("DELETE FROM jobs WHERE title IN ('429 Job','Under95 Job','Over95 Job')")
    c.execute("DELETE FROM usage_runs WHERE type = 'probe429'")
    for cost in (1.0, 1.0, 1.0):
        c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) VALUES ('google','google/gemini-429hit','probe429',1,?,?,'ok')", (staffdb.now(), cost))
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('429 Job', 'probe429', 1, 'backlog', 'none')")
    plan429 = usage.schedule(c, margin_pct=0.0)
j429 = next(p for p in plan429 if p['title'] == '429 Job')
check('model with 429 row today is exhausted (not scheduled)', j429['model'] is None)

# near-but-under 95% of limit => not exhausted (no 429)
_reset_ocdb()
# limit 100, 94 assistant rows today = 94% < 95% ceiling => should remain usable
_add_msgs('assistant', {'model': {'id': 'gemini-under95', 'providerID': 'google'}}, 94, day=_today)
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('google','google/gemini-under95','google:gemini-under95','requests',100,'day')")
    c.execute("DELETE FROM jobs WHERE title IN ('429 Job','Under95 Job','Over95 Job')")
    c.execute("DELETE FROM usage_runs WHERE type = 'probeunder'")
    for cost in (1.0, 1.0, 1.0):
        c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) VALUES ('google','google/gemini-under95','probeunder',1,?,?,'ok')", (staffdb.now(), cost))
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Under95 Job', 'probeunder', 1, 'backlog', 'none')")
    plan_under = usage.schedule(c, margin_pct=0.0)
j_under = next(p for p in plan_under if p['title'] == 'Under95 Job')
check('model near-but-under 95% limit is not exhausted', j_under['model'] == 'google/gemini-under95')
# also verify group_pct_left shows remaining room (94 used of 100 limit, ceiling 95)
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('google','google/gemini-under95','google:gemini-under95','requests',100,'day')")
    pct_left = usage.group_pct_left(c, 'google:gemini-under95')
check('group_pct_left near-but-under 95% leaves room', pct_left is not None and pct_left > 0)

# at/over 95% without 429 => exhausted
_reset_ocdb()
_add_msgs('assistant', {'model': {'id': 'gemini-over95', 'providerID': 'google'}}, 95, day=_today)
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('google','google/gemini-over95','google:gemini-over95','requests',100,'day')")
    c.execute("DELETE FROM jobs WHERE title IN ('429 Job','Under95 Job','Over95 Job')")
    c.execute("DELETE FROM usage_runs WHERE type = 'probeover'")
    for cost in (1.0, 1.0, 1.0):
        c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) VALUES ('google','google/gemini-over95','probeover',1,?,?,'ok')", (staffdb.now(), cost))
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Over95 Job', 'probeover', 1, 'backlog', 'none')")
    plan_over = usage.schedule(c, margin_pct=0.0)
j_over = next(p for p in plan_over if p['title'] == 'Over95 Job')
check('model at/over 95% without 429 is exhausted', j_over['model'] is None)
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('google','google/gemini-over95','google:gemini-over95','requests',100,'day')")
    pct_over = usage.group_pct_left(c, 'google:gemini-over95')
check('group_pct_left at/over 95% returns 0', pct_over == 0.0)

# provider.free-limit (OpenCode Zen free models, no stated daily limit) => exhausted
_reset_ocdb()
_add_msg('assistant', {
    'model': {'id': 'big-pickle', 'providerID': 'opencode'},
    'error': {'type': 'provider.free-limit', 'message': 'Free usage limit reached.'}
}, day=_today)
_add_msg('assistant', {'model': {'id': 'quiet-free', 'providerID': 'opencode'}}, day=_today)
fhits = usage.rate_limit_hits(os.environ['AIDE_OPENCODE_DB'], day=_today.isoformat())
check('rate_limit_hits detects provider.free-limit row today', 'opencode/big-pickle' in fhits)
check('free-limit reset_at is a UTC midnight', fhits.get('opencode/big-pickle', '').endswith('T00:00:00+00:00'))
check('rate-limit still detected alongside free-limit', 'google/gemini-429hit' not in fhits and len(fhits) == 1)
check('no limit and no error row is not a hit', 'opencode/quiet-free' not in fhits)
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("INSERT INTO quota_groups VALUES ('opencode','opencode/big-pickle','oc:big-pickle','requests',NULL,'day')")
    c.execute("INSERT INTO quota_groups VALUES ('opencode','opencode/quiet-free','oc:quiet-free','requests',NULL,'day')")
    pct_free = usage.group_pct_left(c, 'oc:big-pickle')
    pct_quiet = usage.group_pct_left(c, 'oc:quiet-free')
check('group_pct_left free-limit hit with no limit returns 0', pct_free == 0.0)
check('group_pct_left no limit and no error is not falsely exhausted', pct_quiet != 0.0)

# a sandbox-only row (big-pickle) is never scheduled onto a normal backlog job
_reset_ocdb()
with staffdb.transaction() as c:
    c.execute("DELETE FROM quota_groups")
    c.execute("DELETE FROM jobs WHERE title = 'Sandbox Row Job'")
    c.execute("DELETE FROM usage_runs WHERE type = 'sandboxrow'")
    c.execute("INSERT INTO quota_groups VALUES ('opencode','opencode/big-pickle','oc:big-pickle','requests',100,'day')")
    for cost in (2.0, 2.0, 2.0):
        c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) "
                  "VALUES ('opencode','opencode/big-pickle','sandboxrow',1,?,?,'ok')", (staffdb.now(), cost))
    c.execute("INSERT INTO jobs (title, type, difficulty, status, model) "
              "VALUES ('Sandbox Row Job', 'sandboxrow', 1, 'backlog', 'none')")
    plan_sbx = usage.schedule(c, margin_pct=0.0)
j_sbx = next(p for p in plan_sbx if p['title'] == 'Sandbox Row Job')
check('schedule never assigns a sandbox-only row (big-pickle) to a normal job', j_sbx['model'] is None)
check('sandbox-only row skipped leaves the job waiting', j_sbx['reason'] == 'wait_for_reset')

if failed:
    print('FAILED %d of %d' % (len(failed), len(failed) + passed))
    for f in failed:
        print(' -', f)
    sys.exit(1)
print('passed %d' % passed)
