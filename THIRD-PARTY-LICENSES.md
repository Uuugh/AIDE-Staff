# Third-party licenses

AIDE-staff is licensed under the PolyForm Shield License 1.0.0 (see [LICENSE](LICENSE)).
The skill `aide-coder-skill-bash` is informed by two MIT-licensed projects below. The five skills `aide-reviewer-skill-security*` (except `-pii`) are adapted from a third one, `shyamagu-ms/ai-scrum`.
Their license texts are kept here, as MIT requires. See
`.agents/skills/aide-coder-skill-bash/references/ATTRIBUTION.md` for what was used.

## saizul/bash-shell-skills

https://github.com/saizul/bash-shell-skills (commit ae639b3c57aed99a7387591e0654fe0f8ee08a36)

```
MIT License

Copyright (c) 2026 Saizul Amin

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## posidoni/shell-skill

https://github.com/posidoni/shell-skill (commit 201dc7b8f9a2320440248441b39727f29b051a77)

```
MIT License

Copyright (c) 2026 Mikhail Kuznetsov (@posidoni)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## shyamagu-ms/ai-scrum

https://github.com/shyamagu-ms/ai-scrum (commit 6746170500e62aeb84a965328e7b2ac1c02e04a9)

The skills `aide-reviewer-skill-security`, `-security-code`, `-security-config`,
`-security-supplychain` and `-security-threat` are adapted from the security skills of this
project, as they appear in the repository SuiteStream. Changed here: the scrum agents and
stack lines are removed, scanner commands are marked "if installed", and the parent runs its
children as separate jobs.

```
MIT License

Copyright (c) 2026 shyamagu-ms

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## anthropics/skills

https://github.com/anthropics/skills

The skills in `.agents/skills/anthropic-*` come from this project. Each folder holds its
Apache License 2.0 in `LICENSE.txt`. Changed here: `anthropic-skill-creator` has an added
OpenCode section and the script `sync-opencode-agents.sh`.
