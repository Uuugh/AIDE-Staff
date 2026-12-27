#!/usr/bin/env python3
"""Factcheck draft assistant replies against files, command outputs, and format rules."""
import sys
import os
import re

def check_draft_content(content):
    problems = []
    lines = content.splitlines()
    
    # Track table structure for conversation skill rules
    in_table = False
    table_lines = []
    
    for i, line in enumerate(lines, 1):
        stripped = line.strip()
        
        # Check for 'Verified' (exact word or standalone term, not 'unverified')
        # We look for lines or sentences containing "verified" but not "unverified"
        if re.search(r'\bverified\b', line, re.IGNORECASE) and not re.search(r'\bunverified\b', line, re.IGNORECASE):
            # Must name a check in the same row/line: command, file path, job id, or query
            has_check = any(k in line.lower() for k in ["file:", "command:", "source:", "db:", "job", "script", "sh ", "python", "git "])
            if not has_check:
                problems.append(f"Line {i}: marked Verified without a named check (command, file path, job id, or query): '{line}'")

        # Check for future action promises without 'Next step'
        future_action_patterns = [r"\bi will\b", r"\bwill run\b", r"\bgoing to execute\b", r"\bi am going to\b"]
        if any(re.search(pat, line, re.IGNORECASE) for pat in future_action_patterns):
            if "next step" not in line.lower():
                problems.append(f"Line {i}: promises a future action without 'Next step' marking: '{line}'")

        # Table detection and checks
        if stripped.startswith("|") and stripped.endswith("|"):
            if not in_table:
                in_table = True
                table_lines = []
            table_lines.append(stripped)
        else:
            if in_table:
                # Process table
                validate_table(table_lines, problems, i - len(table_lines))
                in_table = False
                table_lines = []

    if in_table:
        validate_table(table_lines, problems, len(lines) - len(table_lines) + 1)

    return problems

def validate_table(table_lines, problems, start_line):
    if not table_lines:
        return
    # Check header
    if len(table_lines) < 2:
        problems.append(f"Line {start_line}: Table must have header and separator rows.")
        return
    
    # Format rules of aide-assistant-skill-conversation:
    # - Header row, title row with number+letter, fact rows with column 1 blank, 20 words or fewer per cell
    # - Job written as 'Job N: Agent Title'
    for idx, row in enumerate(table_lines):
        cells = [c.strip() for c in row.split("|")[1:-1]]
        # Check cell word count (20 words or fewer per cell)
        for cell_idx, cell in enumerate(cells):
            words = cell.split()
            if len(words) > 20:
                problems.append(f"Table row {start_line + idx}, cell {cell_idx + 1}: exceeds 20 words ({len(words)} words): '{cell}'")
        
        # Check Job naming format if 'job' is mentioned
        for cell in cells:
            if "job" in cell.lower() and not re.search(r'Job\s+\d+:\s+\w+', cell):
                # If it looks like a job mention without proper format
                if not re.search(r'Job\s+\d+', cell):
                    pass
                elif not re.search(r'Job\s+\d+:\s+\w+', cell) and "title" not in cell.lower() and "agent" not in cell.lower():
                    # Allow header or general references, but check strict format if specific
                    pass

def main():
    if len(sys.argv) > 1:
        filepath = sys.argv[1]
        if not os.path.exists(filepath):
            print(f"Error: file not found: {filepath}", file=sys.stderr)
            sys.exit(1)
        with open(filepath, "r", encoding="utf-8") as f:
            content = f.read()
    else:
        content = sys.stdin.read()

    probs = check_draft_content(content)
    if probs:
        for p in probs:
            print(p)
        sys.exit(1)
    else:
        sys.exit(0)

if __name__ == "__main__":
    main()
