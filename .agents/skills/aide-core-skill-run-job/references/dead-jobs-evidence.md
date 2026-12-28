# Dead jobs: evidence for void (read only, 2026-12-28)

Filed with the librarian: /home/aide/projects/deliverables/aide-manager/2026-12-28-create-void-dead-jobs-evidence.d/dead-jobs-evidence.md (task 2026-12-28-create-void-dead-jobs-evidence).

Nothing here was voided. Looked up with staff.db opened read-only and git. "On main" means `git merge-base --is-ancestor COMMIT main`.
`--replaced-by` is the job to pass; "none" means no other job did the work.

| Job | Status | Evidence another job or commit did the work | --replaced-by | Recommendation |
|---|---|---|---|---|
| 81 Move TSV files into staff.db | running (step 16 waiting_approval) | Not proven. Commit e0455d7 is only on branch task/tsv-to-staffdb, not on main. | none | Keep; user decides. |
| 89 Merge task and job tools | failed | Not proven under another job. Its own commit e4bd730 is on main, so the work is done, but under Job 89. | none | User decides: the work is on main, the status is only failed. |
| 90 Test and fix conversation skill | failed | Not proven under another job. Its own commit 89c2542 is on main. | none | Same as 89. |
| 104 Delete ste.md | failed | Not proven under another job. Its own commit 284cb27 is on main. | none | Same as 89. |
| 91 Lower sentence limit to 20 words | running (step 5 waiting) | Not proven. Commit 80d921c is only on origin/task/sentence-limit, not on main. | none | Keep; user decides. |
| 106 Clarify conversation numbers in rule 1 | running (step 8 waiting) | Not proven. Commit 45cf338 is only on origin/task/conversation-skill. Job 155 (closed) later changed the same rule, but it does not hold the same text. | none | Keep; user decides. |
| 111 Update assistant workflow | running (step 8 waiting_approval) | Its own commit d94b885 is on main, merged by 7511165 (Merge task/assistant-workflow-short). D153 names it. | none | Void. |
| 112 Add inward search step to researcher skill | running (step 8 waiting) | Job 115 (closed), commit 3bb5094 "Add inward search step to researcher skill", is on main; aide-researcher-skill/SKILL.md line 48 has the localsearch step. No commit carries "Job 112". | 115 | Void. |
| 113 Add sandbox model note | running (step 8 waiting) | Its own commit a898b57 is on main. D153 names it. | none | Void. |
| 127 Retire old usage tool | waiting (step 16 waiting) | Job 128 (closed) has the same title; its commits (d2c249b and others) are on main, merged by ec982c9 (Merge task/retire-old-usage). | 128 | Void. |
| 221 STOPPED by mistake: build of the analysis skill | running (step 21 waiting) | No commit. The user did not want it (assignment of this job). | none | Void, reason 'started by mistake, stopped, user did not want it'. |

Not touched: Job 213 is merged on main but shows failed; the user decides.
