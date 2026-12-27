#!/bin/sh
# test-run-job.sh - runs the tests of run_job.py (bad input, gates, races, usage ladder).
# The tests are Python, in test-run-job.py, beside this file. Exit: 0 all passed, 1 a test failed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
exec python3 -I "$here/test-run-job.py"
