"""Markdown work of todo.sh. Usage: todo.py COMMAND LIST_MD STATE_DIR [ARGS]. Run it with python3 -I."""
import datetime, glob, os, re, signal, subprocess, sys

# -I drops the script folder from the path, so the store module is found by hand.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import staffdb

WS = os.path.abspath(__file__).rsplit('/.agents/', 1)[0]
ITEM = re.compile(r'^- \[( |x)\] (\d+)([a-z]?) (▶ )?(.*)$')
GENERATED = ('## Agents and skills', '## Tracked tasks', '## Skill workflows')
# A list line: indent, checkbox, number, focus mark, text.
LINE = re.compile(r'^( *)- (\[[ x]\] )?(?:([AT]?\d+[a-z]?(?:\.\d+[a-z]?)*) )?(▶ )?(.*)$')
TASK = r' *- (?:\S+ )?Task \S+, '


def name_of(text):
    return re.sub(r' \(.*', '', text)


def number(lines):
    """Give every list line its full number. Items keep their id; the rest count by position."""
    out, stack, section, top = [], [], '', {}
    for l in lines:
        if l.startswith('## '):
            section, stack = l, []
        m = LINE.match(l)
        if not m:
            out.append(l)
            continue
        pad, box, old, mark, text = len(m[1]), m[2] or '', m[3], m[4] or '', m[5]
        while stack and stack[-1][0] >= pad:
            stack.pop()
        parent = stack[-1] if stack else None
        if parent is None:
            if section in GENERATED:
                p = 'T' if section == '## Tracked tasks' else 'A'
                top[p] = top.get(p, 0) + 1
                num = p + str(top[p])
            else:
                num = old
        elif parent[3]:
            num = parent[1] + '.' + (old[len(parent[1]) + 1:] if old and old.startswith(parent[1] + '.') else old or '')
        else:
            parent[2] += 1
            num = '%s.%d' % (parent[1], parent[2])
        if num is None:
            out.append(l)
            continue
        stack.append([pad, num, 0, text.startswith('Task ')])
        out.append('%s- %s%s %s%s' % (m[1], box, num, mark, text))
    return out


def numbered(lines, num):
    for i, l in enumerate(lines):
        m = LINE.match(l)
        if m and m[3] == num:
            return i, m
    return None


def header(lines, task):
    for l in lines:
        m = LINE.match(l)
        if m and m[5].startswith('Task %s, ' % task):
            return m[3]
    return None


def die(msg):
    sys.exit('todo: ' + msg)


def write(path, text):
    with open(path + '.new', 'w') as f:
        f.write(text)
    os.replace(path + '.new', path)


def clean(text):
    text = ' '.join(text.split())
    text = re.sub(r'^▶ *', '', text)
    if not text:
        sys.stderr.write('todo: empty text\n')
        sys.exit(2)
    return text


# ---- the list lives in list_item (staff.db); the markdown file is written from it ----

def rows_text(state, rows):
    """The list as markdown from the rows: the head (state/head.md), then one line per row.
    The indent comes from the id: 4 spaces per dot. Task blocks are not rows (see rows_of)."""
    body, section, prev = [], None, 0
    for rid, text, sec, done in rows:
        indent = 4 * rid.count('.')
        if sec != section:
            if body and body[-1] != '':
                body.append('')
            if sec:
                body.append('## ' + sec)
            section = sec
        elif body and body[-1] != '' and (indent == 0 or prev == 0):
            # A blank line around a top-level item: the generator replaces a workflow block only
            # when a blank line comes before it (the layout of the page).
            body.append('')
        body.append('%s- [%s] %s %s' % (' ' * indent, 'x' if done else ' ', rid, text))
        prev = indent
    head = head_text(state).rstrip('\n')
    return (head + '\n\n' if head else '') + '\n'.join(body) + '\n'


def head_text(state):
    path = state + '/head.md'
    return open(path).read() if os.path.isfile(path) else ''


def rows_of(lines):
    """(rows, skipped): the list_item rows of the list lines, and the checkbox lines of the task
    blocks that were skipped. A task block (Task line and what is nested under it) is made from the
    task store on every view, so it is not stored twice."""
    rows, skipped, section, i = [], 0, '', 0
    while i < len(lines):
        l = lines[i]
        if l.startswith('## '):
            section = l[3:].strip()
        elif re.match(TASK, l):
            end = block_end(lines, i)
            skipped += sum(1 for x in lines[i + 1:end] if re.match(r' *- \[[ x]\] ', x))
            i = end
            continue
        m = LINE.match(l)
        if m and m[2] and m[3]:
            rows.append((m[3], (m[4] or '') + m[5], section, m[2] == '[x] '))
        i += 1
    return rows, skipped


