#!/usr/bin/env python3
"""Factcheck draft assistant replies against files, command outputs, and format rules."""
import sys
import os
import re

# Check a draft reply and return a list of problems: more than one table, bad table layout,
# a "Verified" claim with no named check, or a future-action promise not marked "Next step".
def check_draft_content(content):
    problems = []
    lines = content.splitlines()
    
    # 1. Exactly one table per reply check
    table_blocks = []
    current_table = []
    in_table = False
    
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("|") and stripped.endswith("|"):
            if not in_table:
                in_table = True
                current_table = []
            current_table.append(stripped)
        else:
            if in_table:
                table_blocks.append(current_table)
                in_table = False
                current_table = []
    if in_table:
        table_blocks.append(current_table)
        
    if len(table_blocks) > 1:
        problems.append(f"Reply format violation: contains {len(table_blocks)} tables (maximum allowed is exactly one table per reply).")
    
    # Track table validation if table exists
    for t_idx, table_lines in enumerate(table_blocks):
        validate_table_structure(table_lines, problems)

    for i, line in enumerate(lines, 1):
        # 5. Tightened 'Verified' check (word alone, not 'unverified')
        if re.search(r'\bverified\b', line, re.IGNORECASE) and not re.search(r'\bunverified\b', line, re.IGNORECASE):
            # Must have a strict named check: backtick command (`...`), file path with slash or extension (`/`, `.py`, `.md`, `.txt`, `.tsv`), Job N number (`Job \d+`), or query word followed by name
            has_strict_check = (
                re.search(r'`[^`]+`', line) or
                re.search(r'\b[\w\-_./]+\.[a-zA-Z0-9]+\b', line) or
                re.search(r'/[^\s]+', line) or
                re.search(r'\bJob\s+\d+\b', line, re.IGNORECASE) or
                re.search(r'\b(file|command|source|db|query|script|sh|python|git):\s*\S+', line, re.IGNORECASE)
            )
            # Exclude false positives like "Verified source: made up" or "Verified, I checked the job" without specific ref
            if not has_strict_check or re.search(r'verified\s*(?:source|job)?:\s*(?:made up|fake|none)', line, re.IGNORECASE):
                problems.append(f"Line {i}: marked Verified without a strict named check (backtick, path with slash/ext, Job N, or query): '{line}'")

        # 4. Future action promise check (covers "I'll", "I will", "will run", etc. without "Next step")
        future_action_patterns = [r"\bi'll\b", r"\bi will\b", r"\bwill run\b", r"\bgoing to execute\b", r"\bi am going to\b", r"\bnext step i\b"]
        if any(re.search(pat, line, re.IGNORECASE) for pat in future_action_patterns):
            if "next step" not in line.lower():
                problems.append(f"Line {i}: promises a future action without 'Next step' marking: '{line}'")

    return problems

# Check one table: it needs a header and separator, cells of 20 words or fewer, a number-plus-letter
# first cell on the title row, blank first cells on fact rows, and "Job N: Agent Title" for job mentions.
# Problems are appended to the problems list.
def validate_table_structure(table_lines, problems):
    if len(table_lines) < 2:
        problems.append("Table must have header and separator rows.")
        return
    
    data_row_count = 0
    for idx, row in enumerate(table_lines, 1):
        if "---" in row:
            continue
        cells = [c.strip() for c in row.split("|")[1:-1]]
        if not cells:
            continue
            
        # Check if header row
        if idx == 1 or ("Header" in cells[0] or "Col" in cells[0] or "Title" in cells[0]):
            continue
            
        data_row_count += 1
        # 20 words or fewer per cell check
        for c_idx, cell in enumerate(cells):
            words = cell.split()
            if len(words) > 20:
                problems.append(f"Table cell ({idx}, {c_idx+1}) exceeds 20 words ({len(words)} words): '{cell}'")
                
        col1 = cells[0] if cells else ""
        if data_row_count == 1: 
            # Title row: column 1 must have number + letter (e.g. 9ab or 11p)
            if not re.search(r'^\d+[a-zA-Z]+$', col1):
                problems.append(f"Table title row column 1 must have a number plus a letter (e.g., 9ab or 11p), found: '{col1}'")
        else:
            # Fact rows: column 1 must be blank
            if col1 != "":
                problems.append(f"Table fact row column 1 must be blank, found: '{col1}'")

        # 1. Strict 'Job N: Agent Title' format check
        for cell in cells:
            job_mentions = re.findall(r'\b(?:job\s*#?\d+|#\d+)\b', cell, re.IGNORECASE)
            for jm in job_mentions:
                if not re.search(r'Job\s+\d+:\s+[A-Z]\w+', cell):
                    problems.append(f"Table cell mentions job without required 'Job N: Agent Title' format: '{cell}'")

# Read the draft from the file named in the first argument, or from standard input if none,
# print each problem, and exit 1 when there are problems or 0 when there are none.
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
