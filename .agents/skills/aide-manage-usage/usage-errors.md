# Known errors

Only errors actually seen. Add new ones with the date.

Choose the kind from the structure first: the HTTP status or the error type.
Read the message text only when there is no code. The first matching row wins.

| Signal (text or code you see) | Kind | Where | Meaning | Do this |
|---|---|---|---|---|
| `You have exceeded your monthly quota` | quota-exhausted | subagent on `github-copilot/auto` | Provider allowance used up. `quota_status` still said `ok`. | Mark the ladder entry UNUSABLE with the reset date. Use the next entry. |
| 429 RESOURCE_EXHAUSTED (Gemini) | quota-exhausted | subagent on `google/gemini-*` | Daily or minute limit hit. Read RetryInfo.retryDelay and QuotaFailure.quotaId. | Mark the entry with the date; move down the ladder. The reset follows the quota metric, not the 5-hour window. |
| `model_not_found: The '<id>' model is not supported when using Codex with a ChatGPT account` | model-unsupported | subagent on `openai/*` | This model is not accepted for the ChatGPT login. | Mark that model unusable. Do not try every OpenAI model one by one. Check OpenAI/Codex docs for supported models, or move on. |
| `Model "<id>" is not available. Use the models tool...` | bad-model-id | subagent launch | The ID is wrong. | Look it up with the `models` tool (query by name). Example: `anthropic/claude-sonnet-5-5` failed; `claude-agent/sonnet` worked. |
| HTTP 5xx or timeout (no other signal) | transient | any provider | Temporary fault. | Try again after 15 minutes, at most 3 tries. Then mark the entry unusable for the session. |
