# Predictive scheduler (usage.schedule)

Built 2026-12-22. It answers one question: if every backlog job ran now, which model would
each one get, and which have to wait for a reset? Read alongside `usage-ladder.md`,
`aide-core-skill-staffdb/references/schema.sql`, and
`aide-core-skill-staffdb/references/rosetta.md` for a one-page index of the whole system.

Run: `python3 -I .agents/skills/aide-core-skill-usage/scripts/usage.py schedule`

## How it decides

1. **Quota group** (`quota_groups` table, data only): which models share one ceiling.
   Gemini: each model its own group. OpenRouter: every `:free` model pools into one.
   Claude: one account-wide group per window (`five_hour`, `week`) — a Claude model must
   fit in *every* window it draws on, not just one.
2. **Normalizer** (`group_pct_left`, the only provider-specific code): turns a provider's
   raw signal into a plain 0-1 "room left" per group. Claude reads `usage_readings`
   directly (the API reports it). Gemini/OpenRouter/Groq count today's requests
   (`calls_today()`) against the group's `limit_per_window`. Cloudflare and OpenCode Zen
   have no row in `quota_groups`, so they are excluded, not guessed at.
3. **Scheduler**: one shared function, no per-provider branches. It takes the hardest
   backlog jobs first. For each, it picks the cheapest trusted model (`usage_estimates`,
   3+ past runs) that still fits with a 2% margin, skipping anything in `model_cooldowns`.
   A job that fits nowhere is marked `wait_for_reset`.
4. **Thermostat** (not built yet): a render of this function's output, one bar per quota
   group, segments colored by model. Nothing here is new data — see
   `deliverables/aide-assistant/2026-12-21-create-staff-db.d/scen/scheduler-design.md` for
   the original design conversation.

## Known gaps

- Groq's two models are assumed not pooled (unverified guess; the seed rows of `quota_groups` came from the retired migration script).
- The "margin" and "minimum sample" numbers (2%, 3 runs) are a starting guess.
- `pick()` (the older, single-job reactive chooser) and `schedule()` (this one) both read
  `usage_readings`/`model_cooldowns` but don't share logic; reconciling them is future work.
