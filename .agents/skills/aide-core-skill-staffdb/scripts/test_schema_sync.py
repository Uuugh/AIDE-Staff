#!/usr/bin/env python3
"""The reference schema-v2.sql must list the exact same tables and columns as the live code
in staffdb_v2.py. A gap here (found by independent review, 2026-12-22) means the doc silently
drifts from what actually runs. Run: python3 -I test_schema_sync.py"""
import os
import re
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staffdb_v2 as staffdb

DOC = os.path.join(HERE, '..', 'references', 'schema-v2.sql')


def code_columns():
    c = sqlite3.connect(':memory:')
    for sql in staffdb.SCHEMA:
        c.execute(sql)
    out = {}
    for name, kind in c.execute("SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'"):
        out[name] = None if kind == 'view' else [r[1] for r in c.execute('PRAGMA table_info(%s)' % name)]
    return out


def doc_columns():
    text = open(DOC, encoding='utf-8').read()
    text = re.sub(r'--[^\n]*', '', text)   # strip line comments before parsing
    out = {}
    for m in re.finditer(r'CREATE (TABLE|VIEW) (\w+)\s*(\(|AS\b)', text):
        kind, name = m.group(1), m.group(2)
        if kind == 'VIEW':
            out[name] = None
            continue
        depth, i = 1, m.end()
        while depth and i < len(text):
            depth += {'(': 1, ')': -1}.get(text[i], 0)
            i += 1
        body = text[m.end():i - 1]
        cols = []
        for part in re.split(r',(?![^(]*\))', body):
            part = part.strip()
            if not part or part.upper().startswith(('CHECK', 'PRIMARY KEY', 'FOREIGN KEY')):
                continue
            cols.append(part.split()[0])
        out[name] = cols
    return out


def main():
    code, doc = code_columns(), doc_columns()
    problems = []
    for name in sorted(set(code) | set(doc)):
        if name not in code:
            problems.append('%s is in the doc but not in the code' % name)
        elif name not in doc:
            problems.append('%s is in the code but not in the doc' % name)
        elif code[name] != doc[name]:
            problems.append('%s columns differ: code=%s doc=%s' % (name, code[name], doc[name]))
    if problems:
        print('FAILED: schema-v2.sql has drifted from staffdb_v2.py')
        for p in problems:
            print(' -', p)
        return 1
    print('passed: %d tables/views match the doc exactly' % len(code))
    return 0


if __name__ == '__main__':
    sys.exit(main())
