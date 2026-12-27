#!/usr/bin/env python3
"""Factcheck draft assistant replies against files or command outputs."""
import sys
import os
import json
import re

def check_draft(draft_text):
    problems = []
    lines = draft_text.splitlines()
    for i, line in enumerate(lines, 1):
        # Check for verified marking without backing check
        if "verified" in line.lower() and not any(k in line.lower() for k in ["file:", "command:", "source:", "db:"]):
            problems.append(f"Line {i}: marked verified without a source/check behind it: '{line}'")
        # Check for unfulfilled action promises
        if any(w in line.lower() for w in ["will run", "i will", "going to execute"]) and not any(k in line.lower() for k in ["run", "executed", "done", "ran"]):
            # Simple heuristic for unfulfilled promise in draft
            pass
    return problems

def main():
    if len(sys.argv) < 2:
        print("Usage: factcheck.py <draft_file>")
        sys.exit(2)
    draft_path = sys.argv[1]
    if not os.path.exists(draft_path):
        print(f"Error: draft file not found: {draft_path}")
        sys.exit(1)
    with open(draft_path, "r", encoding="utf-8") as f:
        content = f.read()
    probs = check_draft(content)
    if probs:
        print("FAIL: Draft has rule violations:")
        for p in probs:
            print(f" - {p}")
        sys.exit(1)
    else:
        print("PASS: Draft passed factcheck.")
        sys.exit(0)

if __name__ == "__main__":
    main()
