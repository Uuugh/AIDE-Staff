#!/usr/bin/env python3
"""ALREADY RUN against the live staff.db on 2026-12-22 (31 jobs, see job.md). Kept here as a
record, not meant to run again (it would create duplicate jobs). See mark-imported-proposal.md
in the task deliverables folder for how the source list_item rows were marked, separately.

One-time LOOSE import (option A, 2026-12-22): old to-do's agent/skill scaffolding -> jobs.
One backlog/waiting job per agent or skill: title + a note, NOT the stale step-by-step done
flags (confirmed stale: aide-manager's 5 skills share one copy-pasted done pattern, and much
has been discussed since these were written). Read-only on list_item, additive on jobs.
Run DRY=1 to preview.
"""
import os
import sqlite3
import sys

# Find staffdb.py from this file's place in the repo, so no workspace path is hardcoded (R231).
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import staffdb

DRY = os.environ.get('DRY') == '1'
SKILLS_DIR = '/home/aide/staff/.agents/skills'
AGENTS_DIR = '/home/aide/staff/.agents/agents'

# (section, id, title, is_agent, parent title or None, skip reason or None)
UNITS = [
    ('Agents and skills', 'A1', 'aide-assistant (agent)', True, None, None),
    ('Agents and skills', 'A1.6', 'aide-assistant', False, 'aide-assistant (agent)', None),
    ('Agents and skills', 'A1.7', 'aide-assistant-skill-decisions', False, 'aide-assistant (agent)', None),
    ('Agents and skills', 'A1.8', 'aide-assistant-skill-todo', False, 'aide-assistant (agent)', None),
    ('Agents and skills', 'A2', 'aide-researcher (agent)', True, None, None),
    ('Agents and skills', 'A2.6', 'aide-researcher-skill', False, 'aide-researcher (agent)', None),
    ('Agents and skills', 'A3', 'aide-help (agent)', True, None, None),
    ('Agents and skills', 'A3.6', 'aide-help', False, 'aide-help (agent)', None),
    ('In order', '5', 'aide-manager (agent)', True, None, None),
    ('In order', '5.2', 'aide-manager-skill', False, 'aide-manager (agent)', 'stale: identical done-pattern copied across all 5 manager skills, see 5.3-5.6'),
    ('In order', '5.3', 'aide-manager-skill-build', False, 'aide-manager (agent)', 'stale: see 5.2'),
    ('In order', '5.4', 'aide-manager-skill-build-skill', False, 'aide-manager (agent)', 'stale: see 5.2'),
    ('In order', '5.5', 'aide-manager-skill-build-agent', False, 'aide-manager (agent)', 'stale: see 5.2'),
    ('In order', '5.6', 'aide-manager-skill-build-template', False, 'aide-manager (agent)', 'stale: see 5.2'),
    ('In order', '6', 'aide-reviewer (agent)', True, None, None),
    ('In order', '6.2', 'aide-reviewer-skill', False, 'aide-reviewer (agent)', None),
    # A4: standalone core/coder skills, not tied to one agent
    ('Agents and skills', 'A4.1', 'aide-coder-skill-bash', False, None, None),
    ('Agents and skills', 'A4.2', 'aide-coder-skill-dart-flutter', False, None, None),
    ('Agents and skills', 'A4.3', 'aide-coder-skill-dart-flutter-feature', False, None, None),
    ('Agents and skills', 'A4.4', 'aide-coder-skill-dart-flutter-test', False, None, None),
    ('Agents and skills', 'A4.5', 'aide-coder-skill-dart-quality', False, None, None),
    ('Agents and skills', 'A4.6', 'aide-core', False, None, None),
    ('Agents and skills', 'A4.7', 'aide-core-skill-backup', False, None, None),
    ('Agents and skills', 'A4.8', 'aide-core-skill-board', False, None, None),
    ('Agents and skills', 'A4.9', 'aide-core-skill-librarian', False, None, None),
    ('Agents and skills', 'A4.10', 'aide-core-skill-lint', False, None, None),
    ('Agents and skills', 'A4.11', 'aide-core-skill-sandbox', False, None, None),
    ('Agents and skills', 'A4.12', 'aide-core-skill-scribe', False, None,
     'see also: 4 open items in "Scribe: consistent reports", and "Other" notes (research template duplicated, aide-help should use scribe, Pandoc check)'),
    ('Agents and skills', 'A4.13', 'aide-core-websearch', False, None, None),
    ('Agents and skills', 'A4.14', 'aide-manage-usage', False, None, 'SUPERSEDED: folded into aide-core-skill-usage already (see handoff); not imported'),
    ('Agents and skills', 'A4.15', 'aide-requirements', False, None, None),
]
# small loose items that don't map onto a named skill above
STANDALONE_NOTES = [
    ('cross-cutting', 'Workflow and agents for other coding assistants', 'waiting',
     'Old note (In order / Other #26): workflow and agents for Claude Code, Codex and Copilot were untested as of 2026-12-20. Re-check relevance.'),
]


