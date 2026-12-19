# Shared scripts

| Script | Use |
|---|---|
| `stamp.sh` | Prints the time marker after a pause of more than 2 minutes. |
| `handoff.sh` | Reads and updates the working memory. |
| `preflight.sh` | Shows which tools and paths exist. |
| `lint-all.sh` | In `aide-manager-skill-build-skill/scripts/`. Checks all `aide-*` skills, scripts, and agent stubs. |
| `report.sh` | Builds, fixes, and lints reports from templates. |
| `scaffold.sh` | In `aide-manager-skill-build/scripts/`. Creates an `aide-` skill or agent skeleton. |
| `stubs.sh` | In `aide-manager-skill-build-agent/scripts/`. Creates the tool stubs for an agent. It never overwrites a stub. |
| `ask.sh` | Builds the `question` tool input. Adds "(Recommended)" and the "Talk about it first" option. |
| `ledger.sh` | In `aide-researcher-skill/scripts/`. Records the sources of a research run. |
| `budget.sh` | In `aide-researcher-skill/scripts/`. Counts the calls of a research run. |
| `citecheck.sh` | In `aide-researcher-skill/scripts/`. Older citation check. `scribe.sh lint` replaces it. |
