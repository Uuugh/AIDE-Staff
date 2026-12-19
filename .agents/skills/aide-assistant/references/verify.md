# Verify before you report

1. Check each script: `sh -n FILE`, then `shellcheck -s sh FILE`, then a test with bad input.
2. After you change an AIDE skill or agent, run `sh .agents/skills/aide-manager-skill-build-skill/scripts/lint-all.sh`.
3. Run `sh .agents/skills/aide-core/scripts/preflight.sh` once before you assume that a tool exists.
4. Report what changed, what you ran, the result, and what is not verified.
