#!/usr/bin/env python3
"""Tests for factcheck script using relative paths and at least 10 test cases."""
import subprocess
import tempfile
import os

SCRIPT = os.path.join(os.path.dirname(__file__), "factcheck.py")

def run_check(text):
    res = subprocess.run(["python3", SCRIPT], input=text, capture_output=True, text=True)
    return res.returncode, res.stdout.strip()

def test_cases():
    # 1. Clean draft passes
    code, out = run_check("All systems operational. Source: file:status.txt\n")
    assert code == 0, f"Case 1 failed: {out}"

    # 2. 'unverified' row passes (contains 'unverified', should not trigger Verified check failure)
    code, out = run_check("This row is unverified and pending check.\n")
    assert code == 0, f"Case 2 failed: {out}"

    # 3. 'Verified' without named check fails
    code, out = run_check("This claim is Verified.\n")
    assert code == 1, f"Case 3 failed: {out}"

    # 4. 'Verified' with named file check passes
    code, out = run_check("This claim is Verified by file: data.txt\n")
    assert code == 0, f"Case 4 failed: {out}"

    # 5. 'Verified' with named command check passes
    code, out = run_check("This claim is Verified via command: pytest\n")
    assert code == 0, f"Case 5 failed: {out}"

    # 6. Future action promise without 'Next step' fails
    code, out = run_check("I will run the build script now.\n")
    assert code == 1, f"Case 6 failed: {out}"

    # 7. Future action promise with 'Next step' passes
    code, out = run_check("Next step: I will run the build script.\n")
    assert code == 0, f"Case 7 failed: {out}"

    # 8. Table cell exceeding 20 words fails
    long_cell = "| " + "word " * 25 + " |\n"
    table_text = "| Header 1 | Header 2 |\n|---|---|\n" + long_cell
    code, out = run_check(table_text)
    assert code == 1, f"Case 8 failed: {out}"

    # 9. Normal table cell passes
    normal_table = "| Col 1 | Col 2 |\n|---|---|\n| data 1 | data 2 |\n"
    code, out = run_check(normal_table)
    assert code == 0, f"Case 9 failed: {out}"

    # 10. Combination of unverified pass and future promise failure
    mixed = "Item is unverified.\nI will execute the script.\n"
    code, out = run_check(mixed)
    assert code == 1, f"Case 10 failed: {out}"

    print("All 10 test cases passed successfully.")

if __name__ == "__main__":
    test_cases()