def view(state):
    """The list as the page shows it: the rows from list_item, with the task blocks of open tasks."""
    base = rows_text(state, staffdb.list_rows())
    return add_tasks(base, staffdb.read_tasks(), staffdb.stale_ids(), state)


def commit(md, state, text):
    """Store the rows of the list text in list_item, then write the text to the list file.
    The file is an output: the next view comes from list_item."""
    staffdb.list_save(rows_of(text.rstrip('\n').split('\n'))[0])
    write(md, text)


def import_list(md, state):
    """One-time import: the rows of the list file go into list_item; its head goes to head.md
    (only when there is none). Then the file is written from the store."""
    lines = open(md).read().rstrip('\n').split('\n')
    first = next((i for i, l in enumerate(lines) if l.startswith('## ')), len(lines))
    head = '\n'.join(lines[:first]).rstrip('\n')
    if head and not os.path.isfile(state + '/head.md'):
        write(state + '/head.md', head + '\n')
    rows, skipped = rows_of(lines)
    boxes = sum(1 for l in lines if re.match(r' *- \[[ x]\] ', l))
    for msg in staffdb.list_save(rows):
        print(msg)
    commit(md, state, view(state))
    print('checkbox lines %d: rows %d, task-block lines %d (made from the task store)'
          % (boxes, len(rows), skipped))


def items(lines):
    """(line index, match, section) of each user item; generated sections hold none."""
    section = ''
    for i, l in enumerate(lines):
        if l.startswith('## '):
            section = l
        m = ITEM.match(l)
        if m and section not in GENERATED:
            yield i, m, section[3:]


def block_end(lines, at):
    """Index after the last line nested under lines[at]."""
    indent = lambda s: len(s) - len(s.lstrip(' '))
    end = k = at + 1
    while k < len(lines):
        if lines[k].strip():
            if indent(lines[k]) <= indent(lines[at]):
                break
            end = k + 1
        k += 1
    return end


def find(lines, num):
    for i, m, _ in items(lines):
        if m[2] + m[3] == num:
            return i, m
    die('no item ' + num)


def line(done, num, focus, text):
    return '- [%s] %s %s%s' % ('x' if done else ' ', num, '▶ ' if focus else '', text)


def read_focus(state):
    path = state + '/focus'
    return [l.split('\t') for l in open(path).read().splitlines()] if os.path.isfile(path) else []


def current_step(lines, at, m, tasks):
    num = m[2] + m[3]
    for task, agent, steps, st, _ in tasks:
        if task.split('.')[0] == num or m[5].split()[0] == agent:
            for sid, title in steps:
                if st.get(sid) != 'ok':
                    wait = ' (waiting for ok)' if st.get(sid) == 'waiting' else ''
                    h = header(lines, task)
                    return 'task %s step %s %s%s' % (task, h + '.' + sid if h else sid, title, wait)
    # No open tracked step: the first open leaf of the nested block.
    block = lines[at + 1:block_end(lines, at)]
    name = ''
    for k, l in enumerate(block):
        n = LINE.match(l)
        if not n or not n[2]:
            continue
        if n[5].startswith('aide-'):
            name = n[5]
        nxt = block[k + 1] if k + 1 < len(block) else ''
        leaf = len(nxt) - len(nxt.lstrip()) <= len(n[1]) or not nxt.strip()
        if n[2] == '[ ] ' and leaf:
            return '%s %s%s' % (n[3], name + ': ' if name else '', n[5])
    return ''


def show(m, extra=''):
    return '%s%s [%s] %s%s%s' % (m[2], m[3], m[1], m[4] or '', m[5], extra)


