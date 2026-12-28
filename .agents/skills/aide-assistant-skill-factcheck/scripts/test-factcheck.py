#!/usr/bin/env python3
"""Tests for factcheck script covering all enhanced rules with relative paths."""
import subprocess
import os

SCRIPT = os.path.join(os.path.dirname(__file__), "factcheck.py")

# Run factcheck.py on the given text as standard input and return its exit code and printed output.
def run_check(text):
    res = subprocess.run(["python3", SCRIPT], input=text, capture_output=True, text=True)
    return res.returncode, res.stdout.strip()

# Run the ten factcheck cases, each with its expected exit code; an assert fails the run on a mismatch.
def test_cases():
    # 1. Unverified row passes
    code, out = run_check("This claim is unverified and pending review.\n")
    assert code == 0, f"Case 1 failed: {out}"

    # 2. Verified row without strict check fails
    code, out = run_check("This claim is Verified.\n")
    assert code == 1, f"Case 2 failed: {out}"

    # 3. Verified row with fake/slack check fails ('Verified source: made up')
    code, out = run_check("Verified source: made up\n")
    assert code == 1, f"Case 3 failed: {out}"

    # 4. Verified row with backtick command passes
    code, out = run_check("This is Verified by `pytest`.\n")
    assert code == 0, f"Case 4 failed: {out}"

    # 5. Verified row with file path extension passes
    code, out = run_check("This is Verified in scripts/factcheck.py.\n")
    assert code == 0, f"Case 5 failed: {out}"

    # 6. Future action promise 'I'll run the tests now' fails
    code, out = run_check("I'll run the tests now.\n")
    assert code == 1, f"Case 6 failed: {out}"

    # 7. Future action promise with Next step passes
    code, out = run_check("Next step: I'll run the tests now.\n")
    assert code == 0, f"Case 7 failed: {out}"

    # 8. Two tables in reply fails (exactly one table rule)
    two_tables = "| Header 1 |\n|---|\n| 9ab | cell |\n\n| Header 2 |\n|---|\n| 9cd | cell |\n"
    code, out = run_check(two_tables)
    assert code == 1, f"Case 8 failed: {out}"

    # 9. Job mention without 'Agent Title' format fails
    bad_job_table = "| Col |\n|---|\n| 9ab | Fixed Job 12 without title |\n"
    code, out = run_check(bad_job_table)
    assert code == 1, f"Case 9 failed: {out}"

    # 10. Correct Job mention with 'Job N: Agent Title' passes
    good_job_table = "| Col |\n|---|\n| 9ab | Fixed Job 12: Factcheck Agent |\n"
    code, out = run_check(good_job_table)
    assert code == 0, f"Case 10 failed: {out}"

    print("All 10 test cases passed successfully.")

if __name__ == "__main__":
    test_cases()
