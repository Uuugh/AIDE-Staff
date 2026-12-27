#!/usr/bin/env python3
"""Tests for factcheck script."""
import subprocess
import tempfile
import os

def test_pass():
    with tempfile.NamedTemporaryFile(mode="w", delete=False) as tf:
        tf.write("Here is the status. Source: file:foo.txt\n")
        name = tf.name
    try:
        res = subprocess.run(["python3", "/home/aide/projects/AIDE-Staff-factcheck/.agents/skills/aide-assistant-skill-factcheck/scripts/factcheck.py", name], capture_output=True, text=True)
        assert res.returncode == 0, f"Expected pass, got {res.returncode}: {res.stdout} {res.stderr}"
    finally:
        os.unlink(name)

def test_fail():
    with tempfile.NamedTemporaryFile(mode="w", delete=False) as tf:
        tf.write("This claim is verified.\n")
        name = tf.name
    try:
        res = subprocess.run(["python3", "/home/aide/projects/AIDE-Staff-factcheck/.agents/skills/aide-assistant-skill-factcheck/scripts/factcheck.py", name], capture_output=True, text=True)
        assert res.returncode != 0, f"Expected fail, got {res.returncode}"
    finally:
        os.unlink(name)

if __name__ == "__main__":
    test_pass()
    test_fail()
    print("All tests passed successfully.")