def tree(lines, args):
    """list [-L DEPTH] [ID] [--open]: indent levels, as in the tree command."""
    opened, depth, root = '--open' in args, None, None
    rest = [a for a in args if a != '--open']
    while rest:
        a = rest.pop(0)
        if a == '-L':
            if not rest or not re.match(r'[1-9]\d*$', rest[0]):
                die('-L needs a depth of 1 or more')
            depth = int(rest.pop(0))
        elif a.startswith('-') or root:
            die('list takes [-L DEPTH] [ID] [--open]')
        else:
            root = a
    full, base = number(lines), 0
    if root:
        hit = numbered(full, root) or die('no line ' + root)
        full = full[hit[0]:block_end(full, hit[0])]
    else:
        depth, base = depth or 1, 1
    section, head, stack = '', '', []
    for l in full:
        if l.startswith('## '):
            section, head, stack = l, l, []
        m = LINE.match(l)
        if not m or (not root and section in GENERATED):
            continue
        while stack and stack[-1] >= len(m[1]):
            stack.pop()
        stack.append(len(m[1]))
        if depth and len(stack) - 1 + base > depth:
            continue
        if opened and m[2] == '[x] ':
            continue
        if head:
            print(head)
            head = ''
        print(l.replace('- ', '', 1))


def done_item(lines, num):
    i, m = find(lines, num)
    if m[1] != 'x':
        die('item %s is not done; ack takes done items only' % num)
    return i, m


def drop(lines, state, num):
    """Delete an item and its block; its id stays used."""
    i, m = find(lines, num)
    high = state + '/last-id'
    old = int(open(high).read()) if os.path.isfile(high) else 0
    write(high, '%d\n' % max([old] + [int(x[2]) for _, x, _ in items(lines)]))
    del lines[i:block_end(lines, i)]


def generate(s):
    """What update.sh did: rebuild the workflow blocks and the Agents and skills section."""
    W = WS + '/.agents/skills/aide-manager-skill/scripts/workflow.sh'
    AG, SK = WS + '/.agents/agents', WS + '/.agents/skills'
    names = {'1': 'Requirements', '2': 'Research', '3': 'Compare', '4': 'Merge', '5': 'Test'}
    cache = {}

    def status(topic):
        if topic not in cache:
            r = subprocess.run(['sh', W, 'status', topic], capture_output=True, text=True, cwd=WS)
            cache[topic] = re.findall(r'^\[(x| )\] (\d)\.(\d) (.*?)(?: \(approved\))?$', r.stdout, re.M)
        return cache[topic]

    template = [(' ', a, b, t) for _, a, b, t in status('core-lint')]
    if len(template) <= 15:
        die('no workflow steps from workflow.sh')

    # The workflow run that built each component. No entry: no run, so nothing is ticked.
    def topic_of(name):
        if name == 'aide-core-skill-lint':
            return 'core-lint'
        if name == 'aide-manager' or name.startswith('aide-manager-skill'):
            return 'manager-align'
        if name.startswith('aide-reviewer'):
            return 'reviewer'
        return None

    def phases(st, depth):
        pad, out = '    ' * depth, []
        for ph, title in names.items():
            g = [x for x in st if x[1] == ph]
            out.append('%s- [%s] %s %s' % (pad, 'x' if all(x[0] == 'x' for x in g) else ' ', ph, title))
            out += ['%s    - [%s] %s.%s %s' % ((pad,) + x) for x in g]
        return out

    def component(name, depth, mark='', note=''):
        t = topic_of(name)
        st = (status(t) if t else []) or template
        done = 'x' if all(x[0] == 'x' for x in st) else ' '
        return ['%s- [%s] %s%s%s' % ('    ' * depth, done, mark, name, note)] + phases(st, depth + 1)

    s = re.sub(r'(?ms)^## (Skill workflows|Agents and skills)\n.*\Z', '', s).rstrip('\n') + '\n'

    def put(num, new):
        nonlocal s
        block = '\n\n' + '\n'.join(new) + '\n'
        # A removed item gets no block.
        s = re.sub(r'(?m)^(- \[.\] %s [^\n]*\n)(?:\n(?:    [^\n]*\n)+)?' % num,
                   lambda m: m[1].rstrip('\n') + block, s, count=1)

    put('1', phases(status('core-lint'), 1))
    put('7', phases(status('litmus-build') or template, 1))
    skills = sorted(os.path.basename(os.path.dirname(f)) for f in glob.glob(SK + '/aide-*/SKILL.md'))
    manager = ['aide-manager-skill', 'aide-manager-skill-build', 'aide-manager-skill-build-skill',
               'aide-manager-skill-build-agent', 'aide-manager-skill-build-template']
    new = component('aide-manager', 1, note=' (agent)')
    for k in manager:
        new += component(k, 1, mark='' if k == 'aide-manager-skill' else '▶ ')
    put('5', new)
    note = '' if os.path.exists(SK + '/aide-reviewer-skill/SKILL.md') else ' (not built yet; on hold)'
    put('6', component('aide-reviewer', 1, note=' (agent)' + note) + component('aide-reviewer-skill', 1, note=note))

    # The order of the items is the priority: only the spacing is evened out.
    def space(sec):
        parts = re.split(r'(?m)^(?=- \[.\] \d)', sec)
        head, its = parts[0], [x.rstrip('\n') for x in parts[1:]]
        if not its:
            return sec

        return head + '\n'.join(x + ('\n' if '\n' in x else '') for x in its) + '\n\n'
    s = ''.join(space(x) for x in re.split(r'(?m)^(?=## )', s)).rstrip('\n') + '\n'

    sec = ['## Agents and skills', '', 'The manager and the reviewer are under items 5 and 6.', '']
    rest = [k for k in skills if k not in manager and k != 'aide-reviewer-skill']
    for a in ('aide-assistant', 'aide-researcher', 'aide-help'):
        has = os.path.exists(os.path.join(AG, a + '.md'))
        sec += component(a, 0, note=' (agent)' if has else ' (agent; no agent file yet)')
        for k in [k for k in rest if k == a or k.startswith(a + '-skill')]:
            rest.remove(k)
            sec += component(k, 1)
    sec.append('- shared skills')
    for k in rest:
        sec += component(k, 1)
    return s + '\n' + '\n'.join(sec) + '\n'


