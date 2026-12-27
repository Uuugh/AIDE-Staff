#!/bin/sh
# report.sh - build, fix and lint Markdown reports from templates (AIDE core).
# Shell: POSIX sh. Needs: awk, mktemp, cmp, wc, tr, date, mv.
# Templates: ../templates/NAME.md. Sources/budget files come from aide-researcher-skill.
set -eu

SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
TPL_DIR="$SELF_DIR/../templates"
WORK=''

usage() {
  cat <<'EOF'
Usage:
  report.sh new  --template NAME --dir RUN --title TEXT [--tier T] [--model M]
                 [--out FILE] [--force]
  report.sh fix  FILE [--dir RUN]
  report.sh lint FILE [--template NAME] [--dir RUN]

new   builds RUN/report.md (or --out) from templates/NAME.md. It fills TITLE, DATE,
      TIER, MODEL, CALLS (from RUN/budget.txt), NSOURCES and the Sources table
      (from RUN/sources.tsv). The agent then edits the TODO: lines.
fix   applies only safe mechanical fixes: trailing spaces, blank lines around
      headings, repeated blank lines, and (with --dir) regenerates the Sources
      block and count from the sources.
lint  reports problems and exits 1 if any: missing/out-of-order sections (from the
      template), leftover TODO:/{{...}}, table column mismatches and, with --dir,
      missing or unknown [S#] citations, Sources that do not match the sources and
      (in Answer, Findings, Comparison and Gaps) any http(s):// URL not in the sources.
Exit: 0 ok, 1 problems or runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'report.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'report.sh: %s\n' "$*" >&2; exit 1; }
cleanup() { [ -z "$WORK" ] || rm -rf -- "$WORK"; }

template_path() {
  case $1 in ''|*[!a-z0-9-]*) usage_error "template name must match [a-z0-9-]+" ;; esac
  [ -f "$TPL_DIR/$1.md" ] || die "template not found: $TPL_DIR/$1.md"
  printf '%s\n' "$TPL_DIR/$1.md"
}

sources_table() {
  printf '| ID | Tier | Title | Date | URL |\n|---|---|---|---|---|\n'
  if [ -s "$1" ]; then
    awk -F '\t' '{
      t = $4; gsub(/\|/, "/", t); if (t == "") t = "-"
      d = $5; if (d == "") d = "-"
      printf "| %s | %s | %s | %s | %s |\n", $1, $3, t, d, $2
    }' "$1"
  fi
}

install_file() { # src dest
  cat -- "$1" > "$2.new" && mv -- "$2.new" "$2"
}

cmd_new() {
  tpl=$(template_path "$template")
  [ -n "$dir" ] || usage_error "new needs --dir"
  [ -n "$title" ] || usage_error "new needs --title"
  [ -n "$out" ] || out="$dir/report.md"
  if [ -e "$out" ] && [ "$force" -eq 0 ]; then die "already exists: $out (use --force)"; fi
  mkdir -p -- "$dir" || die "cannot create $dir"
  sources="$dir/sources.tsv"
  calls='n/a'
  if [ -f "$dir/budget.txt" ]; then
    u=$(awk -F= '$1 == "used" { print $2 }' "$dir/budget.txt")
    m=$(awk -F= '$1 == "max" { print $2 }' "$dir/budget.txt")
    calls="$u of $m"
  fi
  nsrc=0
  [ ! -f "$sources" ] || nsrc=$(wc -l < "$sources" | tr -d ' ')
  sources_table "$sources" > "$WORK/src"
  R_TITLE=$(printf '%s' "$title" | tr '\r\n' '  ') R_DATE=$(date +%F) R_TIER=${tier:-n/a} \
  R_MODEL=${model:-n/a} R_CALLS=$calls R_N=$nsrc R_SRC="$WORK/src" \
  awk '
    function subst(s, key, val,   o, i) {
      o = ""
      while ((i = index(s, key)) > 0) { o = o substr(s, 1, i - 1) val; s = substr(s, i + length(key)) }
      return o s
    }
    $0 == "{{SOURCES}}" { while ((getline l < ENVIRON["R_SRC"]) > 0) print l; close(ENVIRON["R_SRC"]); next }
    {
      s = $0
      s = subst(s, "{{TITLE}}", ENVIRON["R_TITLE"]); s = subst(s, "{{DATE}}", ENVIRON["R_DATE"])
      s = subst(s, "{{TIER}}", ENVIRON["R_TIER"]);   s = subst(s, "{{MODEL}}", ENVIRON["R_MODEL"])
      s = subst(s, "{{CALLS}}", ENVIRON["R_CALLS"]); s = subst(s, "{{NSOURCES}}", ENVIRON["R_N"])
      print s
    }' "$tpl" > "$WORK/out"
  install_file "$WORK/out" "$out" || die "cannot write $out"
  printf '%s\n' "$out"
}

