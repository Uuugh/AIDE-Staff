# shellcheck shell=sh
# The variables are read by the check scripts.
# shellcheck disable=SC2034
# Shared functions of the check scripts. A check gets FILE and ROOT, and sets them with "setup".
# fm_value and the name pattern come from lint-skills.sh and lint-agents.sh.

na() { exit 3; }
fail() { printf '%s\n' "$*"; exit 1; }

setup() {
  f=${1:?file} root=${2:?root}
  f=${f%/}
  rel=${f#"$root"/}
}

# Go on only for a skill entry file.
need_skill() { case $rel in .agents/skills/aide-*/SKILL.md) ;; *) na ;; esac; d=${f%/SKILL.md}; name=${d##*/}; }

# Go on only for an agent file (not a handoff, not a stub).
need_agent() {
  case $rel in .agents/agents/*/* | *-handoff.md) na ;; .agents/agents/aide-*.md) ;; *) na ;; esac
  base=${f##*/}; base=${base%.md}
}

need_handoff() {
  case $rel in .agents/agents/aide-*-handoff.md) ;; *) na ;; esac
  base=${f##*/}; base=${base%-handoff.md}
}

# Frontmatter value of a key; continuation lines are joined with a space.
fm_value() {
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; infm = 1; next }
    infm && $0 == "---" { exit }
    infm {
      i = index($0, ":")
      if (!found && i > 0 && substr($0, 1, i - 1) == k) {
        found = 1
        v = substr($0, i + 1); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        if (v ~ /^[|>][+-]?[0-9]?$/) v = ""
        next
      }
      if (found && $0 ~ /^[ \t]+[^ \t]/) {
        c = $0; sub(/^[ \t]+/, "", c); sub(/[ \t]+$/, "", c)
        v = (v == "" ? c : v " " c); next
      }
      if (found) exit
    }
    END { if (found) { gsub(/^"|"$/, "", v); print v } }' "$1"
}

chars() { printf '%s' "$1" | wc -m | tr -d ' '; }