def place(lines, task, agent, state):
    """The line a task belongs to: its number and name, else its name, else the agent name."""
    target = staffdb.target_of(task)
    hit = numbered(lines, task)
    if hit and (not target or name_of(hit[1][5]) == target):
        return hit[0]
    top = task.split('.')[0] + '.'
    for name, prefix in ((target, top), (target, ''), (agent, '')):
        for i, l in enumerate(lines):
            m = LINE.match(l)
            if name and m and m[3] and m[3].startswith(prefix) and name_of(m[5]) == name:
                return i
    return None


def add_tasks(text, tasks, stale, state):
    """Append each task block under its line; only earlier task blocks are removed."""
    lines = text.rstrip('\n').split('\n')
    i = 0
    while i < len(lines):
        if re.match(TASK, lines[i]):
            del lines[i:block_end(lines, i)]
        else:
            i += 1
    text = '\n'.join(lines) + '\n'
    text = re.sub(r'(?ms)^## Tracked tasks\n.*?(?=^## |\Z)', '', text).rstrip('\n')
    lines, extra, found = number(text.split('\n')), [], {}
    for task, agent, steps, st, notes in tasks:
        block = ['- Task %s, %s%s' % (task, agent, ' (STALE: workflow file changed)' if task in stale else '')]
        for sid, title in steps:
            v = st.get(sid, 'open')
            note = {'waiting': ' (waiting for ok)', 'rejected': ' (rejected)'}.get(v, '')
            if v in ('ok', 'waiting') and notes.get(sid):
                note += ' - ' + notes[sid]
            block.append('    - [%s] %s %s%s' % ('x' if v == 'ok' else ' ', sid, title, note))
        at = place(lines, task, agent, state)
        if at is None:
            extra += block
        else:
            found.setdefault(at, []).extend(block)
    for at in sorted(found, reverse=True):
        pad = ' ' * (len(lines[at]) - len(lines[at].lstrip(' ')) + 4)
        end = block_end(lines, at)
        lines[end:end] = ([] if end > at + 1 else ['']) + [pad + b for b in found[at]]
    if extra:
        lines += ['', '## Tracked tasks', ''] + extra
    return '\n'.join(number(lines)) + '\n'