cmd_fix() {
  [ -n "$file" ] || usage_error "fix needs FILE"
  [ -f "$file" ] || die "not found: $file"
  awk '{ sub(/[ \t]+$/, ""); print }' "$file" > "$WORK/s1"
  if [ -n "$dir" ] && [ -f "$dir/sources.tsv" ]; then
    sources_table "$dir/sources.tsv" > "$WORK/src"
    nsrc=$(wc -l < "$dir/sources.tsv" | tr -d ' ')
    R_SRC="$WORK/src" R_N=$nsrc awk '
      /<!-- sources:begin -->/ { print; while ((getline l < ENVIRON["R_SRC"]) > 0) print l; close(ENVIRON["R_SRC"]); skip = 1; next }
      /<!-- sources:end -->/ { skip = 0 }
      skip { next }
      /^- Sources: / { print "- Sources: " ENVIRON["R_N"]; next }
      { print }' "$WORK/s1" > "$WORK/s2"
  else
    cp -- "$WORK/s1" "$WORK/s2"
  fi
  awk '
    /^```/ { fence = !fence }
    {
      h = (!fence && $0 ~ /^#+ /)
      if (NR > 1 && ((h && prev !~ /^[ \t]*$/) || (wasH && $0 !~ /^[ \t]*$/))) print ""
      print; prev = $0; wasH = h
    }' "$WORK/s2" > "$WORK/s3"
  awk '
    NF { if (pend) print ""; pend = 0; print; started = 1; next }
    started { pend = 1 }' "$WORK/s3" > "$WORK/s4"
  if cmp -s -- "$WORK/s4" "$file"; then
    printf 'no changes: %s\n' "$file"
  else
    install_file "$WORK/s4" "$file" || die "cannot write $file"
    printf 'fixed: %s\n' "$file"
  fi
}

cmd_lint() {
  [ -n "$file" ] || usage_error "lint needs FILE"
  [ -f "$file" ] || die "not found: $file"
  tfile=''
  [ -z "$template" ] || tfile=$(template_path "$template")
  sources=''
  if [ -n "$dir" ]; then
    sources="$dir/sources.tsv"
    [ -f "$sources" ] || die "sources not found: $sources"
  fi
  R_T=$tfile R_L=$sources awk '
    BEGIN {
      tf = ENVIRON["R_T"]; lf = ENVIRON["R_L"]
      if (tf != "") { while ((getline l < tf) > 0) if (l ~ /^## /) req[++nreq] = substr(l, 4); close(tf) }
      if (lf != "") {
        while ((getline row < lf) > 0) { split(row, a, "\t"); ids[a[1]] = 1; urls[a[2]] = 1; nids++ }
        close(lf); havesources = 1
      }
    }
    { line[NR] = $0 }
    function err(n, rule, msg) { printf "line %d: %s %s\n", n, rule, msg; bad++ }
    function cols(s,   t) { t = s; gsub(/\\\|/, "", t); return gsub(/\|/, "|", t) }
    END {
      for (i = 1; i <= NR; i++) {
        s = line[i]
        if (s ~ /^```/) { fence = !fence; continue }
        if (fence) continue
        if (s ~ /^## /) { nh++; hname[nh] = substr(s, 4); cur = hname[nh] }
        if (s ~ /TODO:/) err(i, "TODO", substr(s, 1, 60))
        if (s ~ /\{\{[A-Z_]+\}\}/) err(i, "PLACEHOLDER", substr(s, 1, 60))
        if (s ~ /<!-- sources:begin -->/) { insrc = 1; havemark = 1; continue }
        if (s ~ /<!-- sources:end -->/) { insrc = 0; continue }
        if (insrc) {
          if (s ~ /^\| S[0-9]+ \|/) { split(s, p, "|"); id = p[2]; gsub(/ /, "", id); inblock[id] = 1 }
          continue
        }
        if (havesources && (cur == "Answer" || cur == "Findings" || cur == "Comparison" || cur ~ /^Gaps/)) {
          r = s
          while (match(r, /https?:\/\/[^] \t|)>"<,;]+/)) {
            u = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH)
            sub(/[.:!?]+$/, "", u); v = u; sub(/\/$/, "", v)
            if (!(u in urls) && !(v in urls) && !((v "/") in urls)) err(i, "URL_NOT_IN_SOURCES", u)
          }
        }
        if (s ~ /^\|/) {
          n = cols(s)
          if (!intable) { intable = 1; tcols = n } else if (n != tcols) err(i, "TABLE", "column count " n " differs from header " tcols)
        } else intable = 0
        if (havesources && (cur == "Answer" || cur == "Findings" || cur == "Comparison")) {
          if (s ~ /^[ \t]*$/ || s ~ /^#/ || s ~ /^[ \t|:-]+$/ || s ~ /\(unverified\)/ || s ~ /TODO:/ || length(s) < 25) continue
          if (s ~ /^\|/ && line[i + 1] ~ /^[ \t]*\|?[ \t]*:?-+/) continue
          has = 0; r = s
          while (match(r, /\[S[0-9]+\]/)) {
            id = substr(r, RSTART + 1, RLENGTH - 2); has = 1
            if (!(id in ids)) err(i, "UNKNOWN_ID", id)
            r = substr(r, RSTART + RLENGTH)
          }
          if (!has) err(i, "UNCITED", substr(s, 1, 70))
        }
      }
      pos = 0
      for (k = 1; k <= nreq; k++) {
        f = 0
        for (m = pos + 1; m <= nh; m++) if (hname[m] == req[k]) { f = m; break }
        if (!f) err(0, "SECTION", "missing or out of order: " req[k]); else pos = f
      }
      if (havesources) {
        if (!havemark) err(0, "SOURCES", "sources:begin/end markers not found")
        for (id in ids) if (!(id in inblock)) err(0, "SOURCES", id " is in the sources but not in the Sources table")
        for (id in inblock) if (!(id in ids)) err(0, "SOURCES", id " is in the Sources table but not in the sources")
      }
      printf "problems=%d\n", bad + 0
      exit (bad > 0)
    }' "$file"
}

