#!/usr/bin/env python3
"""
Check running, judging, waiting, or waiting_approval jobs in staff.db and opencode database.
Lists open jobs with run time, worker busy/idle state, waiting details, and flags.
Never stops, kills, or modifies any job.
"""

import re
import sqlite3
import json
import os
import sys
import time
from datetime import datetime, timezone

# The one limit, in minutes, after which a running job is flagged.
RUN_LIMIT_MINUTES = 30

# The queries this script runs; --dry-run prints them.
STAFF_QUERIES = [
    "SELECT job_id, title, agent, status, time_start FROM jobs WHERE status IN ('running','judging','waiting','waiting_approval')",
    "SELECT job_id, step_seq, step, status FROM job_steps WHERE status IN ('running','waiting','waiting_approval')",
    "SELECT validation_id, job_id FROM job_validations",
    "SELECT validation_id FROM verdicts",
]
SESSION_QUERY = "SELECT id, title, agent, time_busy, time_idle, idle_outcome, time_updated FROM session_v2"

def pick_step(steps):
    """Return the step that matters: waiting_approval first, else running, else the first waiting; None if no steps."""
    for wanted in ("waiting_approval", "running", "waiting"):
        for st in steps:
            if st["status"] == wanted:
                return st
    return None

def get_staff_db_path():
    """Return the absolute path to staff.db respecting AIDE_STATE_DIR."""
    state_dir = os.environ.get("AIDE_STATE_DIR", os.path.expanduser("~/.local/state/aide"))
    return os.path.join(state_dir, "staff.db")

def get_opencode_db_path():
    """Return the absolute path to opencode.db session database."""
    return os.path.expanduser("~/.local/share/opencode/opencode.db")

def parse_time_to_secs(time_str):
    """Parse ISO time string or timestamp to seconds since epoch, or return 0."""
    if not time_str:
        return 0
    if str(time_str).isdigit():
        return int(time_str)
    try:
        # Try parsing ISO 8601 string
        dt = datetime.fromisoformat(str(time_str).replace("Z", "+00:00"))
        return int(dt.timestamp())
    except Exception:
        return 0

def fmt_ms(ms):
    """Format epoch milliseconds as a UTC HH:MM time."""
    return datetime.fromtimestamp(ms / 1000, timezone.utc).strftime("%H:%M UTC")

def find_worker_session(sessions, job_id, job_title):
    """Return the newest session whose title starts with 'Job N' not followed by a digit, or None."""
    pat = re.compile(rf"^Job {job_id}(?!\d)")
    best = None
    for s in sessions:
        if pat.match(s.get("title") or ""):
            if best is None or (s.get("time_updated") or 0) > (best.get("time_updated") or 0):
                best = s
    return best

