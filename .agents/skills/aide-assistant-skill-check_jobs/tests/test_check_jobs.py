#!/usr/bin/env python3
"""
Unit tests for check_jobs.py script using a scratch staff.db database.
Covers: running job >30m, idle worker with running job, judging job with no verdict,
waiting_approval step, and no open jobs.
"""

import unittest
import io
import contextlib
import sqlite3
import os
import tempfile
import sys
from datetime import datetime, timezone, timedelta

# Add script directory to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "../scripts")))
import check_jobs

class TestCheckJobs(unittest.TestCase):
    """Test suite for check_jobs script."""

    def setUp(self):
        """Create a temporary staff.db sqlite database for testing."""
        self.test_dir = tempfile.TemporaryDirectory()
        self.db_path = os.path.join(self.test_dir.name, "staff.db")
        self.conn = sqlite3.connect(self.db_path)
        self.conn.execute("""
            CREATE TABLE jobs (
                job_id INTEGER PRIMARY KEY,
                parent_job_id INTEGER,
                title TEXT,
                skill_name TEXT,
                git_commit_sha TEXT,
                type TEXT,
                difficulty INTEGER,
                agent TEXT,
                assignment TEXT,
                status TEXT,
                model TEXT,
                time_start TEXT,
                time_finished TEXT,
                updated TEXT,
                meta TEXT,
                review_model TEXT
            )
        """)
        self.conn.execute("""
            CREATE TABLE job_steps (
                step_id INTEGER PRIMARY KEY,
                job_id INTEGER,
                step_seq INTEGER,
                step TEXT,
                gate TEXT,
                status TEXT,
                redo_of_step_id INTEGER,
                model TEXT,
                session_id TEXT,
                prompt TEXT,
                output TEXT,
                evidence TEXT,
                reason TEXT,
                updated TEXT,
                meta TEXT,
                role TEXT
            )
        """)
        self.conn.execute("""
            CREATE TABLE job_validations (
                validation_id INTEGER PRIMARY KEY,
                job_id INTEGER,
                requirement TEXT,
                kind TEXT,
                status TEXT,
                evidence TEXT,
                updated TEXT,
                meta TEXT,
                requirement_id TEXT
            )
        """)
        self.conn.execute("""
            CREATE TABLE verdicts (
                verdict_id INTEGER PRIMARY KEY,
                validation_id INTEGER,
                judge TEXT,
                verdict TEXT,
                reason TEXT,
                at TEXT,
                judge_role TEXT
            )
        """)
        self.conn.commit()
        self.conn.close()

    def tearDown(self):
        """Clean up temporary directory."""
        self.test_dir.cleanup()

    def test_no_open_jobs(self):
        """Test query when there are no open jobs."""
        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path="/nonexistent")
        self.assertEqual(len(jobs), 0)

    def test_running_job_over_30m(self):
        """Test flagging a running job that started more than 30 minutes ago."""
        conn = sqlite3.connect(self.db_path)
        old_time = (datetime.now(timezone.utc) - timedelta(minutes=45)).isoformat()
        conn.execute("INSERT INTO jobs (job_id, title, agent, status, time_start) VALUES (1, 'Old Job', 'aide-manager', 'running', ?)", (old_time,))
        conn.commit()
        conn.close()

        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path="/nonexistent")
        self.assertEqual(len(jobs), 1)
        self.assertIn("RUNS_OVER_30M", jobs[0]["flags"])

    def test_judging_job_no_verdict(self):
        """Test flagging a judging job with no verdict."""
        conn = sqlite3.connect(self.db_path)
        conn.execute("INSERT INTO jobs (job_id, title, agent, status, time_start) VALUES (2, 'Judge Job', 'aide-reviewer', 'judging', '2026-12-27T18:00:00Z')")
        conn.execute("INSERT INTO job_validations (validation_id, job_id) VALUES (10, 2)")
        conn.commit()
        conn.close()

        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path="/nonexistent")
        self.assertEqual(len(jobs), 1)
        self.assertIn("JUDGING_NO_VERDICT", jobs[0]["flags"])

    def test_waiting_approval_gate(self):
        """Test flagging a waiting_approval step/job."""
        conn = sqlite3.connect(self.db_path)
        conn.execute("INSERT INTO jobs (job_id, title, agent, status, time_start) VALUES (3, 'Wait Job', 'aide-assistant', 'waiting_approval', '2026-12-27T18:00:00Z')")
        conn.execute("INSERT INTO job_steps (job_id, step_seq, step, status) VALUES (3, 1, 'Approve gate', 'waiting_approval')")
        conn.commit()
        conn.close()

        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path="/nonexistent")
        self.assertEqual(len(jobs), 1)
        self.assertIn("WAITING_APPROVAL_GATE", jobs[0]["flags"])

    def test_idle_worker_with_running_job(self):
        """Test flagging an idle worker while its job is running."""
        oc_dir = tempfile.TemporaryDirectory()
        oc_db_path = os.path.join(oc_dir.name, "opencode.db")
        oc_conn = sqlite3.connect(oc_db_path)
        oc_conn.execute("CREATE TABLE session_v2 (id TEXT, title TEXT, agent TEXT, time_busy INTEGER, time_idle INTEGER, idle_outcome TEXT, time_updated INTEGER)")
        oc_conn.execute("INSERT INTO session_v2 (id, title, agent, time_busy, time_idle, idle_outcome, time_updated) VALUES ('ses_1', 'Job 5: Running Task', 'build', 100000, 200000, 'interrupted', 300000)")
        oc_conn.commit()
        oc_conn.close()

        conn = sqlite3.connect(self.db_path)
        recent_time = datetime.now(timezone.utc).isoformat()
        conn.execute("INSERT INTO jobs (job_id, title, agent, status, time_start) VALUES (5, 'Running Task', 'aide-manager', 'running', ?)", (recent_time,))
        conn.commit()
        conn.close()

        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path=oc_db_path)
        self.assertEqual(len(jobs), 1)
        self.assertIn("WORKER_IDLE_WHILE_RUNNING", jobs[0]["flags"])
        oc_dir.cleanup()

    def test_sixth_case_no_flags(self):
        """Test a normal running job with no flags."""
        conn = sqlite3.connect(self.db_path)
        recent_time = datetime.now(timezone.utc).isoformat()
        conn.execute("INSERT INTO jobs (job_id, title, agent, status, time_start) VALUES (6, 'Normal Task', 'aide-manager', 'running', ?)", (recent_time,))
        conn.commit()
        conn.close()

        jobs = check_jobs.query_active_jobs(staff_db_path=self.db_path, opencode_db_path="/nonexistent")
        self.assertEqual(len(jobs), 1)
        self.assertEqual(jobs[0]["flags"], [])

    def test_session_match_exact_job_number(self):
        """Test that session 'Job 21' is not matched to job 214."""
        sessions = [{"title": "Job 21 other", "time_updated": 5}, {"title": "Job 214 on Sonnet", "time_updated": 1}]
        self.assertEqual(check_jobs.find_worker_session(sessions, 214, "x")["title"], "Job 214 on Sonnet")
        self.assertIsNone(check_jobs.find_worker_session(sessions, 2, "x"))

    def test_unknown_argument_refused(self):
        """Test that an unknown argument exits with code 2."""
        with self.assertRaises(SystemExit) as cm:
            with contextlib.redirect_stderr(io.StringIO()):
                check_jobs.main(["--bogus"])
        self.assertEqual(cm.exception.code, 2)

if __name__ == '__main__':
    unittest.main()
