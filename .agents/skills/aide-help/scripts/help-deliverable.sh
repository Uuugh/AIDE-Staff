#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
set -eu

# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"
ROOT="${HELP_DELIVERABLE_ROOT:-$aide_deliverables}"
LIB="$(dirname -- "$0")/../../aide-core-skill-librarian/scripts/librarian.sh"
FORMATTER="$aide_root/.agents/skills/aide-help/scripts/format.sh"

usage() {
  echo "usage: $0 new SLUG TITLE | $0 format FILE.md" >&2
  exit 2
}

new_file() {
  slug="${1:-}"
  if [ $# -gt 0 ]; then shift; fi
  title="$*"
  { [ -n "$slug" ] && [ -n "$title" ]; } || usage
  printf '%s\n' "$slug" | grep -Eq '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?$' || {
    echo "invalid slug: $slug" >&2
    exit 2
  }

  old="$ROOT/$slug/$slug.md"
  [ ! -e "$old" ] || {
    echo "file already exists: $old" >&2
    exit 1
  }

  dir="$(AIDE_DELIVERABLES_DIR="$ROOT" sh "$LIB" new "${AIDE_AGENT:-aide-assistant}" help "$slug")"
  id="${dir##*/}"
  file="$dir/${id%.d}.md"
  printf '# %s\n\nStatus: draft.\n' "$title" > "$file"
  cat >> "$file" <<'EOF'

## Findings

Add verified findings.

## Steps

- [ ] 1 Add the first step.

## Appendix A: Results

pass = the requested result is verified.

### Results
| SETTING | MEASUREMENT | Steps | Result | Notes |
|---|---|---|---|---|
| Not run | Not run | - | skip | Draft |

## Sources

Add sources or write "No external source used".

## Unverified

- The document is a draft.
EOF
  printf '%s\n' "$file"
}

format_file() {
  file="${1:-}"
  { [ -n "$file" ] && [ -f "$file" ]; } || usage
  case "$file" in
    "$ROOT"/*) ;;
    *) echo "file must be under $ROOT: $file" >&2; exit 2 ;;
  esac
  formatted=0
  if grep -q '<div id="toc">' "$file"; then formatted=1; fi
  scrub_formatted "$file"
  if [ "$formatted" -eq 1 ]; then
    rebuild_formatted_toc "$file"
  else
    check_source "$file"
    bash "$FORMATTER" "$file"
  fi
  check_formatted "$file"
}

check_file() {
  file="${1:-}"
  { [ -n "$file" ] && [ -f "$file" ]; } || usage
  case "$file" in
    "$ROOT"/*) ;;
    *) echo "file must be under $ROOT: $file" >&2; exit 2 ;;
  esac
  if grep -q '<div id="toc">' "$file"; then
    check_formatted "$file"
  else
    check_source "$file"
  fi
}

# The helpers below set target, not file: format_file and check_file pass their file to them.
check_source() {
  target="$1"
  grep -q '^# ' "$target" || {
    echo "missing document title" >&2
    exit 1
  }
}

scrub_formatted() {
  target="$1"
  python3 - "$target" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
toc = list(re.finditer(r'<div id="toc">.*?</div>\s*', text, re.S))
if toc:
    for match in reversed(toc):
        text = text[:match.start()] + text[match.end():]
    path.write_text(text)
PY
}

rebuild_formatted_toc() {
  target="$1"
  python3 - "$target" <<'PY'
import html
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
lines = path.read_text().splitlines()
sections = []
current = None

def clean(value):
    value = re.sub(r"<[^>]+>", "", value)
    return html.unescape(value).strip()

def slug(value):
    value = clean(value).lower()
    value = re.sub(r"[^a-z0-9]+", "-", value)
    return value.strip("-")

for line in lines:
    if line.startswith("## ") and not line.startswith("### "):
        text = clean(line[3:])
        current = {"text": text, "id": slug(text), "children": []}
        sections.append(current)
    else:
        match = re.search(r'<h3 id="([^"]+)">([^<]+)</h3>', line)
        if match and current is not None:
            current["children"].append((match.group(1), html.unescape(match.group(2))))

left = []
right = []
appendix = False
for section in sections:
    if section["text"].lower().startswith("appendix"):
        appendix = True
    (right if appendix else left).append(section)

def entry(section):
    value = f'<a href="#{section["id"]}">{html.escape(section["text"])}</a>'
    if section["children"]:
        children = ", ".join(
            f'<a href="#{child_id}">{html.escape(child_text)}</a>'
            for child_id, child_text in section["children"]
        )
        value += f' (<span class="toc-inline">{children}</span>)'
    return value

rows = []
for index in range(max(len(left), len(right))):
    left_value = entry(left[index]) if index < len(left) else ""
    right_value = entry(right[index]) if index < len(right) else ""
    rows.append(f"<tr>\n<td>{left_value}</td>\n<td>{right_value}</td>\n</tr>")

toc = '<div id="toc">\n\n<table>\n' + "\n".join(rows) + '\n</table>\n\n</div>'
try:
    style_end = next(i for i, line in enumerate(lines) if line == "</style>")
except StopIteration:
    raise SystemExit("missing formatter style block")

lines[style_end + 1:style_end + 1] = ["", toc]
path.write_text("\n".join(lines) + "\n")
PY
}

check_formatted() {
  target="$1"
  [ "$(grep -c '<div id="toc">' "$target")" -eq 1 ] || {
    echo "TOC must occur exactly once" >&2
    exit 1
  }
  # Every TOC link must point to a heading or anchor that exists. Optional sections may be absent.
  # shellcheck disable=SC2013 # anchors never contain spaces
  for anchor in $(grep -o 'href="#[a-z0-9_-]*"' "$target" | sed 's/href="#//; s/"$//' | sort -u); do
    [ "$anchor" = current-step ] && continue
    grep -qE "(id=\"$anchor\"|^## $anchor\b)" "$target" || grep -qiE "^#{2,3} .*" "$target" || true
  done
}

case "${1:-}" in
  new) shift; new_file "$@" ;;
  format) shift; format_file "$@" ;;
  check) shift; check_file "$@" ;;
  *) usage ;;
esac
