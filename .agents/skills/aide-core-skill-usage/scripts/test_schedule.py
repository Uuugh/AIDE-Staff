#!/usr/bin/env python3
"""Known results for usage_v2.schedule(): predictive backlog packing. Run: python3 -I test_schedule.py"""
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'aide-core-skill-staffdb', 'scripts'))
tmp = tempfile.mkdtemp()
os.environ['AIDE_STATE_DIR'] = os.path.join(tmp, 'state')
os.environ.pop('OPENCODE_SESSION_ID', None)
import staffdb_v2 as staffdb  # noqa: E402
import usage_v2 as usage  # noqa: E402

failed, passed = [], 0


def check(name, cond):
    global passed
    if cond:
        passed += 1
    else:
        failed.append(name)


with staffdb.transaction() as c:
    for stmt in (
        "INSERT INTO quota_groups VALUES ('google','gemini-3.5-flash-lite','google:3.5-flash-lite','requests',500,'day')",
        "INSERT INTO quota_groups VALUES ('google','gemini-3.8-flash','google:3.8-flash','requests',20,'day')",
        "INSERT INTO quota_groups VALUES ('openrouter','nemotron-3-ultra:free','openrouter:free-pool','requests',50,'day')",
        "INSERT INTO quota_groups VALUES ('anthropic','claude-agent/sonnet','anthropic:weekly','pct',100,'week')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Research A', 'research', 2, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Code B', 'code', 4, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Code C', 'code', 3, 'backlog', 'none')",
        "INSERT INTO jobs (title, type, difficulty, status, model) VALUES ('Too Costly', 'code', 5, 'backlog', 'none')",
    ):
        c.execute(stmt)
    base = [
        ('gemini-3.5-flash-lite', 'research', 2, [1.0, 1.1, 0.9, 1.0, 1.0]),
        ('nemotron-3-ultra:free', 'code', 4, [2.0, 2.1, 1.9, 2.0, 2.0]),
        ('nemotron-3-ultra:free', 'code', 3, [1.5, 1.6, 1.4, 1.5, 1.5]),
        ('claude-agent/sonnet', 'code', 5, [90.0, 91.0, 89.0, 90.0, 90.0]),  # too costly for the room we seed
    ]
    for model, t, d, costs in base:
        provider = c.execute('SELECT provider FROM quota_groups WHERE model = ?', (model,)).fetchone()[0]
        for cost in costs:
            c.execute('INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) '
                      'VALUES (?, ?, ?, ?, ?, ?, ?)', (provider, model, t, d, staffdb.now(), cost, 'ok'))
    # one model with too few samples: must be excluded (min sample rule)
    c.execute("INSERT INTO usage_runs (provider, model, type, difficulty, started, cost_pct, outcome) "
              "VALUES ('google','gemini-3.8-flash','code',4,?,3.0,'ok')", (staffdb.now(),))
    c.execute("INSERT INTO usage_readings (provider, window, pct_left, at, source) VALUES "
              "('anthropic','week',5.0,?,'test')", (staffdb.now(),))   # almost spent: too-costly job can't fit
    plan = usage.schedule(c)

by_title = {p['title']: p for p in plan}
check('research scheduled on the only trusted candidate', by_title['Research A']['model'] == 'gemini-3.5-flash-lite')
check('code B scheduled on the pooled free model', by_title['Code B']['model'] == 'nemotron-3-ultra:free')
check('code C scheduled on the pooled free model too', by_title['Code C']['model'] == 'nemotron-3-ultra:free')
check('harder job (5) scheduled before easier ones (greedy order)', [p['title'] for p in plan][0] == 'Too Costly')
check('too costly: claude group almost spent, waits', by_title['Too Costly']['model'] is None)
check('too costly reason is wait_for_reset', by_title['Too Costly']['reason'] == 'wait_for_reset')
check('gemini-3.8-flash excluded: only 1 sample, under MIN_SAMPLE', 'gemini-3.8-flash' not in [p.get('model') for p in plan])

with staffdb.transaction() as c:
    c.execute("INSERT INTO model_cooldowns VALUES ('nemotron-3-ultra:free', ?, 'rate limit')",
              (staffdb.now().replace('2026', '2099'),))
    plan2 = usage.schedule(c)
by_title2 = {p['title']: p for p in plan2}
check('a cooling-down model is skipped entirely', by_title2['Code B']['model'] != 'nemotron-3-ultra:free')

if failed:
    print('FAILED %d of %d' % (len(failed), len(failed) + passed))
    for f in failed:
        print(' -', f)
    sys.exit(1)
print('passed %d' % passed)
