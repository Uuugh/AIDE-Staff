# Models, cost and research

- Follow "Pick a model" in `aide-core-skill-usage/references/quota.md`. The ladder is in `aide-core-skill-usage/usage-ladder.md`.
- Use Haiku for all research and easy subtasks and Sonnet for code. Query usage before you launch a helper. Use Opus only with the user's approval. Never use Fable.
- Use free models first for research subagents. Ask the user before you use a paid model that the ladder does not allow.
- Give a subagent one question, the output format, and the rules in this skill. Do not send it the chat history.
- Use the `aide-researcher` agent and the `aide-researcher-skill` skill for research.
- Use the `aide-manager` agent to create or change a skill, an agent or a template. It asks the user what to build and takes the rules from `requirements.sh`.
- Choose search tools with the `aide-core-websearch` skill. Check `aide-core/errors.md` before you use the built-in `websearch` tool.
