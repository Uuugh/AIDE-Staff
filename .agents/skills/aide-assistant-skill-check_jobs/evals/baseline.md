# Baseline without the skill (R185)

Method: three fresh sessions, one per prompt of `evals.json`, started on 2026-12-27 about 23:30 UTC from the office folder `/home/aide/staff`, which holds no copy of the skill. Command: `opencode run --agent aide-assistant --title baseline-214-N "PROMPT"` (model haiku). Each answer was read in full. The sessions were then deleted with `opencode session delete`.

Session ids (deleted): ses_d4628ec1fffeYaVmli8H5aPDYj (prompt 1), ses_d4628ec2bffe6ubmbFox2q3XDd (prompt 2), ses_d4628ec16ffeECZwLl9o0tfev4 (prompt 3). An earlier try of prompt 1 (ses_d46291c6effekzBGeEc2Hc6pIx, deleted) was cut short and is not counted.

| Prompt | What the answer did | Met the prompt? |
|---|---|---|
| 1 Running too long or idle workers | Ran `run_job.py list` and `audit`, then read the database. Named stalled jobs 91, 106, 112, 113 with idle times, jobs at an approval gate, and 214 as long but active. | Yes, in substance |
| 2 What runs, what it waits for | Ran `list`, `audit` and read the database. Gave what each job waits for (gates, stalled steps, job 127 not started). It said 214, 218 and 220 started at 23:28, but 214 started at 19:44. | Mostly: one wrong fact |
| 3 Judging with no judge, approval gate | Found the six judging jobs and five approval gates. Said four judging jobs have no review step and two have a waiting one. It did not check verdicts, and a read-only helper run the same way earlier found no approval gate. | Partly: not repeatable |

Conclusion, honestly: without the skill the assistant reached the point of all three prompts, because `run_job.py list` and `audit` already show stalled jobs. The skill is not needed to answer once. It is needed for what the baseline lacked: each run used different ad hoc queries (the answers to prompt 3 disagreed between runs), one gave a wrong start time, and none gave run time, worker busy or idle, and the step waited at in one table. The skill's script gives that the same way every time, and the timer makes the assistant ask without being asked, which no prompt test can show.
