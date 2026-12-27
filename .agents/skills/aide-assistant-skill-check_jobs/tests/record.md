# Test record

| Test | Requirement |
|---|---|
| test_no_open_jobs | R187, R46 |
| test_running_job_over_30m | R187, R241 |
| test_judging_job_no_verdict | R187 |
| test_waiting_approval_gate | R187 |
| test_idle_worker_with_running_job | R187 |
| test_sixth_case_no_flags | R187 |
| test_session_match_exact_job_number | R187 |
| test_pick_step_prefers_approval | R187 |
| test_job_shows_approval_step_as_waiting_for | R187 |
| test_unknown_argument_refused | R186 |
| test_dry_run_opens_nothing | R186 |
| test_missing_staff_db_exit_1 | R186 |
| test_limit_is_one_constant | R241 |

Run: `python3 -I -m unittest discover -s tests` (13 tests).
