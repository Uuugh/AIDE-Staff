"""One-time import of the file tasks into the staff store (staffdb.py). Run with python3 -I.

Usage: migrate-to-db.py DELIVERABLES [--list NAME]
Reads only: the old files stay where they are. Reads:
  DELIVERABLES/NAME.d/tasks/ID/ (agent, steps, state, gates, target, source, sha): todo tasks
  DELIVERABLES/aide-manager/*.d/workflow.tsv and the topic folders that workflow.sh status reads
  (DELIVERABLES/*.d/workflow.tsv, DELIVERABLES/*/DATE-*.d/workflow.tsv): workflow steps
Idempotent: a task whose steps are already in the store is skipped, so a second run imports nothing.
The store is AIDE_STATE_DIR/staff.db. Prints the counts. Exit: 0 ok, 1 failure, 2 usage error.
"""
import datetime, glob, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import staffdb  # noqa: E402

USAGE = 'usage: migrate-to-db.py DELIVERABLES [--list NAME]'


def lines_of(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return [l.rstrip('\r\n') for l in f]


def text_of(path):
    return lines_of(path)[0].strip() if os.path.isfile(path) and lines_of(path) else ''


def iso(ts_epoch):
    return datetime.datetime.fromtimestamp(ts_epoch, datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def todo_tasks(folder):
    """(id, dir) of each task folder of the list."""
    return [(os.path.basename(d), d) for d in sorted(glob.glob(os.path.join(folder, 'tasks', '*')))
            if os.path.isfile(os.path.join(d, 'steps'))]


def workflow_files(root):
    """(topic, path) of each workflow.tsv that workflow.sh reads."""
    found = {}
    for pat in ('*.d/workflow.tsv', '*/[0-9][0-9][0-9][0-9]-*.d/workflow.tsv'):
        for p in glob.glob(os.path.join(root, pat)):
            topic = os.path.basename(os.path.dirname(p))[:-2]
            found.setdefault(topic, p)
    return sorted(found.items())


def import_todo(c, task, d, src_dir):
    if any(True for _ in c.execute("SELECT 1 FROM step WHERE task_id = ? AND kind = 'todo'", (task,))):
        return False
    steps = []
    for l in lines_of(os.path.join(d, 'steps')):
        parts = l.split('\t')
        if len(parts) >= 2 and parts[0]:
            steps.append((parts[0], parts[1]))
    if not steps:
        return False
    gates_path = os.path.join(d, 'gates')
    gates = set(lines_of(gates_path)) if os.path.isfile(gates_path) else None
    states = {}
    for l in lines_of(os.path.join(d, 'state')) if os.path.isfile(os.path.join(d, 'state')) else []:
        p = l.split('\t')
        if p and p[0]:
            states[p[0]] = p + [''] * (5 - len(p))
    agent = text_of(os.path.join(d, 'agent')) or 'aide-manager'
    target = text_of(os.path.join(d, 'target'))
    source = text_of(os.path.join(d, 'source'))
    sha = text_of(os.path.join(d, 'sha'))
    created = iso(os.stat(d).st_mtime)
    if c.execute('SELECT 1 FROM task WHERE id = ?', (task,)).fetchone() is None:
        c.execute('INSERT INTO task (id, title, agent, created, source, sha) VALUES (?, ?, ?, ?, ?, ?)',
                  (task, target, agent, created, source, sha))
    for pos, (sid, title) in enumerate(steps, 1):
        s = states.get(sid)
        same = s is not None and s[2] == title
        gate = 1 if gates is None or sid in gates else 0
        c.execute("INSERT INTO step (task_id, kind, path, pos, title, state, note, evidence, gate, updated) "
                  "VALUES (?, 'todo', ?, ?, ?, ?, ?, ?, ?, '')",
                  (task, sid, pos, title, s[1] if same and s[1] else 'open', s[4] if same else '',
                   s[3] if same else '', gate))
    staffdb.log(c, task, 'migrate', 'import', src_dir)
    return True


def import_workflow(c, topic, path):
    if any(True for _ in c.execute("SELECT 1 FROM step WHERE task_id = ? AND kind = 'build'", (topic,))):
        return 0
    rows = []
    for l in lines_of(path):
        p = l.split('\t') + ['', '', '', '']
        if p[0]:
            rows.append(p[:4])
    if not rows:
        return 0
    row = c.execute('SELECT flow FROM task WHERE id = ?', (topic,)).fetchone()
    if row is None:
        c.execute("INSERT INTO task (id, agent, created, flow) VALUES (?, 'aide-manager', ?, 'build')",
                  (topic, rows[0][1] or staffdb.now()))
    else:
        c.execute("UPDATE task SET flow = 'build' WHERE id = ?", (topic,))
    for pos, (step, ts, approved, evidence) in enumerate(rows, 1):
        c.execute("INSERT INTO step (task_id, kind, path, pos, state, evidence, approved_by, updated) "
                  "VALUES (?, 'build', ?, ?, 'ok', ?, ?, ?)", (topic, step, pos, evidence, approved, ts))
    staffdb.log(c, topic, 'migrate', 'import', path)
    return len(rows)


def main(argv):
    if argv[:1] in (['-h'], ['--help']):
        print(USAGE)
        return 0
    name = 'staff-todo'
    args = list(argv)
    if '--list' in args:
        i = args.index('--list')
        if i + 1 >= len(args):
            sys.stderr.write(USAGE + '\n')
            return 2
        name = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1 or not os.path.isdir(args[0]):
        sys.stderr.write(USAGE + '\n')
        return 2
    root = os.path.abspath(args[0])
    folder = os.path.join(root, name + '.d')
    counts = {'todo_imported': 0, 'todo_skipped': 0, 'todo_steps': 0,
              'flow_imported': 0, 'flow_skipped': 0, 'flow_steps': 0}
    try:
        for task, d in todo_tasks(folder):
            ok = staffdb.run(import_todo, task, d, d)
            counts['todo_imported' if ok else 'todo_skipped'] += 1
            if ok:
                counts['todo_steps'] += len(lines_of(os.path.join(d, 'steps')))
        for topic, path in workflow_files(root):
            n = staffdb.run(import_workflow, topic, path)
            counts['flow_imported' if n else 'flow_skipped'] += 1
            counts['flow_steps'] += n
    except (staffdb.Refuse, OSError, staffdb.sqlite3.Error) as e:
        sys.stderr.write('migrate: %s\n' % e)
        return 1
    print('todo tasks: imported %d, skipped %d, steps %d' % (
        counts['todo_imported'], counts['todo_skipped'], counts['todo_steps']))
    print('workflows: imported %d, skipped %d, steps %d' % (
        counts['flow_imported'], counts['flow_skipped'], counts['flow_steps']))
    print('store: %s' % staffdb.db_path())
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
