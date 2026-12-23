#!/usr/bin/env python3
"""Additive migration to schema v2. Safe to run twice: it only creates tables that don't exist
(staffdb_v2._ready(), via transaction()) and seeds quota_groups rows that aren't already there.
It never touches, alters or drops the old task/subtask/run/score/quota/log tables, so the old
task.py and the manager's own staffdb.py keep working on the same file. Run against a COPY first.

usage: migrate_v2.py [--quiet]
Exit: 0 ok, 1 error.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staffdb_v2 as staffdb  # noqa: E402

# (provider, model, group_name, unit, limit_per_window, window)
# Pooling judgment calls, recorded so a reviewer can check them:
# - OpenRouter: every `:free` model shares one 50/day pool (stated in usage-ladder.md).
# - Groq: the ladder gives each model its own 100 RPD line; nothing says they pool, so each
#   model gets its own group. Unverified: could be one pool, like OpenRouter.
# - Cloudflare: unit 'neurons' with no known per-call cost (see usage-ladder.md): no row is
#   added, so schedule() naturally excludes it (no quota_groups row -> no candidate).
# - OpenCode Zen (big-pickle, deepseek-v4.1-flash-free): "daily limit not published": no row,
#   excluded from the predictive scheduler the same way, until a limit is known.
# - Claude: one account-wide pool per window, shared by every claude-agent/* model. Two rows
#   per model (five_hour, week) since schedule() requires a candidate to fit every window it draws on.
# model: the full id as it appears in jobs.model / usage_runs.model (provider/name, no #low:
# usage.pick()/ladder() always strip a trailing #low before storing a model id).
SEED = (
    ('google', 'google/gemini-3.5-flash-lite', 'google:3.5-flash-lite', 'requests', 500, 'day'),
    ('google', 'google/gemini-3.8-flash', 'google:3.8-flash', 'requests', 20, 'day'),
    ('openrouter', 'openrouter/nvidia/nemotron-3-ultra-550b-a55b:free', 'openrouter:free-pool', 'requests', 50, 'day'),
    ('groq', 'groq/openai/gpt-oss-120b', 'groq:gpt-oss-120b', 'requests', 100, 'day'),
    ('groq', 'groq/openai/gpt-oss-20b', 'groq:gpt-oss-20b', 'requests', 100, 'day'),
    ('anthropic', 'claude-agent/haiku', 'anthropic:five_hour', 'pct', 100, 'five_hour'),
    ('anthropic', 'claude-agent/haiku', 'anthropic:weekly', 'pct', 100, 'week'),
    ('anthropic', 'claude-agent/sonnet', 'anthropic:five_hour', 'pct', 100, 'five_hour'),
    ('anthropic', 'claude-agent/sonnet', 'anthropic:weekly', 'pct', 100, 'week'),
)


def seed_quota_groups(c):
    added = 0
    for provider, model, group_name, unit, limit_per_window, window in SEED:
        if c.execute('SELECT 1 FROM quota_groups WHERE provider = ? AND model = ? AND window = ?',
                     (provider, model, window)).fetchone():
            continue
        c.execute('INSERT INTO quota_groups (provider, model, group_name, unit, limit_per_window, window) '
                  'VALUES (?, ?, ?, ?, ?, ?)', (provider, model, group_name, unit, limit_per_window, window))
        added += 1
    return added


def main(a):
    quiet = a[:1] == ['--quiet']
    before = os.path.isfile(staffdb.db_path())
    with staffdb.transaction() as c:
        new_tables = {r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type IN ('table','view')")}
        added = seed_quota_groups(c)
    if not quiet:
        print('db: %s' % staffdb.db_path())
        print('existed before: %s' % before)
        print('v2 tables/views present: %s' % ', '.join(sorted(
            t for t in new_tables if t in ('jobs', 'job_steps', 'job_validations', 'verdicts', 'job_history',
                                            'usage_runs', 'usage_readings', 'quota_groups', 'model_cooldowns',
                                            'usage_promos', 'usage_estimates', 'job_dashboard', 'todo_item'))))
        print('quota_groups rows added this run: %d' % added)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
