# Model ladder

Edit this file freely. Order = preference (free first, then paid, cheapest first).
Status notes record what was actually observed. Re-test before trusting old notes.

| # | Model (use `#low` by default) | Use for | Cost | Status (last observed) | Retry after |
|---|---|---|---|---|---|
| 1 | `github-copilot/auto#efficiency` | any | free allowance | UNUSABLE until 2027-01-01. 2026-12-14: "You have exceeded your monthly quota". | 2027-01-01 |
| 2 | OpenAI models (`openai/*`) | any | free (ChatGPT login) | NONE ACCEPTED so far. 2026-12-14 `model_not_found: not supported when using Codex with a ChatGPT account` for `gpt-6.2-sol`, `gpt-6.1-sol`, `gpt-6.1-terra`. Untested: `gpt-6.3-astra`, `gpt-6.2-astra`, `gpt-6-sol`, `gpt-6-luna`, `gpt-6-astra`. | never until re-tested |
| 2a | `google/gemini-3.5-flash-lite#low` | summary, extraction | free tier listed; no quota reading; limits per project (see SKILL.md) | Added by the user 2026-12-17. For file summaries and structured extraction. 10 RPM, 250K TPM, 500 RPD (researcher-reported 2026-12-20). | none |
| 2b | `google/gemini-3.8-flash#low` | code | free tier listed; no quota reading; limits per project (see SKILL.md) | Added by the user 2026-12-17. Candidate for coding help. 5 RPM, 250K TPM, 20 RPD (researcher-reported 2026-12-20). 2026-12-27: "Rate limit exceeded ... 20 requests per day" while the count said 17 (Job 122). | 2026-12-28 |
| 2c | `openrouter/nvidia/nemotron-3-ultra-550b-a55b:free` | code, research | free (OpenRouter) | Attached 2026-12-22. 50 RPD, shared by every :free model (1000 RPD after 10 credits bought); 20 per minute. Send no secrets: training use not checked. 2026-12-27: "Provider returned error" as a subagent (Job 122). | 2026-12-28 |
| 2c2 | `groq/openai/gpt-oss-120b` | code, research | free (Groq) | Added 2026-12-22. Free plan: 10 RPM, 100 RPD, 8K tokens per minute, 200K per day. The token limit is small, so use it for short tasks. Send no secrets: training use not checked. 2026-12-27: agent request 13708 tokens, over the 8000 per minute limit (Job 123). | 2026-12-28 |
| 2c3 | `groq/openai/gpt-oss-20b` | summary, extraction, easy | free (Groq) | Added 2026-12-22. Free plan: 10 RPM, 100 RPD, 8K tokens per minute, 200K per day. Same cautions as 2c2. 2026-12-27: same 8000 per minute limit as gpt-oss-120b; an agent request needs about 13708 tokens. | 2026-12-28 |
| 2c4 | `sambanova/gpt-oss-120b` | code, research | free (SambaNova) | Added 2026-12-22. Free tier: 20 RPM, 20 RPD, 200K tokens a day. The API key renews 2027-12-22. Send no secrets: training use not checked. 2026-12-26: needs payment. | 2026-12-28 |
| 2c5 | `sambanova/gemma-4-31B-it` | summary, extraction | free (SambaNova) | Added 2026-12-22. Free tier: 20 RPM, 20 RPD, 200K tokens a day. The API key renews 2027-12-22. Same cautions as 2c4. | none |
| 2c2 | `cloudflare/qwen-coder` | code | free (Cloudflare Workers AI) | Token tested 2026-12-22: answered. Free allowance is 10,000 neurons a day, which calls cannot count. 100 RPD is a guess until measured. Send no secrets: training use not checked. 2026-12-27: "Invalid cloudflare/chat-completions stream event" as a subagent (Job 122). | 2026-12-28 |
| 2d | `opencode/big-pickle` | sandbox only | free (OpenCode Zen) | WORKS. Ran sandbox trials and reviews on 2026-12-21. 2026-12-27: "Free usage limit reached" (Jobs 122, 125, 127). Daily limit not published; training use not checked, so send no secrets. | 2026-12-28 |
| 2e | `opencode/deepseek-v4.1-flash-free` | any | free (OpenCode Zen) | In the models list on 2026-12-21. 2026-12-27: "Free usage limit reached" on the first call (Job 127). Same cautions as 2c. | 2026-12-28 |
| 3 | `claude-agent/haiku#low` | research, easy | paid, cheapest Claude | Exists in the models list. Not yet run for research (2026-12-14). All research and easy subtasks (user 2026-12-17). | none |
| 4 | `claude-agent/sonnet#low` | code, research | paid | WORKS. Used for research subagents on 2026-12-14. Use for code and harder research. | none |

Cooldown: before you use an entry, skip it when its Retry after date has not passed.
After a failure, set Retry after: quota-exhausted = the reset date; model-unsupported =
never until re-tested; transient (5xx, timeout) = try again after 15 minutes, at most
3 tries, then mark the entry unusable for the session.

Google free tier (no billing on the project): content trains Google products and people may read it. Send no secrets or personal data. Terms: https://ai.google.dev/gemini-api/terms (effective 2026-03-23).
Never use: Fable models (user rule: most expensive).
Not usable: `opencode-go/*` (quota plugin reports `not_subscribed`).
Llama: user reports it works, but the local GPU is too weak for local models.
Anthropic quota seen 2026-12-14: 95% left on the 5-hour window, 84% weekly.
