#!/usr/bin/env bash
set -euo pipefail

story="${*:-Unnamed story}"
cat <<CHECKLIST
Story: ${story}

- [ ] Outcome and scope are clear
- [ ] Acceptance criteria are observable
- [ ] Dependencies and risks are identified
- [ ] Implementation is complete
- [ ] Tests cover changed behavior
- [ ] Format, analysis, and relevant tests were run
- [ ] Review findings are resolved or recorded
- [ ] Remaining work and blockers are documented
CHECKLIST