def query_active_jobs(staff_db_path=None, opencode_db_path=None):
    """Query staff.db and opencode.db for open jobs and worker states, returning list of job info dicts."""
    if not staff_db_path:
        staff_db_path = get_staff_db_path()
    if not opencode_db_path:
        opencode_db_path = get_opencode_db_path()

    results = []
    if not os.path.exists(staff_db_path):
        raise RuntimeError(f"staff.db not found: {staff_db_path}")

    # Open staff.db read-only
    try:
        conn = sqlite3.connect(f"file:{staff_db_path}?mode=ro", uri=True)
        conn.row_factory = sqlite3.Row
        jobs = conn.execute("""
            SELECT job_id, title, agent, status, time_start 
            FROM jobs 
            WHERE status IN ('running', 'judging', 'waiting', 'waiting_approval')
        """).fetchall()
        
        # Fetch current active steps for waiting/running jobs
        steps = conn.execute("""
            SELECT job_id, step_seq, step, status 
            FROM job_steps 
            WHERE status IN ('running', 'waiting', 'waiting_approval')
        """).fetchall()
        steps_map = {}
        for s in steps:
            steps_map.setdefault(s["job_id"], []).append(dict(s))

        # Fetch validations and verdicts for judging checks
        validations_map = {}
        vals = conn.execute("SELECT validation_id, job_id FROM job_validations").fetchall()
        for v in vals:
            validations_map.setdefault(v["job_id"], []).append(v["validation_id"])

        verdicts_set = set()
        verts = conn.execute("SELECT validation_id FROM verdicts").fetchall()
        for vt in verts:
            verdicts_set.add(vt["validation_id"])

        conn.close()
    except Exception as e:
        raise RuntimeError(f"cannot read staff.db: {e}")

    # Open opencode.db read-only
    sessions = []
    if os.path.exists(opencode_db_path):
        try:
            oc_conn = sqlite3.connect(f"file:{opencode_db_path}?mode=ro", uri=True)
            oc_conn.row_factory = sqlite3.Row
            sessions = [dict(r) for r in oc_conn.execute(SESSION_QUERY).fetchall()]
            oc_conn.close()
        except Exception:
            pass

    now = int(time.time())

    for j in jobs:
        job_id = j["job_id"]
        title = j["title"]
        agent = j["agent"]
        status = j["status"]
        time_start = j["time_start"]

        start_secs = parse_time_to_secs(time_start)
        duration_mins = int((now - start_secs) / 60) if start_secs > 0 else 0

        # Match worker session
        sess = find_worker_session(sessions, job_id, title)
        worker_state = "unknown"
        worker_idle = False
        if sess:
            tb = sess.get("time_busy") or 0
            ti = sess.get("time_idle") or 0
            if ti and ti >= tb:
                worker_idle = True
                worker_state = f"idle since {fmt_ms(ti)}"
            elif tb:
                worker_state = f"busy since {fmt_ms(tb)}"

        # What it waits for (step & status)
        job_steps = steps_map.get(job_id, [])
        waiting_info = "none"
        if job_steps:
            # take the first active/waiting step
            active_step = pick_step(job_steps)
            waiting_info = f"step {active_step['step_seq']}: {active_step['step']} ({active_step['status']})"

        # Flags computation
        flags = []
        if status == 'running' and duration_mins > RUN_LIMIT_MINUTES:
            flags.append("RUNS_OVER_LIMIT")
        
        # worker idle while job runs
        if status == 'running' and worker_idle:
            flags.append("WORKER_IDLE_WHILE_RUNNING")

        # judging with no verdict (no verdicts for its validations)
        if status == 'judging':
            v_ids = validations_map.get(job_id, [])
            has_verdict = any(vid in verdicts_set for vid in v_ids)
            if not has_verdict:
                flags.append("JUDGING_NO_VERDICT")

        # step at waiting_approval (gate waits for assistant)
        if status == 'waiting_approval' or any(s['status'] == 'waiting_approval' for s in job_steps):
            flags.append("WAITING_APPROVAL_GATE")

        results.append({
            "job_id": job_id,
            "agent": agent,
            "title": title,
            "status": status,
            "duration_mins": duration_mins,
            "worker_state": worker_state,
            "waiting_info": waiting_info,
            "flags": flags
        })

    return results

def main(argv=None):
    """Main CLI entry point. Exit 0 ok, 1 problem reading a database, 2 usage error."""
    import argparse
    ap = argparse.ArgumentParser(description="List open jobs with run time, worker state and flags. Reads only; changes nothing.")
    ap.add_argument("--dry-run", action="store_true", help="print the two database paths and the queries, open nothing")
    args = ap.parse_args(argv)
    if args.dry_run:
        print(f"staff.db: {get_staff_db_path()} (read-only)")
        for q in STAFF_QUERIES:
            print(f"  {q}")
        print(f"opencode.db: {get_opencode_db_path()} (read-only)")
        print(f"  {SESSION_QUERY}")
        return 0
    try:
        jobs = query_active_jobs()
    except RuntimeError as e:
        print(f"check_jobs.py: {e}", file=sys.stderr)
        return 1
    if not jobs:
        print("No open jobs found.")
        return 0

    print("JOB ID | STATUS | TITLE | DURATION | WORKER STATE | WAITING FOR | FLAGS")
    print("-" * 90)
    for j in jobs:
        flags_str = ", ".join(j["flags"]) if j["flags"] else "none"
        print(f"Job {j['job_id']} | {j['status']} | {j['agent']}: {j['title']} | {j['duration_mins']}m | {j['worker_state']} | {j['waiting_info']} | {flags_str}")
    return 0

if __name__ == '__main__':
    sys.exit(main())
