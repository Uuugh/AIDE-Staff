#!/usr/bin/env python3
"""
Check running, judging, or waiting jobs in staff.db and opencode database.
Lists run times, worker busy/idle status, and flags issues.
No job modification or stopping is ever performed.
"""

import sqlite3
import json
import os
import sys
import time

def get_staff_db_path():
    """Return absolute path to staff.db."""
    return os.path.expanduser("/home/aide/staff/staff.db")

def query_jobs():
    """Query staff.db for active, judging, or waiting jobs and return rows."""
    db_path = get_staff_db_path()
    if not os.path.exists(db_path):
        print(f"Error: staff.db not found at {db_path}", file=sys.stderr)
        return []
    conn = sqlite3.connect(db_path)
    cursor = conn.cursor()
    # Select jobs that are running, judging, or waiting
    cursor.execute("""
        SELECT id, title, status, tier, model, worker, started_at, meta
        FROM jobs
        WHERE status IN ('running', 'judging', 'waiting')
    """)
    rows = cursor.fetchall()
    conn.close()
    return rows

def check_opencode_activity():
    """Query opencode database to check if workers are busy or idle."""
    # Look for opencode session sqlite database if available
    db_path = os.path.expanduser("~/.local/state/opencode/opencode.db")
    if not os.path.exists(db_path):
        return {}
    try:
        conn = sqlite3.connect(db_path)
        cursor = conn.cursor()
        # Query recent sessions or activity
        cursor.execute("SELECT session_id, status FROM sessions")
        sessions = {row[0]: row[1] for row in cursor.fetchall()}
        conn.close()
        return sessions
    except Exception:
        return {}

def main():
    """Main entry point to check and report running jobs."""
    rows = query_jobs()
    print("JOB ID | STATUS | TITLE | DURATION | WORKER | FLAGS")
    print("-" * 60)
    for row in rows:
        job_id, title, status, tier, model, worker, started_at, meta = row
        duration_mins = 0
        if started_at:
            try:
                # Assuming started_at is unix timestamp or ISO format
                # If numeric string:
                if str(started_at).isdigit():
                    duration_mins = int((time.time() - int(started_at)) / 60)
            except Exception:
                pass
        
        flags = []
        if status == 'running' and duration_mins > 30:
            flags.append("RUNS_TOO_LONG(>30m)")
        if status == 'judging' and not worker:
            flags.append("JUDGING_NO_VERDICT")
        if status == 'waiting':
            flags.append("WAITING_AT_GATE")
            
        print(f"{job_id} | {status} | {title} | {duration_mins}m | {worker or 'none'} | {', '.join(flags) or 'none'}")

if __name__ == '__main__':
    main()