# Tell whether a skill or agent named in the old list exists now as a folder or a file.
def exists_on_disk(name):
    return os.path.isdir(os.path.join(SKILLS_DIR, name)) or os.path.isfile(os.path.join(AGENTS_DIR, name.replace(' (agent)', '') + '.md'))


# Read whether a top-level item of the old list was marked done.
def top_done(c_ro, section, node_id):
    r = c_ro.execute('SELECT done FROM list_item WHERE section = ? AND id = ?', (section, node_id)).fetchone()
    return bool(r and r['done'])


report, written = [], []
with sqlite3.connect('file:%s?mode=ro' % staffdb.db_path(), uri=True) as c_ro:
    c_ro.row_factory = sqlite3.Row
    for section, node_id, title, is_agent, parent, skip in UNITS:
        on_disk = exists_on_disk(title)
        done = top_done(c_ro, section, node_id)
        report.append((title, parent, on_disk, done, skip))

print('%-38s %-28s %-7s %-5s %s' % ('title', 'parent', 'on_disk', 'done', 'skip reason'))
for title, parent, on_disk, done, skip in report:
    print('%-38s %-28s %-7s %-5s %s' % (title, parent or '', on_disk, done, skip or ''))
for title, status, _, note in STANDALONE_NOTES:
    print('%-38s %-28s %-7s %-5s %s' % (title, '(standalone note)', '', '', note[:50]))

if DRY:
    print('\nDRY RUN: nothing written. %d units, %d standalone notes.' % (len(UNITS) - sum(1 for *_, s in UNITS if s and 'SUPERSEDED' in s), len(STANDALONE_NOTES)))
    sys.exit(0)

note_texts = {
    'aide-core-skill-scribe': 'Open follow-up (old to-do, "Scribe: consistent reports"): not every report kind goes through '
        'scribe yet (help still uses its own converter; template builder too); missing kinds: results, list, comparison; '
        'needs one script call to format+publish+update the link; needs a lint-before-publish step. Also: the research '
        'template exists twice (aide-core and scribe) - reconcile. Pandoc: check it in the image, then test scribe.',
}

with staffdb.transaction() as c:
    title_to_job = {}
    for section, node_id, title, is_agent, parent, skip in UNITS:
        if skip and 'SUPERSEDED' in skip:
            continue
        on_disk = exists_on_disk(title)
        assignment = ('Imported 2026-12-22 from the old to-do list (%s %s). %s' %
                      (section, node_id, 'A file or folder with this name already exists: re-interview before treating '
                       'this as new work, the checklist predates it.' if on_disk else 'No matching file or folder found yet.'))
        if skip:
            assignment += ' NOTE: ' + skip
        if title in note_texts:
            assignment += ' ' + note_texts[title]
        parent_job_id = title_to_job.get(parent) if parent else None
        job_id = staffdb.create(c, title, 'aide-manager', 'none', [], [], 'agent-build' if is_agent else 'skill-build',
                                 4 if is_agent else 3, 'none', parent_job_id=parent_job_id, status='backlog',
                                 assignment=assignment[:4000])
        staffdb.log(c, job_id, 'migration', 'import', 'loose import from the old to-do list', 'info')
        title_to_job[title] = job_id
        written.append((title, job_id))
    for _category, title, status, note in STANDALONE_NOTES:
        job_id = staffdb.create(c, title, 'aide-assistant', 'none', [], [], 'note', 1, 'none', status='backlog',
                                 assignment=note[:4000])
        staffdb.log(c, job_id, 'migration', 'import', 'loose import, standalone note', 'info')
        written.append((title, job_id))

print('\nwrote %d jobs:' % len(written))
for title, job_id in written:
    print(' ', job_id, title)
