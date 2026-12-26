---
name: aide-core-websearch
description: Select and coordinate Exa, Context7, OpenSERP, and Playwright for web research, programming documentation, webpage extraction, browser automation, and website testing.
metadata:
  source: local
---

# Web Research

Use the MCP server best suited to the task.
Avoid redundant searches and unnecessary browser operations.

## 1. Exa — General Web Research

Use Exa for:
- General web searches.
- Current information and technical research.
- Finding articles, discussions, and solutions.
- Discovering authoritative sources.
- Reading and extracting webpage content.
- Comparing technologies and approaches.

Prefer Exa for general web discovery.

## 2. Context7 — Programming Documentation

Use Context7 for:
- Programming languages and frameworks.
- Libraries, packages, and APIs.
- Configuration examples.
- Version-specific documentation.
- Implementation guidance.

Workflow:
1. Resolve the relevant library.
2. Retrieve the appropriate documentation.
3. Check version compatibility.
4. Base implementation examples on retrieved documentation.

Prefer Context7 over general web search for library documentation.

## 3. Playwright — Browser Automation

Use Playwright when:
- A website requires JavaScript rendering.
- Search results do not provide sufficient content.
- You need to navigate a website.
- You need to click elements or fill forms.
- You need screenshots or visual inspection.
- You need to test web applications.
- You need to inspect actual browser behavior.

Do not use Playwright simply to perform a general web search.

## 4. OpenSERP — Self-Hosted Search

Use OpenSERP when:
- You want search without a commercial API key.
- You can run a local or remote OpenSERP server.
- You need multi-engine search or page extraction through MCP.
- Exa is unavailable or a self-hosted fallback is preferred.

OpenSERP is not a browser-automation replacement. It can inherit upstream
engine rate limits, blocking, or captcha challenges.

## Sources by topic

Search the required sources for your question type first. Reason: the open web alone misses the places where the answer lives.

| The question is about | Search these first |
|---|---|
| Code, a library or a tool | GitHub: the source repo, its issues and releases |
| An agent skill or a skill pattern | GitHub, skills.sh, https://skillmd.com/, https://www.everydev.ai/, https://github.com/letta-ai/skills, https://github.com/mattpocock/skills (docs/productivity: wait-what, writing-for-agents) |
| An agent product's own controls | Official docs: OpenCode, OpenAI (Codex), Anthropic (Claude), GitHub Copilot, Groq (console.groq.com/docs: models, deprecations, changelog, integrations, libraries; github.com/groq/groq-api-cookbook), and other providers |
| Agent libraries and SDKs | GitHub repos and docs: github.com/langchain-ai/langgraph (docs.langchain.com/oss/python/langgraph), github.com/openai/openai-agents-python, github.com/anthropics/claude-agent-sdk-python (code.claude.com/docs/en/agent-sdk), github.com/microsoft/agent-framework, github.com/crewAIInc/crewAI, github.com/pydantic/pydantic-ai, github.com/huggingface/smolagents, github.com/letta-ai/letta-agent-sdk (docs.letta.com), github.com/mastra-ai/mastra, github.com/google/adk-python (adk.dev), github.com/OpenHands/OpenHands |
| Authoring skills, agents and instruction files | platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices, agentskills.io/specification, docs.github.com/en/copilot/reference/custom-agents-configuration, learn.chatgpt.com/docs/agent-configuration/agents-md, github.com/github/spec-kit |
| Documentation methods | diataxis.fr, adr.github.io (MADR), writethedocs.org/guide/docs-as-code, docs.vale.sh |
| Agent products and orchestrators | Official docs: opencode.ai/docs/agents, code.claude.com/docs/en/sub-agents, docs.roocode.com/features/boomerang-tasks, docs.letta.com/agent-sdk; licence and release by the GitHub API (api.github.com/repos/OWNER/REPO and /releases/latest) |
| Agent benchmarks and evaluation | swebench.com, tbench.ai (Terminal-Bench), taubench.com and github.com/sierra-research/tau2-bench, aider.chat/docs/leaderboards, labs.scale.com (SWE-Bench Pro), huggingface.co/datasets/OpenHands/openhands-index |
| Practice and experience with agents | substack.com (a lead only; confirm it with a primary source) |

The table is the minimum. Search more sources when it helps. Add a row when the user names a source.

## 5. Tool Selection Workflow

| Task | Preferred tool |
|---|---|
| General research | Exa |
| No-key or self-hosted web search | OpenSERP |
| Read a known URL | webfetch (never guess URLs; find via Exa) |
| Programming documentation | Context7 |
| API usage and examples | Context7 |
| Read a normal webpage | Exa |
| Multi-engine search | OpenSERP |
| JavaScript-rendered webpage | Playwright |
| Website interaction | Playwright |
| Browser-based testing | Playwright |
| Verify conflicting information | Exa + primary sources |

## 6. Research Quality

- Prefer primary and authoritative sources.
- Prefer current documentation over remembered examples.
- Verify important technical claims.
- Cross-check conflicting information.
- Avoid unnecessary duplicate searches.
- Do not invent sources or documentation.
- Distinguish verified facts from assumptions.
- Cite sources in research responses.

## 7. Efficiency

- Start with one appropriate tool.
- Use additional tools only when they provide
  meaningful additional information.
- Avoid loading entire websites when relevant
  excerpts are sufficient.
- Keep retrieved content relevant to the task.
- Do not use browser automation when a direct
  documentation lookup is sufficient.
