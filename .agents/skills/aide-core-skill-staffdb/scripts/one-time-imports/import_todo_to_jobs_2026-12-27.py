#!/usr/bin/env python3
"""ONE-TIME import (Job 83, 2026-12-27): the 36 open top-level to-do items -> 36 backlog jobs.

Uses only existing tables: jobs (status backlog, meta) and list_item_imported (the link).
Nothing else changes: list_item keeps every row (open children and done rows stay as history).
Each job: title (3 to 7 words), type, difficulty, agent from the TABLE below; assignment is the
item text verbatim with its id and section in front; meta {"list_item": ID, "section": S, "private": false}.
An id that list_item_imported already holds is skipped, so a second run adds nothing.
No meta.waits_for is set: the user names the items that wait for him.

Run:  DRY=1 AIDE_STATE_DIR=DIR python3 -I import_todo_to_jobs_2026-12-27.py   (preview, writes nothing)
      AIDE_STATE_DIR=DIR python3 -I import_todo_to_jobs_2026-12-27.py          (writes, one transaction)
Delete this file after the live import is verified (Job 83).
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import staffdb_v2 as staffdb  # noqa: E402

DRY = os.environ.get('DRY') == '1'

M, R, A, V = 'aide-manager', 'aide-researcher', 'aide-assistant', 'aide-reviewer'
# item id: (title of 3 to 7 words, type, difficulty 0-5, agent). Order = order of the old list.
TABLE = {
    '2': ('Fix lint misses, retire old linters', 'code', 3, M),
    '3': ('Add missing lint checks for rules', 'code', 4, M),
    '8': ('Add comparison items to builder', 'code', 3, M),
    '9': ('Rename skills to the standard', 'code', 3, M),
    '10': ('Rethink the decisions log', 'design', 4, A),
    '12': ('Clean up handoff files', 'code', 1, A),
    '13': ('Full check of every agent', 'review', 3, V),
    '14': ('Try agnix next to our lint', 'research', 2, R),
    '15': ('Import usage log and estimate', 'code', 4, M),
    '28': ('Build scribe todo kind', 'code', 3, M),
    '29': ('Complete every agent with tests', 'code', 4, M),
    '30': ('Add workflow to every skill', 'code', 3, M),
    '38': ('Wire up the assistant workflow', 'code', 2, M),
    '41': ('Make rules enforceable with guardrails', 'design', 5, M),
    '42': ('Retire the message board', 'code', 2, M),
    '43': ('Rule for image versus staff change', 'design', 2, A),
    '44': ('Add isolated test docker daemon', 'code', 4, M),
    '45': ('Rename office to staff', 'code', 3, M),
    '47': ('Audit staff rules against D88', 'review', 3, V),
    '48': ('Build the staff.db task store', 'code', 3, M),
    '49': ('Decide per-agent identity for store', 'design', 4, A),
    '50': ('One container per agent role', 'design', 5, M),
    '55': ('Build self-improvement skill', 'code', 4, M),
    '56': ('Review the stashed requirements', 'review', 2, V),
    '57': ('Build Node 22 into image', 'code', 3, M),
    '58': ('Land the backup core skill', 'code', 2, M),
    '59': ('Sort OpenCode DB recovery items', 'research', 3, R),
    '17': ('Route every report through scribe', 'code', 3, M),
    '18': ('Add missing scribe report kinds', 'code', 3, M),
    '19': ('One call to format and publish', 'code', 3, M),
    '20': ('Lint reports against their kind', 'code', 3, M),
    '22': ('Check pandoc in new image', 'code', 1, M),
    '24': ('Make aide-help use scribe', 'code', 2, M),
    '25': ('Merge duplicate research templates', 'code', 2, M),
    '26': ('Test workflows in other assistants', 'research', 3, R),
    '27': ('Untrack .env in AIDE repo', 'code', 1, M),
}


def check_table():
    """Refuse a bad table before any write: 36 rows, each title 3 to 7 words."""
    if len(TABLE) != 36:
        sys.exit('table has %d rows, expected 36' % len(TABLE))
    for i, (title, _t, _d, _a) in TABLE.items():
        if not 3 <= len(title.split()) <= 7:
            sys.exit('item %s: title "%s" is not 3 to 7 words' % (i, title))


def main():
    """Plan from the live rows, then write all jobs and links in one transaction."""
    check_table()
    with staffdb.transaction() as c:
        # list_item_imported may be missing in a bare copy; the real db has it.
        c.execute('CREATE TABLE IF NOT EXISTS list_item_imported '
                  '(id TEXT PRIMARY KEY, imported_at TEXT NOT NULL, note TEXT NOT NULL DEFAULT \'\')')
        done_ids = {r[0] for r in c.execute('SELECT id FROM list_item_imported')}
        rows = {r['id']: r for r in c.execute("SELECT id, pos, text, section, done FROM list_item")}
        plan = []
        for i in TABLE:
            if i in done_ids:
                print('skip %s: already imported' % i)
                continue
            r = rows.get(i)
            if r is None or r['done'] != 0 or '.' in i:
                sys.exit('item %s is not an open top-level item: nothing written' % i)
            plan.append(r)
        plan.sort(key=lambda r: r['pos'])
        # Open top-level items that are neither imported nor in the table: say so, do not touch.
        extra = [r['id'] for r in rows.values()
                 if r['done'] == 0 and '.' not in r['id'] and r['id'] not in done_ids and r['id'] not in TABLE]
        if extra:
            print('note: open top-level items not in the table, left alone: %s' % ' '.join(extra))
        print('job\titem\ttype\tdiff\tagent\ttitle')
        for r in plan:
            title, type_, diff, agent = TABLE[r['id']]
            assignment = 'From to-do item %s (section: %s): %s' % (r['id'], r['section'], r['text'])
            if DRY:
                print('-\t%s\t%s\t%s\t%s\t%s' % (r['id'], type_, diff, agent, title))
                continue
            job_id = staffdb.create(c, title, agent, 'none', [], [], type_, diff, 'none',
                                    assignment=assignment, status='backlog')
            meta = json.dumps({'list_item': r['id'], 'section': r['section'], 'private': False})
            c.execute('UPDATE jobs SET meta = ? WHERE job_id = ?', (meta, job_id))
            c.execute('INSERT INTO list_item_imported (id, imported_at, note) VALUES (?, ?, ?)',
                      (r['id'], staffdb.now(), 'migrated into job %d (Job 83)' % job_id))
            print('%d\t%s\t%s\t%s\t%s\t%s' % (job_id, r['id'], type_, diff, agent, title))
        print('%s %d job(s)' % ('would create' if DRY else 'created', len(plan)))
        if DRY:
            raise SystemExit(0)


if __name__ == '__main__':
    main()
