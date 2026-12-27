
# Quota, model ladder and usage errors

For a job, `run_job.py dispatch` calls `scripts/usage.py pick`; the assistant does nothing (D151, R258).
The steps below, with `launch-check.sh`, `reading.sh` and `usage.sh`, are for a launch outside a job, by a person.
`usage.py pick` itself only refuses under 15% left.

Shared rules for choosing a model within quota limits and for reading usage. Keep it short and factual. Tool errors that are not about usage are in `aide-core/errors.md`.

## Pick a model

1. Read `usage-ladder.md` (editable; the user owns it).
2. Launch gate. For Claude, first run this snippet inside `execute`. It returns only the two windows, each with its "N% left" value (`left`) and its `resets` field as ISO text (`resets`, UTC):

   ```
   const s = String(await tools.quota_status({}));
   const row = (id) => {
     const l = s.split("\n").find(x => x.includes(id + ":"));
     return l ? { left: l.match(/(\d+(?:\.\d+)?)% left/)?.[1], resets: l.match(/resets (\S+)/)?.[1] } : null;
   };
   return { five_hour: row("anthropic.five_hour"), weekly: row("anthropic.weekly") };
   ```

   Take `left` and `resets` from both windows, then run
   `sh .agents/skills/aide-core-skill-usage/scripts/launch-check.sh claude L5 LW R5 RW [TASK]`
   (R5 = five_hour `resets`, RW = weekly `resets`). The output then also shows when each window resets.
   Without the reset times, the form `claude L5 LW [TASK]` still works.
   For Gemini run `sh .agents/skills/aide-core-skill-usage/scripts/launch-check.sh gemini MODEL` (no quota snippet).
   It prints ONE line with the verdict: allow, caution or ask. Launch only on allow or caution. On ask (exit 1), ask the user first.
   The quota reading is a hint, not a guarantee: a provider can show `ok` and still fail at run time.
3. Take the first ladder entry that is not marked unusable and that passes step 2. Launch the work on it.
4. If the run fails, look the error up in `usage-errors.md` (for tool errors, `aide-core/errors.md`). Mark the entry in `usage-ladder.md`
   (with the date and the error), and move to the next entry.
5. Look model IDs up with the `models` tool. Never guess an ID.
6. Use the `low` effort variant by default. Go higher only when the task needs it.
7. Tell the user, in one line, which model was used and why.

## Check usage

`quota_status` reports percent left. Caution at 70% used (30% left): tell the user in one line and prefer cheaper models. Warning at 85% used (15% left): ask before you start new large work.
A reading older than 10 minutes is stale: read it again. If percent left goes UP, the window reset.
The status can be wrong (it said `ok` for an exhausted Copilot allowance). A failed run beats a good reading.

## Read quota_status

1. Inside `execute` call `tools.quota_status({})`; read the lines `anthropic.five_hour` and `anthropic.weekly` ("N% left").
2. Run `bash .agents/skills/aide-core-skill-usage/scripts/reading.sh now FIVE_LEFT WEEK_LEFT [POINTS]`; it prints one line (used %, ok/caution 70/ask 85, job estimate). Never read `usage.log` or `usage-readings.log`.
3. Around a helper: `reading.sh before TASK L5 LW`, then `reading.sh after TASK L5 LW [POINTS]` prints the cost in points.
4. Gemini has no percent reading. `scripts/usage.py pick` counts its calls per day. Treat a 429 as the signal. A model stops at 95% of the daily limit.

## Log and estimate

`scripts/usage.sh` logs before/after readings per run and estimates the cost per point, a trend and a projection. Details in `usage-script.md`. The log is `usage.log` in the state folder, not in git.

## Rules

- A successful run is the only real test that a model works. Reason: API availability and behavior can drift without live testing.
- Do not retry the same failing model repeatedly. Move down the ladder. Reason: repeated failures waste time and token budget.
- Ask the user before using a paid model that the ladder does not already allow. Reason: cost management requires user consent for unapproved expenses.

## Files

- `usage-ladder.md`: ordered model fallback list and its status notes.
- `usage-errors.md`: known usage errors, what they mean, what to do.
- `scripts/launch-check.sh`: the launch gate (allow, caution, ask) for Claude quota and Gemini daily launches.
- `scripts/reading.sh`: the one-line front for quota_status numbers (now, before, after).
- `scripts/usage.sh` and `usage-script.md`: the usage log, estimate, trend and projection.
- `scripts/usage.py`: pick, check, record, schedule; `dispatch` calls it.

## openusage

openusage v0.26.3 is installed as a pinned binary in the image. The pin is the version setting in the image Dockerfile.
Its author is Jan Baraniewski, under the MIT license; see the third-party licence file.
Never run "openusage hub". It listens on every network interface.
Never turn on browser cookie reading. Cookies are the user's logged-in sessions.
Its update check contacts GitHub from our address, so we check for updates by hand.
Compare "openusage --version" with https://github.com/janekbaraniewski/openusage/releases/latest, or wait for the Renovate pull request.
A new version needs its sha256 checked against checksums.txt before the pin changes.