def main():
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    cmd, md, state, *args = sys.argv[1:]
    if cmd == 'import-list':
        return import_list(md, state)
    lines = view(state).rstrip('\n').split('\n')
    save = lambda: commit(md, state, '\n'.join(lines) + '\n')
    if cmd == 'render':
        base = rows_text(state, staffdb.list_rows())
        out = add_tasks(generate(base), staffdb.read_tasks(), args, state).rstrip('\n').split('\n')
        for num, name in read_focus(state):
            hit = numbered(out, num)
            if hit and name_of(hit[1][5]) == name and not hit[1][4]:
                out[hit[0]] = out[hit[0]].replace(' %s ' % num, ' %s ▶ ' % num, 1)
        commit(md, state, '\n'.join(out) + '\n')
    elif cmd == 'target':
        hit = numbered(number(lines), args[0])
        print(name_of(hit[1][5]) if hit else '')
    elif cmd == 'resolve':
        task, step = args[0], args[1] if len(args) > 1 else ''
        full = number(lines)
        hit = numbered(full, task)
        if not staffdb.task_exists(task) and hit and hit[1][5].startswith('Task '):
            task = hit[1][5].split()[1].rstrip(',')
        h = header(full, task)
        ids = staffdb.step_ids(task)
        if h and step not in ids and step.startswith(h + '.'):
            step = step[len(h) + 1:]
        print(task, step)
    elif cmd == 'list':
        tree(lines, args)
    elif cmd == 'next':
        lines = number(lines)
        all_items = list(items(lines))
        focused = lambda i: any((LINE.match(l) or [''] * 6)[4] for l in lines[i:block_end(lines, i)])
        if args:
            todo = [x for x in all_items if x[1][1] == ' ']
            chosen = sorted(todo, key=lambda x: not focused(x[0]))[:int(args[0])]
        else:
            chosen = [x for x in all_items if x[1][4]] or [x for x in all_items if x[1][1] == ' '][:1]
        for i, m, _ in chosen:
            step = current_step(lines, i, m, staffdb.read_tasks())
            print(show(m, '\n    next step: ' + step if step else ''))
    elif cmd == 'ackshow':
        i, m = done_item(lines, args[0])
        print('# To-do item %s\n\nAcknowledged: %s\nSection: %s\n' % (
            args[0], datetime.date.today(), next(x[2] for x in items(lines) if x[0] == i)))
        print('\n'.join(lines[i:block_end(lines, i)]))
    elif cmd == 'drop':
        done_item(lines, args[0])
        drop(lines, state, args[0])
        save()
        kept = ''.join('%s\t%s\n' % (n, name) for n, name in read_focus(state)
                       if n.split('.')[0] != args[0])
        write(state + '/focus', kept)
    elif cmd == 'add':
        text, section = clean(args[0]), args[1]
        head = '## ' + section
        if head in GENERATED:
            die('section %s is generated' % section)
        high = state + '/last-id'
        used = [int(m[2]) for _, m, _ in items(lines)]
        if os.path.isfile(high):
            used.append(int(open(high).read()))
        num = max(used, default=0) + 1
        if head not in lines:
            at = next((i for i, l in enumerate(lines) if l in GENERATED), len(lines))
            lines[at:at] = [head, '', '']
        at = lines.index(head)
        end = next((i for i in range(at + 1, len(lines)) if lines[i].startswith('## ')), len(lines))
        last = end
        while not lines[last - 1].strip():
            last -= 1
        gap = [''] if last - 1 == at else []
        lines[last:last] = gap + [line(False, num, False, text)]
        save()
        write(high, '%d\n' % num)
        print('added %d' % num)
    elif cmd in ('done', 'reopen', 'edit'):
        if '.' in args[0] or args[0][:1] in ('A', 'T'):
            die('%s is a generated line: its tick comes from the workflow (use report and ok)' % args[0])
        i, m = find(lines, args[0])
        done = m[1] == 'x' if cmd == 'edit' else cmd == 'done'
        lines[i] = line(done, m[2] + m[3], m[4], clean(args[1]) if cmd == 'edit' else m[5])
        save()
        print(lines[i])
    elif cmd == 'focus':
        lines = number(lines)
        hits = [numbered(lines, n) or die('no line ' + n) for n in args]
        for num, _ in read_focus(state):
            hit = numbered(lines, num)
            if hit:
                lines[hit[0]] = lines[hit[0]].replace(' %s ▶ ' % num, ' %s ' % num, 1)
        for i, m, _ in list(items(lines)):
            lines[i] = line(m[1] == 'x', m[2] + m[3], False, m[5])
        saved = ''
        for n, (i, _) in zip(args, hits):
            m = LINE.match(lines[i])
            if not m[4]:
                lines[i] = lines[i].replace(' %s ' % n, ' %s ▶ ' % n, 1)
            if not ITEM.match(lines[i]):
                saved += '%s\t%s\n' % (n, name_of(m[5]))
        save()
        write(state + '/focus', saved)
        print('focus: ' + ' '.join(args))
    elif cmd == 'remove':
        i, m = find(lines, args[0])
        end = block_end(lines, i)
        with open(state + '/removed.log', 'a') as f:
            f.write('## %s removed %s: %s\n%s\n' % (args[0], datetime.date.today(), clean(args[1]),
                                                    '\n'.join(lines[i:end])))
        drop(lines, state, args[0])
        save()
        print('removed ' + args[0])


main()
