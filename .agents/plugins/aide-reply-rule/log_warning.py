#!/usr/bin/env python3
"""Write one reply_rule row to job_history. The text comes from stdin.

The optional first argument is the level: warning (default) or error.
The DB is chosen by AIDE_STATE_DIR (staffdb_v2.db_path), so tests use a temporary folder.
Exit: 0 written, 1 failed.
"""
import os
import sys

# staffdb_v2.py sits in the staffdb skill, found from this file's place in the repo.
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'skills', 'aide-core-skill-staffdb', 'scripts'))

import staffdb_v2  # noqa: E402


def main():
    # Read the level and the text, then log them with no job id.
    level = sys.argv[1] if len(sys.argv) > 1 else 'warning'
    text = sys.stdin.read()
    try:
        with staffdb_v2.transaction() as c:
            staffdb_v2.log(c, None, 'reply-rule', 'reply_rule', text, level)
    except Exception as e:  # report the failure on stderr and exit 1; the plugin reads the exit code
        sys.stderr.write('log_warning: %s\n' % e)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
