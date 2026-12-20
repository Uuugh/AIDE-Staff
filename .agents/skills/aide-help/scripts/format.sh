#!/bin/sh
# Format a problem file in place. SKILL.md defines the Markdown source that this script converts.
# Usage: bash format.sh FILE.md [STEP | STEP:fail ...]
#   STEP marks that step done. STEP:fail marks it done but failed. STEP.1 marks one part of a step.
FILE=$1
[ -f "$FILE" ] || { echo "usage: bash format.sh FILE.md [STEP | STEP:fail ...]" >&2; exit 1; }
shift
export TICK="$*"
CSS=$(cat <<'EOF'
body { font-size: 10pt !important; }
h1, h2, h3, h4, h5, h6 { font-size: 12pt !important; }
#toc td:first-child { width: 32ch !important; } #toc .toc-inline { white-space: nowrap; }
table { display: table !important; width: 100% !important; font-size: 8pt !important; } table.step, table.code { table-layout: fixed !important; } td, th { border: 1px solid #30363d !important; }
.code col.h, .step td.n { width: 7ch !important; }
.code col:nth-child(2) { width: 25% !important; } .code col:nth-child(3) { width: 14ch !important; }
.step td.n, .code td.h { white-space: nowrap; padding-left: 4px !important; padding-right: 4px !important; }
.step pre, .step pre code, .step code, .code pre, .code pre code, .code code { white-space: pre-wrap !important; overflow-wrap: anywhere !important; }
.step td.s { text-align: right; }
.step td.t { position: relative; padding-right: 30px !important; } .code td.h { position: relative; }
.step td.warn { background: transparent !important; color: #ffd866 !important; box-shadow: inset 6px 0 0 #ffb300 !important; }
.done td.n, .done td.s { color: #3fb950 !important; }
.failed td.n, .failed td.s { color: #f85149 !important; }
.done td.t, .failed td.t, .next td { color: #8b949e; }
table.current { border: 4px solid #58a6ff !important; }
.current td.n { color: #58a6ff !important; }
.current td.n, .current td.t { font-weight: bold; }
.step td.t u { font-weight: normal; }
table.code th { text-align: left; } .code h3 { margin: 0 !important; color: inherit !important; } table.code tr:first-child th { background: #e6edf3 !important; color: #0d1117 !important; }
.r-pass { color: #3fb950; } .r-fail { color: #f85149; } .r-mixed { color: #d29922; } .r-skip { color: #8b949e; }
tr:has(.r-pass) td:first-child { box-shadow: inset 6px 0 0 #3fb950; } tr:has(.r-fail) td:first-child { box-shadow: inset 6px 0 0 #f85149; }
tr:has(.r-mixed) td:first-child { box-shadow: inset 6px 0 0 #d29922; } tr:has(.r-skip) td:first-child { box-shadow: inset 6px 0 0 #8b949e; }
.w17 td:last-child { overflow-wrap: anywhere !important; }
a.up { position: absolute; right: 6px; top: 2px; text-decoration: none; color: #8b949e !important; font-family: "Segoe UI Symbol", sans-serif; }
h2 { position: relative; } h2 a.up { right: 0; top: 0; font-size: 14px; } h2 a.up::before { content: "⤴︎"; }
EOF
)
export CSS
TMP=$(mktemp) || exit 1
LC_ALL=C awk '
# --- inline Markdown to HTML ---
function esc(s) { gsub(/&/, "\\&amp;", s); gsub(/</, "\\&lt;", s); gsub(/>/, "\\&gt;", s); return s }
function text(s,   out, t, p) {
  # Plain text: keep <code>, <b>, <a>, <u> tags; escape any other "<".
  while ((p = index(s, "<"))) {
    out = out substr(s, 1, p - 1); s = substr(s, p)
    if (s ~ /^<\/?(code|b|a|u)[ >]/) out = out "<"; else out = out "&lt;"
    s = substr(s, 2)
  }
  s = out s
  while (match(s, /\*\*[^*]+\*\*/))
    s = substr(s, 1, RSTART - 1) "<b>" substr(s, RSTART + 2, RLENGTH - 4) "</b>" substr(s, RSTART + RLENGTH)
  # A link target starts with #, http or ./ so that code such as [int](5) stays text.
  while (match(s, /\[[^][]*\]\((#|https?:\/\/|\.\.?\/|\/)[^)]*\)/)) {
    t = substr(s, RSTART + 1, RLENGTH - 2); p = index(t, "](")
    s = substr(s, 1, RSTART - 1) "<a href=\"" substr(t, p + 2) "\">" substr(t, 1, p - 1) "</a>" substr(s, RSTART + RLENGTH)
  }
  return s
}
function inline(s,   n, code, i, p, key) {
  # Set code spans aside first, so that their content stays literal.
  while (match(s, /`[^`]+`/)) {
    code[++n] = "<code>" esc(substr(s, RSTART + 1, RLENGTH - 2)) "</code>"
    s = substr(s, 1, RSTART - 1) "\001" n "\001" substr(s, RSTART + RLENGTH)
  }
  s = text(s)
  for (i = 1; i <= n; i++) {
    key = "\001" i "\001"; p = index(s, key)
    if (p) s = substr(s, 1, p - 1) code[i] substr(s, p + length(key))
  }
  return s
}
function heading_text(s) {
  sub(/^#+[ \t]+/, "", s)
  gsub(/<[^>]*>/, "", s)
  gsub(/\*\*|__|`/, "", s)
  gsub(/^[ \t]+|[ \t]+$/, "", s)
  return s
}
function slug(s,   i, c, r) {
  # Heading anchor: lower case, no punctuation, hyphens for spaces.
  s = tolower(heading_text(s))
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == " ") r = r "-"
    else if (c == "-" || c == "_" || c !~ /[[:punct:]]/) r = r c
  }
  return r
}
# --- fences ---
function fence_mark(s) { return match(s, /^[ \t]*(````*|~~~~*)/) ? substr(s, RSTART, RLENGTH) : "" }
function closes(s, open,   t) { t = s; gsub(/^[ \t]+|[ \t]+$/, "", t); return index(t, open) == 1 }
function fenced(s,   mark) {
  # True for each line of a fenced block, its fence lines included.
  if (fopen != "") { if (closes(s, fopen)) fopen = ""; return 1 }
  mark = fence_mark(s)
  if (mark == "") return 0
  sub(/^[ \t]+/, "", mark); fopen = mark; return 1
}
# --- step and lasting code tables ---
function put(s) { out[++m] = s }
function gap() { if (m && out[m] != "") put("") }
function wide(s) { return "<tr><td colspan=\"4\">" s "</td></tr>" }
function flushdesc() { if (desc != "") put(wide(desc)); desc = "" }
function arrow(to) { return " <a class=\"up\" href=\"#" to "\">⤴︎</a>" }
function endtable() {
  if (incode) flushdesc()
  if (instep || incode) { put("</table>"); put("") }
  instep = incode = 0
}
function toc_link(id, label) { return "<a href=\"#" id "\">" inline(label) "</a>" }
function toc_entry(parent, include_children,   j, n, entry) {
  entry = toc_link(toc_h2_id[parent], toc_h2_text[parent])
  if (toc_h2_id[parent] == "steps")
    entry = entry " <b>( <a href=\"#current-step\">Jump to current step</a> )</b>"
  if (include_children) {
    for (j = 1; j <= toc_h3_count; j++)
      if (toc_h3_parent[j] == parent) {
        entry = entry (n++ ? ", " : " (") toc_link(toc_h3_id[j], toc_h3_text[j])
      }
    if (n) entry = "<span class=\"toc-inline\">" entry ")</span>"
  }
  return entry
}
# --- Markdown tables ---
function plain(s) {
  while (match(s, /\]\([^)]*\)/)) s = substr(s, 1, RSTART - 1) substr(s, RSTART + RLENGTH)
  gsub(/<[^>]*>|`|\*\*|\[/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s)
  return s
}
function cells(s, c) { gsub(/\\\|/, "\002", s); return split(s, c, "|") }
function empty_header(s, c, n, k) {
  n = cells(s, c)
  if (n < 3) return 0
  for (k = 2; k < n; k++) if (plain(c[k]) != "") return 0
  return 1
}
function mark_result(s, col,   c, n, i, v, w, r) {
  # Wrap a result word, so that the style colors the word and the left edge of the row.
  n = cells(s, c); v = c[col]
  gsub(/<span class="r-[a-z]+">|<\/span>/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v)
  w = v; gsub(/\*\*/, "", w); sub(/[ \t].*$/, "", w)
  if (w ~ /^(pass|fail|mixed|skip)$/) c[col] = " <span class=\"r-" w "\">" v "</span> "
  r = c[1]
  for (i = 2; i <= n; i++) r = r "|" c[i]
  gsub(/\002/, "\\|", r)
  return r
}
{ sub(/\r$/, ""); line[NR] = $0 }
END {
  # Pass 1: drop the old style block and heading, and turn the Markdown sources into tables.
  for (i = 1; i <= NR; i++) {
    s = line[i]; mark = fence_mark(s)
    if (mark != "") {
      indent = index(mark, substr(mark, length(mark))) - 1
      open = substr(mark, indent + 1)
      if (incode) flushdesc()
      if (instep || incode) { put("<tr><td colspan=\"" (incode ? 4 : 2) "\">"); put("") }
      else indent = 0
      put(substr(s, indent + 1))
      while (++i <= NR) {
        s = line[i]
        if (substr(s, 1, indent) ~ /^ *$/) s = substr(s, indent + 1)
        put(s)
        if (closes(s, open)) break
      }
      if (instep || incode) { put(""); put("</td></tr>") }
      continue
    }
    if (s ~ /^@code /) {
      endtable()
      split(substr(s, 7), f, / *[|] */)
      # The heading above moves into the table; its anchor stays, so links still work.
      while (m && out[m] == "") m--
      id = slug(f[1])
      if (out[m] ~ /^### /) id = slug(out[m--])
      gap()
      put("<table class=\"code\">")
      put("<colgroup><col class=\"h\"><col><col><col></colgroup>")
      put("<tr><th colspan=\"2\"><h3 id=\"" id "\">" inline(f[1]) "</h3></th><th>" inline(f[2]) "</th><th>" inline(f[3]) "</th></tr>")
      incode = 1; desc = ""; nh = 0
      continue
    }
    if (s ~ /^- \[( |x|X|!)\] [0-9]+[a-z]*[.:]? /) {
      endtable()
      c3 = substr(s, 4, 1)
      box = (c3 == " ") ? "☐" : ((c3 == "!") ? "☒" : "☑")
      s = substr(s, 7); p = index(s, " "); num = substr(s, 1, p - 1); sub(/[.:]$/, "", num)
      gap()
      put("<table class=\"step next\">")
      put("<tr><td class=\"n\">" box " " num "</td><td class=\"t\">" inline(substr(s, p + 1)) "</td></tr>")
      instep = 1
      continue
    }
    if ((instep || incode) && s ~ /^(#|<table|<div|---)/) endtable()
    if (incode) {
      if (s == "") continue
      if (s ~ /^- [0-9]+[a-z]*: /) {
        flushdesc(); s = substr(s, 3); p = index(s, ":")
        if (!nh++) put("<tr><th colspan=\"4\">History</th></tr>")
        num = substr(s, 1, p - 1)
        put("<tr><td class=\"h\">" num arrow("step-" num) "</td><td colspan=\"3\">" inline(substr(s, p + 2)) "</td></tr>")
      } else desc = desc (desc == "" ? "" : " ") inline(s)
      continue
    }
    if (instep) {
      sub(/^[ \t]+/, "", s)
      if (s == "") continue
      if (s ~ /^- \.[0-9]+ /) {
        s = substr(s, 3); p = index(s, " ")
        put("<tr><td class=\"s\">" substr(s, 1, p - 1) "</td><td class=\"t\">" inline(substr(s, p + 1)) "</td></tr>")
      } else if (s ~ /^(> *)?⚠/) {
        sub(/^> */, "", s)
        put("<tr><td colspan=\"2\" class=\"warn\">" inline(s) "</td></tr>")
      } else put("<tr><td colspan=\"2\">" inline(s) "</td></tr>")
      continue
    }
    if (s ~ /^\|/ && line[i+1] ~ /^\|[-:| ]+\|?$/ && empty_header(s)) {
      put("<table>")
      for (j = i + 2; j <= NR && line[j] ~ /^\|/; j++) {
        n = cells(line[j], c)
        put("<tr>")
        for (k = 2; k < n; k++) {
          cell = c[k]; gsub(/\002/, "|", cell); sub(/^[ \t]+|[ \t]+$/, "", cell)
          put("<td>" inline(cell) "</td>")
        }
        put("</tr>")
      }
      put("</table>")
      gap()
      i = j - 1
      continue
    }
    if (s ~ /^<table width=/) { print "old step tables found: the file is not changed" > "/dev/stderr"; exit 4 }
    if (s ~ /^<style>/) {
      for (j = i; j < NR && line[j] !~ /<\/style>/; j++) ;
      ours = 0
      for (k = i; k <= j; k++) if (index(line[k], ".step td.n")) ours = 1
      if (ours) { i = j; if (line[i+1] == "") i++; continue }
    }
    if (s == "### Current step") { if (line[i+1] == "") i++; continue }
    if (s == "<div id=\"toc\">") {
      for (j = i + 1; j <= NR && line[j] != "</div>"; j++) ;
      i = j
      while (i < NR && line[i+1] == "") i++
      continue
    }
    if (s ~ /^## +/) {
      toc_h2_count++
      toc_h2_text[toc_h2_count] = heading_text(s)
      toc_h2_id[toc_h2_count] = slug(s)
      current_h2 = toc_h2_count
    } else if (s ~ /^### +/) {
      heading = heading_text(s)
      if (heading != "") {
        toc_h3_count++
        toc_h3_text[toc_h3_count] = heading
        toc_h3_id[toc_h3_count] = slug(s)
        toc_h3_parent[toc_h3_count] = current_h2
      }
    }
    if (match(s, /<h3 id="[^"]+">[^<]*<\/h3>/)) {
      tag = substr(s, RSTART, RLENGTH)
      id = tag; sub(/^<h3 id="/, "", id); sub(/">.*$/, "", id)
      heading = tag; sub(/^.*">/, "", heading); sub(/<\/h3>$/, "", heading)
      toc_h3_count++
      toc_h3_text[toc_h3_count] = heading
      toc_h3_id[toc_h3_count] = id
      toc_h3_parent[toc_h3_count] = current_h2
    }
    put(s)
  }
  endtable()
  while (m && out[m] == "") m--
  for (i = 1; i <= m; i++) if (out[i] ~ /^# /) { title = i; up = slug(out[i]); break }

  split_at = toc_h2_count + 1
  for (i = 1; i <= toc_h2_count; i++)
    if (toc_h2_id[i] ~ /^appendix-/) { split_at = i; break }
  toc_left_count = split_at - 1
  toc_right_count = toc_h2_count - toc_left_count
  toc_rows = (toc_left_count > toc_right_count) ? toc_left_count : toc_right_count
  toc_html = "<div id=\"toc\">\n\n<table>\n"
  for (r = 1; r <= toc_rows; r++) {
    right = toc_left_count + r
    toc_html = toc_html "<tr>\n<td>" (r <= toc_left_count ? toc_entry(r, 0) : "") \
      "</td>\n<td>" (right <= toc_h2_count ? toc_entry(right, 1) : "") "</td>\n</tr>\n"
  }
  toc_html = toc_html "</table>\n\n</div>"

  # Pass 2: mark the named steps, then set each class and anchor from its box.
  nt = split(ENVIRON["TICK"], tick, " ")
  nb = split("☐ ☑ ☒", boxes, " ")
  fopen = ""
  for (i = 1; i <= m; i++) {
    if (fenced(out[i])) continue
    if (out[i] !~ /^<table class="step( [a-z]+)?"( id="step-[0-9a-z]+")?>$/) continue
    row = out[i+1]
    num = match(row, /(☐|☑|☒) [0-9]+[a-z]*/) ? substr(row, RSTART, RLENGTH) : ""
    sub(/^.* /, "", num)
    for (k = 1; k <= nt; k++) {
      split(tick[k] ":", a, ":")
      if (a[1] != num) continue
      for (b = 1; b <= nb; b++)
        if ((p = index(row, boxes[b] " " num "<")))
          row = substr(row, 1, p - 1) (a[2] == "fail" ? "☒" : "☑") substr(row, p + length(boxes[b]))
      found[k] = 1
    }
    for (j = i + 2; j <= m && out[j] != "</table>"; j++) {
      if (!match(out[j], /^<tr( class="[a-z]+")?><td class="s"( id="[^"]*")?>\.[0-9a-z]+</)) continue
      t = substr(out[j], 1, RLENGTH - 1); sub(/^.*>\./, "", t)
      rest = substr(out[j], RLENGTH)
      cls = match(out[j], /^<tr class="[a-z]+"/) ? substr(out[j], 4, RLENGTH - 3) : ""
      # Mark a named part of a step (example: 999.1 or 999.1:fail).
      for (k = 1; k <= nt; k++) {
        split(tick[k] ":", a, ":")
        if (a[1] != num "." t) continue
        cls = " class=\"" (a[2] == "fail" ? "failed" : "done") "\""
        found[k] = 1
      }
      # Anchor each lettered substep, so that a history row can jump to it (example: step-103c).
      anchor = (t ~ /^[a-z]+$/) ? " id=\"step-" num t "\"" : ""
      out[j] = "<tr" cls "><td class=\"s\"" anchor ">." t rest
    }
    # Arrow back to the title, at the right of the numbered row.
    if ((p = index(row, " <a class=\"up\""))) row = substr(row, 1, p - 1) "</td></tr>"
    if (up != "" && (p = index(row, "</td></tr>"))) {
      while ((q = index(substr(row, p + 1), "</td></tr>"))) p += q
      row = substr(row, 1, p - 1) arrow(up) "</td></tr>"
    }
    out[i+1] = row
    if (index(row, "☒")) state = "failed"
    else if (index(row, "☑")) state = "done"
    else if (!current) { state = "current"; current = i }
    else state = "next"
    out[i] = "<table class=\"step " state "\" id=\"step-" num "\">"
    last = i
  }
  for (k = 1; k <= nt; k++) if (!(k in found)) { print "step not found: " tick[k] > "/dev/stderr"; exit 3 }
  if (!current) current = last   # all done: keep the link target

  # Pass 3: color result words and set the first column of each Markdown table.
  fopen = ""
  for (i = 1; i <= m; i++) {
    if (fenced(out[i])) continue
    # Arrow at the right of each section heading. The style draws it, so the heading anchor does not change.
    if (up != "" && out[i] ~ /^## /) { sub(/<a class="up"[^>]*><\/a>$/, "", out[i]); out[i] = out[i] "<a class=\"up\" href=\"#" up "\"></a>" }
    if (out[i] !~ /^\|/ || out[i+1] !~ /^\|[-:| ]+$/) continue
    n = cells(out[i], c); head = plain(c[2]); max = length(head); col = 0
    for (k = 2; k <= n; k++) if (plain(c[k]) == "Result") col = k
    for (j = i + 2; out[j] ~ /^\|/; j++) {
      if (col) out[j] = mark_result(out[j], col)
      cells(out[j], c); t = plain(c[2])
      if (length(t) > max) max = length(t)
    }
    # The Steps column of the sources fits "Findings, no step". Other long text wraps.
    w = (head ~ /^Steps?$/) ? 17 : (max > 32 ? 32 : max) + 2; used[w] = 1
    if (out[i-2] ~ /^<div class="w[0-9]+">$/ && out[i-1] == "") out[i-2] = "<div class=\"w" w "\">"
    else { before[i] = w; after[j-1] = 1 }
    i = j - 1
  }
  style = "<style>\n" ENVIRON["CSS"]
  for (w = 1; w <= 200; w++) if (w in used) style = style "\n.w" w " th:first-child, .w" w " td:first-child { width: " w "ch !important; }"
  style = style "\n</style>"

  # Pass 4: print. The style block goes below the title.
  if (!title) { print style; print ""; if (toc_html != "") { print toc_html; print "" } }
  for (i = 1; i <= m; i++) {
    if (i == current) { print "### Current step"; print "" }
    if (i in before) { print "<div class=\"w" before[i] "\">"; print "" }
    print out[i]
    if (i == title) {
      print ""; print style
      if (toc_html != "") { print ""; print toc_html }
      if (i < m) print ""
      if (out[i+1] == "") i++
      continue
    }
    if (i in after) { print ""; print "</div>"; if (i < m && out[i+1] != "") print "" }
  }
}' "$FILE" > "$TMP" && cat "$TMP" > "$FILE"
STATUS=$?
rm -f "$TMP"
exit $STATUS
