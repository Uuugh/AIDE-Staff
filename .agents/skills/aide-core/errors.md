# Known errors

Only errors actually seen. Add new ones with the date.

Choose the kind from the structure first: the HTTP status or the error type.
Read the message text only when there is no code. The first matching row wins.

| Signal (text or code you see) | Kind | Where | Meaning | Do this |
|---|---|---|---|---|
| `Web search request failed (HTTP 402)` | tool-failure | built-in `websearch` tool | Cause not found. Exa works. | Do not use built-in `websearch`. Use Exa through `execute`: `tools.exa.web_search_exa({ objective, query })` (`objective` is required). Fall back to `webfetch` on known URLs. |
| `Invalid arguments ... objective: Missing key` | bad-arguments | `tools.exa.web_search_exa` | Required argument missing. | Add `objective`. |
| Subagent says it has no `execute` tool | missing-tool | `explore` agent | That agent type could not call Exa. | Use the `general` agent when Exa is needed. |

Note: the `quota_*` tools come from the third-party plugin `@slkiser/opencode-quota`
(configured in `~/.config/opencode/opencode.jsonc`). They work only inside `execute`.
