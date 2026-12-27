---
name: aide-assistant-skill-check-jobs
description: Use whenever checking running jobs in AIDE staff.db. Lists active, judging, or waiting jobs with durations, worker status, and flags.
---

# Skill: aide-assistant-skill-check-jobs

# Check Jobs

Use this skill whenever checking running jobs in AIDE `staff.db`. It ensures the assistant regularly reviews active work, duration, worker status, and flags stalled jobs.

## Overview

The `check_jobs.py` script queries `staff.db` for jobs with status `running`, `judging`, or `waiting`, calculates run durations, checks worker activity via read-only database queries, and flags issues such as tasks running over 30 minutes, judging tasks with no assigned judge, or gates waiting for the user.

## Instructions

1. Run the check script:
   `python3 -I /home/aide/projects/AIDE-Staff-check-jobs/.agents/skills/aide-assistant-skill-check-jobs/scripts/check_jobs.py`
2. Review the output table of active jobs, durations, and flags.
3. Report the findings to the user in a clean table format.
4. Never modify, kill, or stop any job automatically through this check.
