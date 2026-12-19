# Keep the working memory

The file is `aide-assistant-handoff.md`; `handoff.sh` finds its folder. Another agent uses `--agent aide-NAME` and gets `aide-NAME-handoff.md` in the same folder. Keep each file under 120 lines.

| When | Command |
|---|---|
| A fact is verified | `handoff.sh add "Verified facts" "TEXT (source)"` |
| A step is finished | `handoff.sh add Done "TEXT"` |
| The user decides | `decisions.sh add --title T --decision D --why W` (skill `aide-assistant-skill-decisions`) |
| A question is open | `handoff.sh add "Open questions" "TEXT"` |
| The plan changes | `handoff.sh set Next "TEXT"` |
| A fact has no source | `handoff.sh add Unverified "TEXT"` |
| The file is long | `handoff.sh check`, then remove old items by hand |

Enter each subject in the decisions log as one entry with its full context. Someone must be able to repeat the work from the entry alone. Give the steps in order, the commands, the paths, what was tested and what not to do. Never enter a summary. A summary loses the steps.

Update the file after each decision and each finished step. Tell the user when the file is saved.
