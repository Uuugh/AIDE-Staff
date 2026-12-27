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
| `Free usage limit reached. Connect a provider or subscribe to OpenCode Go to keep going, or switch models.` | quota-exhausted | subagent on `opencode/*` free models (seen 2026-12-27, Jobs 122, 125, 127) | The OpenCode Zen free pool is used up for the day. All `opencode/*` free models share it. `usage_v2` still picked them. | Mark every `opencode/*` free entry in `usage-ladder.md` with Retry after tomorrow; then run `dispatch` again. |
| `Rate limit exceeded for model gemini-3.8-flash (limit: 20 requests per day ...)` | quota-exhausted | subagent on `google/gemini-3.8-flash` (seen 2026-12-27, Job 122) | The daily limit was hit while the call count said 17 of 20. | Mark the ladder entry with Retry after tomorrow; dispatch again. |
| `Provider returned error` | provider-error | subagent on `openrouter/nvidia/nemotron-3-ultra-550b-a55b:free` (seen 2026-12-27, Job 122) | The model returns no answer, and its counter shows calls left. | Mark the ladder entry with Retry after tomorrow; dispatch again. |
| `Request too large for model ... on tokens per minute (TPM): Limit 8000, Requested 13708` | request-too-large | subagent on `groq/openai/gpt-oss-120b` and `gpt-oss-20b` (seen 2026-12-27, Job 123) | An agent request is larger than the free per-minute token limit. | Mark both groq entries with Retry after tomorrow; do not use them for subagents. |
| `Invalid cloudflare/chat-completions stream event` | provider-error | subagent on `cloudflare/qwen-coder` (seen 2026-12-27, Job 122) | The stream format is not accepted. | Mark the ladder entry with Retry after tomorrow; dispatch again. |