main() {
  template=''; dir=''; title=''; tier=''; model=''; out=''; force=0; cmd=''; file=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --force) force=1; shift ;;
      --template|--dir|--title|--tier|--model|--out)
        [ $# -ge 2 ] || usage_error "missing value for $1"
        case $1 in
          --template) template=$2 ;; --dir) dir=$2 ;; --title) title=$2 ;;
          --tier) tier=$2 ;; --model) model=$2 ;; --out) out=$2 ;;
        esac
        shift 2 ;;
      --template=*) template=${1#*=}; shift ;;
      --dir=*) dir=${1#*=}; shift ;;
      --title=*) title=${1#*=}; shift ;;
      --tier=*) tier=${1#*=}; shift ;;
      --model=*) model=${1#*=}; shift ;;
      --out=*) out=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *)
        if [ -z "$cmd" ]; then cmd=$1
        elif [ -z "$file" ]; then file=$1
        else usage_error "unexpected argument: $1"
        fi
        shift ;;
    esac
  done
  [ -n "$cmd" ] || usage_error "a command is required (new|fix|lint)"
  WORK=$(mktemp -d) || die "cannot create temp dir"
  trap cleanup EXIT
  case $cmd in
    new) cmd_new ;;
    fix) cmd_fix ;;
    lint) cmd_lint ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

main "$@"
