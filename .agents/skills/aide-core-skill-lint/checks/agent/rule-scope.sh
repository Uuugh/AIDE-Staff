#!/bin/sh
# rules: R239
# f, root and rel are set by setup in lib.sh. A Rules bullet that names a skill or a script of one skill fails.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
names=$(find "$root/.agents/skills" -mindepth 1 -maxdepth 1 -type d -name "aide-*" 2>/dev/null | sed "s#.*/##" | tr "\n" " " || true)
out=$(awk -v names="$names" '
  BEGIN { n = split(names, a, " "); for (i = 1; i <= n; i++) skill[a[i]] = 1 }
  /^## / { inr = ($0 == "## Rules"); next }
  inr {
    t = $0; gsub(/[^A-Za-z0-9._-]+/, " ", t); m = split(t, w, " ")
    for (i = 1; i <= m; i++) {
      if (w[i] in skill) print "Rules names skill " w[i]
      else if (w[i] ~ /\.sh$/) print "Rules names script " w[i]
    }
  }' "$f" | sort -u | tr '\n' ';')
[ -z "$out" ] || fail "$out (move the rule to the skill, R239)"
