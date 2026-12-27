#!/usr/bin/env python3
"""Decisions, requirements and sandbox calls in staff.db (Job 81). The shell scripts decisions.sh,
requirements.sh and sandbox.sh call this; their commands and output stay as they were with the TSV files.

usage: tsvdb.py dec-add|dec-find|dec-show|dec-list ...
       tsvdb.py req-list|req-add|req-retire|req-retarget|req-setcheck|req-checks|req-show|req-check ...
       tsvdb.py req-import [--reset] [FILE] | req-export [FILE]
       tsvdb.py sandbox-add DAY MODEL COUNT
Exit: 0 ok, 1 refused or runtime problem (message on stderr), 2 usage error.

requirements.tsv in git is an export of the requirements table: every change rewrites it (sorted by number),
and req-import loads it (the office gets new rules that way). The path is AIDE_REQUIREMENTS_FILE or
../../aide-requirements/requirements.tsv.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staffdb_v2 as staffdb  # noqa: E402

REQ_HEADER = ['id', 'text', 'reason', 'applies_to', 'status', 'retired', 'validate']
CHECK_RE = re.compile(r'^[a-z0-9-]+/[A-Za-z0-9_-][A-Za-z0-9._-]*$')


# Raised for a wrong command line (kept for callers that catch it).
class Usage(Exception):
    pass


# Raised when a command is refused; main prints it and exits 1.
class Fail(Exception):
    pass


# Where the git export of the requirements is.
def export_path():
    return os.environ.get('AIDE_REQUIREMENTS_FILE') or os.path.join(HERE, '..', '..', 'aide-requirements', 'requirements.tsv')


# ---------- decisions ----------

# The status text of a decision as the log printed it.
def dec_status(r):
    return 'active' if r['status'] == 'active' else 'superseded by D%d' % r['superseded_by']


# One decision as the text block that find and show print.
def dec_block(r):
    b = '## D%d | %s | %s\nAgent: %s\nStatus: %s' % (r['decision_id'], r['date'], r['title'], r['agent'], dec_status(r))
    if r['tags'] != '':
        b += '\nTags: ' + r['tags']
    return b + '\nDecision: %s\nWhy: %s' % (r['decision'], r['why'])


# Decisions in number order, for one agent or all, active only unless all_.
def dec_rows(c, agent, all_):
    q = 'SELECT * FROM decisions WHERE 1=1'
    args = []
    if agent:
        q += ' AND agent = ?'
        args.append(agent)
    if not all_:
        q += " AND status = 'active'"
    return c.execute(q + ' ORDER BY decision_id', args).fetchall()


# Add a decision and mark the ones it supersedes, in one transaction; print its id.
def dec_add(a):
    f = dict(agent='aide-assistant', date='', title='', decision='', why='', tags='', sup='')
    f.update(dict(zip(('agent', 'date', 'title', 'decision', 'why', 'tags', 'sup'), a)))
    sup = [int(x) for x in f['sup'].split(',') if x]
    with staffdb.transaction() as c:
        new = (c.execute('SELECT MAX(decision_id) FROM decisions').fetchone()[0] or 0) + 1
        for n in sup:
            if not c.execute('SELECT 1 FROM decisions WHERE decision_id = ?', (n,)).fetchone():
                raise Fail('cannot supersede missing id D%d' % n)
        c.execute('INSERT INTO decisions(decision_id, agent, date, status, title, tags, decision, why) VALUES (?,?,?,?,?,?,?,?)',
                  (new, f['agent'], f['date'], 'active', f['title'], f['tags'], f['decision'], f['why']))
        for n in sup:
            c.execute("UPDATE decisions SET status = 'superseded', superseded_by = ? WHERE decision_id = ?", (new, n))
    print('D%d' % new)


# Print the blocks that hold every term.
def dec_find(a):
    agent, all_, terms = a[0], a[1] == '1', [t.lower() for t in a[2:]]
    with staffdb.transaction() as c:
        rows = dec_rows(c, agent, all_)
    out = [dec_block(r) for r in rows if all(t in dec_block(r).lower() for t in terms)]
    if out:
        print('\n\n'.join(out))


# Print one decision block, or fail when it is missing.
def dec_show(a):
    with staffdb.transaction() as c:
        r = c.execute('SELECT * FROM decisions WHERE decision_id = ?', (int(a[0]),)).fetchone()
    if not r:
        raise Fail('no such entry: D%d' % int(a[0]))
    print(dec_block(r))


# Print one line per decision.
def dec_list(a):
    with staffdb.transaction() as c:
        rows = dec_rows(c, a[0], a[1] == '1')
    for r in rows:
        print('D%d | %s | %s | %s' % (r['decision_id'], r['agent'], dec_status(r), r['title']))


# ---------- requirements ----------

# The text id of a requirement number: 12 gives R12.
def rid(n):
    return 'R%d' % n


def req_line(r):
    """The export row of a requirement, as a list of seven strings."""
    return [rid(r['req_id']), r['text'], r['reason'], r['applies_to'], r['status'],
            'D%d' % r['retired_by'] if r['retired_by'] is not None else '', r['validate']]


# The whole export file as text, rows in number order.
def export_text(c):
    rows = c.execute('SELECT * FROM requirements ORDER BY req_id').fetchall()
    return '\n'.join(['\t'.join(REQ_HEADER)] + ['\t'.join(req_line(r)) for r in rows]) + '\n'


def write_export(c):
    """Rewrite the git export from the table. Atomic: a temp file, then a rename."""
    path = os.path.abspath(export_path())
    tmp = path + '.tmp%d' % os.getpid()
    try:
        with open(tmp, 'w', encoding='utf-8', newline='') as f:
            f.write(export_text(c))
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def parse_file(path):
    """(header, rows) of a requirements file; each row is a list of strings."""
    with open(path, encoding='utf-8', newline='') as f:
        lines = f.read().split('\n')
    if lines and lines[-1] == '':
        lines.pop()
    return lines[0] if lines else '', [x.split('\t') for x in lines[1:]]


def load_rows(c, bootstrap=True):
    """Make sure the table has the rules: an empty table loads the export once (a fresh office)."""
    if bootstrap and not c.execute('SELECT 1 FROM requirements LIMIT 1').fetchone() and os.path.isfile(export_path()):
        import_rows(c, parse_file(export_path())[1], reset=False)


# Load rows into the table by id; with reset also drop rules the file lacks.
def import_rows(c, rows, reset):
    added = updated = 0
    seen = set()
    for r in rows:
        r = r + [''] * (7 - len(r))
        n = int(r[0][1:])
        seen.add(n)
        want = (r[1], r[2], r[3], r[4], int(r[5][1:]) if r[5] else None, r[6])
        have = c.execute('SELECT text, reason, applies_to, status, retired_by, validate FROM requirements WHERE req_id = ?', (n,)).fetchone()
        if have is None:
            c.execute('INSERT INTO requirements(req_id, text, reason, applies_to, status, retired_by, validate) VALUES (?,?,?,?,?,?,?)',
                      (n, want[0], want[1], want[2], want[3], want[4], want[5]))
            added += 1
        elif tuple(have) != want:
            c.execute('UPDATE requirements SET text=?, reason=?, applies_to=?, status=?, retired_by=?, validate=? WHERE req_id=?',
                      (*want, n))
            updated += 1
    removed = 0
    if reset:
        for (n,) in c.execute('SELECT req_id FROM requirements').fetchall():
            if n in seen:
                continue
            used = c.execute('SELECT 1 FROM job_validations WHERE requirement = ?', (rid(n),)).fetchone()
            if not used:
                c.execute('DELETE FROM requirements WHERE req_id = ?', (n,))
                removed += 1
    return added, updated, removed


def problems_of(header, rows, dec_ids):
    """The old requirements.sh check, on rows of strings. dec_ids None: do not look decisions up."""
    out = []
    cols = None
    if header == '\t'.join(REQ_HEADER[:6]):
        cols = 6
    elif header == '\t'.join(REQ_HEADER):
        cols = 7
    else:
        cols = 7
        out.append('line 1: bad header')
    ids = {r[0] for r in rows}
    seen = set()
    for i, r in enumerate(rows, 2):
        # Record one problem with its line number.
        def err(m):
            out.append('line %d: %s' % (i, m))
        if len(r) != cols:
            err('expected %d columns, got %d' % (cols, len(r)))
            continue
        if not re.match(r'^R[0-9]+$', r[0]):
            err('bad id: ' + r[0])
        elif r[0] in seen:
            err('duplicate id ' + r[0])
        seen.add(r[0])
        if r[1] == '':
            err(r[0] + ' has empty text')
        for w in re.sub(r'[^A-Za-z0-9]+', ' ', r[1] + ' ' + r[2]).split():
            if re.match(r'^R[0-9]+$', w) and w not in ids:
                err('%s names %s, which is not a rule' % (r[0], w))
        if r[3] == '':
            err(r[0] + ' has empty applies_to')
        if r[4] == 'active':
            if r[2] == '':
                err(r[0] + ' is active and has no reason')
            if r[5] != '':
                err(r[0] + ' is active but has a retired value')
        elif r[4] == 'retired':
            if not re.match(r'^D[0-9]+$', r[5]):
                err(r[0] + ' is retired and has no decision id')
            elif dec_ids is not None and int(r[5][1:]) not in dec_ids:
                err('%s decision %s not in the decisions table' % (r[0], r[5]))
        else:
            err('%s has bad status: %s' % (r[0], r[4]))
    return out


# The decision numbers in the table, or None when it has none (the office).
def decision_ids(c):
    ids = {n for (n,) in c.execute('SELECT decision_id FROM decisions')}
    return ids if ids else None


# Print the rules, one line each.
def req_list(a):
    target, all_ = a[0], a[1] == '1'
    with staffdb.transaction() as c:
        load_rows(c)
        rows = c.execute('SELECT * FROM requirements ORDER BY req_id').fetchall()
    for r in rows:
        if not all_ and r['status'] != 'active':
            continue
        if target and not any(x in (target, 'all') for x in r['applies_to'].split(',')):
            continue
        s = '' if r['status'] == 'active' else ' (%s %s)' % (r['status'], req_line(r)[5])
        print('%s [%s]%s %s' % (rid(r['req_id']), r['applies_to'], s, r['text']))


# Add a rule, rewrite the export and print its id.
def req_add(a):
    text, reason, applies, check = a
    with staffdb.transaction() as c:
        load_rows(c)
        n = (c.execute('SELECT MAX(req_id) FROM requirements').fetchone()[0] or 0) + 1
        c.execute('INSERT INTO requirements(req_id, text, reason, applies_to, status, validate) VALUES (?,?,?,?,?,?)',
                  (n, text, reason, applies, 'active', check))
        write_export(c)
    print(rid(n))


# Fail unless the decision is in the table.
def need_decision(c, d):
    if not c.execute('SELECT 1 FROM decisions WHERE decision_id = ?', (int(d[1:]),)).fetchone():
        raise Fail('%s is not in the decisions table' % d)


# Retire an active rule by a decision and rewrite the export.
def req_retire(a):
    n, d = int(a[0][1:]), a[1]
    with staffdb.transaction() as c:
        load_rows(c)
        if not c.execute("SELECT 1 FROM requirements WHERE req_id = ? AND status = 'active'", (n,)).fetchone():
            raise Fail('%s not found or not active' % a[0])
        need_decision(c, d)
        c.execute("UPDATE requirements SET status = 'retired', retired_by = ? WHERE req_id = ?", (int(d[1:]), n))
        write_export(c)
    print('%s retired by %s' % (a[0], d))


# Replace one target by another in the active rules.
def req_retarget(a):
    old, new, d = a
    count = 0
    with staffdb.transaction() as c:
        load_rows(c)
        need_decision(c, d)
        for r in c.execute("SELECT req_id, applies_to FROM requirements WHERE status = 'active'").fetchall():
            parts = r['applies_to'].split(',')
            if old not in parts:
                continue
            out = []
            for p in parts:
                for q in (new if p == old else p).split(','):
                    if q not in out:
                        out.append(q)
            c.execute('UPDATE requirements SET applies_to = ? WHERE req_id = ?', (','.join(out), r['req_id']))
            count += 1
        write_export(c)
    print('%d rules changed' % count, file=sys.stderr)


# Set the validate column of a rule.
def req_setcheck(a):
    n = int(a[0][1:])
    with staffdb.transaction() as c:
        load_rows(c)
        if not c.execute('SELECT 1 FROM requirements WHERE req_id = ?', (n,)).fetchone():
            raise Fail('%s not found' % a[0])
        c.execute('UPDATE requirements SET validate = ? WHERE req_id = ?', (a[1], n))
        write_export(c)


# Print the id and check of each active rule.
def req_checks(a):
    want = set(a[0].split(',')) if a[0] else set()
    with staffdb.transaction() as c:
        load_rows(c)
        rows = c.execute("SELECT * FROM requirements WHERE status = 'active' ORDER BY req_id").fetchall()
    for r in rows:
        if want and not any(x in want or x == 'all' for x in r['applies_to'].split(',')):
            continue
        print('%s\t%s' % (rid(r['req_id']), r['validate']))


# Print one rule field by field.
def req_show(a):
    n = int(a[0][1:])
    with staffdb.transaction() as c:
        load_rows(c)
        r = c.execute('SELECT * FROM requirements WHERE req_id = ?', (n,)).fetchone()
    if not r:
        raise Fail('%s not found' % a[0])
    x = req_line(r)
    print('id:         %s\ntext:       %s\nreason:     %s\napplies_to: %s\nstatus:     %s\nretired:    %s\nvalidate:   %s' % tuple(x))


def req_check(a):
    """Checks the table and that the git export matches it; with a FILE, checks that file only."""
    bad = []
    with staffdb.transaction() as c:
        if a:
            header, rows = parse_file(a[0])
            bad = problems_of(header, rows, decision_ids(c))
        else:
            load_rows(c)
            text = export_text(c).split('\n')
            header, rows = text[0], [x.split('\t') for x in text[1:-1]]
            bad = problems_of(header, rows, decision_ids(c))
            path = export_path()
            if os.path.isfile(path) and open(path, encoding='utf-8', newline='').read() != export_text(c):
                bad.append('the export %s differs from the table: run requirements.sh import (or export)' % os.path.basename(path))
    for b in bad:
        print(b)
    if bad:
        print('check: FAIL', file=sys.stderr)
        raise SystemExit(1)
    print('check: ok')


# Load the export file (or FILE) into the table.
def req_import(a):
    reset = '--reset' in a
    files = [x for x in a if x != '--reset']
    path = files[0] if files else export_path()
    if not os.path.isfile(path):
        raise Fail('missing ' + path)
    header, rows = parse_file(path)
    bad = problems_of(header, rows, None)
    if bad:
        raise Fail('refusing to import %s:\n%s' % (path, '\n'.join(bad)))
    with staffdb.transaction() as c:
        added, updated, removed = import_rows(c, rows, reset)
    print('imported %d rules: %d added, %d updated, %d removed' % (len(rows), added, updated, removed))


# Write the table to the export file (or FILE).
def req_export(a):
    with staffdb.transaction() as c:
        if a:
            os.environ['AIDE_REQUIREMENTS_FILE'] = a[0]
        write_export(c)


def get_requirement(c, text_id):
    """Job 157: the one lookup of a rule by its id ('R12'). A dict of the export columns, or None."""
    m = re.match(r'^R([0-9]+)$', text_id or '')
    r = c.execute('SELECT * FROM requirements WHERE req_id = ?', (int(m.group(1)),)).fetchone() if m else None
    return dict(zip(REQ_HEADER, req_line(r))) if r else None


# ---------- sandbox calls ----------

# Add one row of model calls that a sandbox run reported.
def sandbox_add(a):
    day, model, n = a
    with staffdb.transaction() as c:
        c.execute('INSERT INTO sandbox_calls(day, model, requests, at) VALUES (?,?,?,?)', (day, model, int(n), staffdb.now()))


def sandbox_calls(day):
    """[(model, requests)] reported for DAY. Empty when the database cannot be read."""
    # A plain read, not a write transaction: usage.py calls this while it holds its own transaction.
    import sqlite3
    try:
        c = sqlite3.connect(staffdb.db_path(), timeout=30)
        try:
            return [(m, n) for m, n in c.execute(
                'SELECT model, requests FROM sandbox_calls WHERE day = ? AND requests < 100000 ORDER BY call_id', (day,))]
        finally:
            c.close()
    except sqlite3.Error:
        return []


COMMANDS = {
    'dec-add': dec_add, 'dec-find': dec_find, 'dec-show': dec_show, 'dec-list': dec_list,
    'req-list': req_list, 'req-add': req_add, 'req-retire': req_retire, 'req-retarget': req_retarget,
    'req-setcheck': req_setcheck, 'req-checks': req_checks, 'req-show': req_show, 'req-check': req_check,
    'req-import': req_import, 'req-export': req_export, 'sandbox-add': sandbox_add,
}


# Run the command in argv and turn its refusal into an exit code.
def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        COMMANDS[argv[1]](argv[2:])
    except Fail as e:
        print('tsvdb.py: %s' % e, file=sys.stderr)
        return 1
    except (IndexError, ValueError) as e:
        print('tsvdb.py: bad arguments: %s' % e, file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
