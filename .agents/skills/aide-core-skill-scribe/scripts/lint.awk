# lint.awk - source checks for "scribe.sh lint". One fault per line: "line N: RULE text".
# Environment: SC_SKEL expanded skeleton, SC_KIND base kind, SC_LEDGER ledger.tsv or empty.

function err(n, rule, msg) { printf "line %d: %s %s\n", n, rule, substr(msg, 1, 70) }

function fence_of(s,    t) {
	t = s
	sub(/^[ \t]*/, "", t)
	if (match(t, /^(````*|~~~~*)/)) return substr(t, 1, RLENGTH)
	return ""
}

function nospan(s) { gsub(/`[^`]*`/, "code", s); return s }

# pipes(s): count of column separators in a table line.
function pipes(s) { s = nospan(s); gsub(/\\\|/, "", s); return gsub(/\|/, "|", s) }

function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }

# listed(n, spec): 1 if step number n is in a Steps cell such as "1, 3-5".
function listed(n, spec,    part, k, i, lo, hi) {
	k = split(spec, part, /[ ,]+/)
	for (i = 1; i <= k; i++) {
		if (part[i] == n) return 1
		if (part[i] ~ /^[0-9]+-[0-9]+$/) {
			lo = part[i]; sub(/-.*/, "", lo); hi = part[i]; sub(/.*-/, "", hi)
			if (n + 0 >= lo + 0 && n + 0 <= hi + 0) return 1
		}
	}
	return 0
}

function end_block(    body, i, l, sh, here, tag) {
	body = ""
	for (i = 1; i <= bn; i++) body = body block[i] "\n"
	# Two chat messages can hold the same text.
	if (trim(body) != "" && kind != "chat") {
		if (body in seenblock) err(bstart, "DUPLICATE_BLOCK", "same code block as line " seenblock[body])
		else seenblock[body] = bstart
	}
	if (kind != "help") return
	sh = (lang == "" || lang == "sh" || lang == "bash" || lang == "shell" || lang == "console")
	if (!sh) return
	here = ""
	for (i = 1; i <= bn; i++) {
		l = block[i]
		if (here != "") { if (trim(l) == here) here = ""; continue }
		if (l ~ /^[ \t]*#/) continue
		if (l ~ /<[A-Z][A-Z0-9_ -]*>/) err(bstart + i, "SHELL_PLACEHOLDER", l)
		if (l ~ /(^|;|&&|\|\|)[ \t]*set[ \t]+-([a-z]*e|o[ \t]+errexit)/) err(bstart + i, "SET_E", l)
		if (l ~ /(^|;|&&|\|\|)[ \t]*exit([ \t]|;|$)/) err(bstart + i, "BARE_EXIT", l)
		if (match(l, /<<-?[ \t]*['"]?[A-Za-z_]+/)) {
			tag = substr(l, RSTART, RLENGTH)
			sub(/^<<-?[ \t]*['"]?/, "", tag)
			here = tag
		}
	}
	nblk++
	blk_line[nblk] = bstart; blk_step[nblk] = step
	blk_marked[nblk] = (block[1] ~ /^[ \t]*# \(unverified\)/)
}

BEGIN {
	kind = ENVIRON["SC_KIND"]
	skel = ENVIRON["SC_SKEL"]
	while ((getline l < skel) > 0) {
		if (fence_of(l) != "") f = !f
		else if (!f && l ~ /^## /) req[++nreq] = trim(substr(l, 4))
	}
	close(skel)
	lf = ENVIRON["SC_LEDGER"]
	if (lf != "" && kind == "research") {
		while ((getline row < lf) > 0) {
			split(row, a, "\t")
			if (a[1] == "") continue
			url[a[1]] = a[2]; known[a[2]] = 1; ledger = 1
		}
		close(lf)
		ledger = 1
	}
}

{ sub(/\r$/, ""); line[NR] = $0 }

END {
	for (i = 1; i <= NR; i++) {
		s = line[i]
		mark = fence_of(s)
		if (open != "") {
			t = trim(s)
			if (mark != "" && substr(mark, 1, 1) == substr(open, 1, 1) && length(mark) >= length(open) && t == mark) {
				end_block(); open = ""
			} else block[++bn] = substr(s, indent + 1)
			continue
		}
		if (mark != "") {
			open = mark; bstart = i; bn = 0
			match(s, /^[ \t]*/); indent = RLENGTH
			lang = trim(substr(s, indent + length(mark) + 1)); sub(/[ \t].*/, "", lang)
			intable = 0
			continue
		}
		if (s ~ /^<!--.*-->$/) {
			if (s == "<!-- sources:begin -->") { insrc = 1; havemark = 1 }
			if (s == "<!-- sources:end -->") insrc = 0
			continue
		}
		if (s ~ /^## /) { cur = trim(substr(s, 4)); hname[++nh] = cur; step = "" }
		if (s ~ /TODO:/) err(i, "TODO", s)
		if (nospan(s) ~ /\{\{[^}]*\}\}/) err(i, "PLACEHOLDER", s)
		if (kind == "help" && s ~ /<[A-Z][A-Z0-9_ -]*>/) err(i, "SHELL_PLACEHOLDER", s)
		# Job mentions: every "job N" outside code must be followed by ", Title" or ": Title"
		# of at least 3 words, so the reader sees what the job is and not only its number.
		if (kind != "chat") {
			jx = nospan(s); jl = tolower(jx)
			while (match(jl, /(^|[^a-z])jobs? #?[0-9]+/)) {
				jrest = substr(jx, RSTART + RLENGTH)
				jl = substr(jl, RSTART + RLENGTH); jx = jrest
				# The title is the text after the separator up to the next . ; : ( ) or the line end.
				jt = ""
				if (jrest ~ /^[,:] +[A-Za-z]/) { jt = substr(jrest, 3); sub(/[.;:()].*/, "", jt) }
				if (split(trim(jt), jw, /[ \t]+/) < 3 || trim(jt) == "")
					err(i, "JOB_TITLE", "job number needs \", Title\" of 3 to 7 words: " trim(substr(s, 1, 40)))
			}
		}
		if (s ~ /^- \[[ xX!]\] [0-9]+[a-z]?[.:]? /) {
			step = substr(s, 7); sub(/[.: ].*/, "", step)
			if (step in seenstep) err(i, "DUPLICATE_STEP", "step " step " is also on line " seenstep[step])
			else seenstep[step] = i
		}

		if (s ~ /^[ \t]*\|/) {
			t = trim(s); sub(/^\|/, "", t); sub(/\|$/, "", t)
			n = pipes(t)
			if (!intable) { intable = 1; tcols = n; delete head; split(nospan(s), head, "|") }
			else if (n != tcols) err(i, "TABLE", "column count " (n + 1) " differs from header " (tcols + 1))
			if (cur == "Sources" && s !~ /^[ \t]*\|[ \t|:-]+$/) {
				split(s, c, "|")
				if (trim(c[2]) != "Steps") sources = sources " " trim(c[2])
			}
		} else intable = 0

		if (kind != "chat" && !insrc && s !~ /^[ \t]*(\||#|>?[ \t]*$)/) {
			t = trim(s)
			sub(/^([-*+]|[0-9]+\.)[ \t]+(\[[ xX!]\][ \t]+)?/, "", t)
			sub(/^[0-9]+[a-z]?[.:]?[ \t]+/, "", t)
			if (split(t, w, /[ \t]+/) >= 8) {
				if (t in seenline) err(i, "DUPLICATE_LINE", "same text as line " seenline[t])
				else seenline[t] = i
			}
		}

		if (!ledger) continue
		if (insrc) {
			if (s ~ /^\| *S[0-9]+ *\|/) {
				k = split(s, p, "|"); id = trim(p[2]); u = trim(p[k - 1])
				inblock[id] = 1
				if (id in url && url[id] != u) err(i, "SOURCES", id " has a URL that differs from the ledger")
			}
			continue
		}
		r = s
		while (match(r, /https?:\/\/[^] \t|)>"<,;`]+/)) {
			u = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH)
			sub(/[.:!?]+$/, "", u); v = u; sub(/\/$/, "", v)
			if (!(u in known) && !(v in known) && !((v "/") in known)) err(i, "URL_NOT_IN_LEDGER", u)
		}
		r = s
		has = 0
		while (match(r, /\[S[0-9]+\]/)) {
			id = substr(r, RSTART + 1, RLENGTH - 2); has = 1
			if (!(id in url)) err(i, "UNKNOWN_ID", id)
			r = substr(r, RSTART + RLENGTH)
		}
		if (cur == "Answer" || cur == "Findings" || cur == "Comparison") {
			if (has || s ~ /^#/ || s ~ /^[ \t|:-]+$/ || s ~ /\(unverified\)/ || s ~ /TODO:/ || length(s) < 25) continue
			if (s ~ /^\|/ && line[i + 1] ~ /^[ \t]*\|?[ \t]*:?-+/) continue
			err(i, "UNCITED", s)
		}
	}
	if (open != "") err(bstart, "FENCE", "code fence is not closed")
	for (j = 1; j <= nblk; j++)
		if (!blk_marked[j] && !(blk_step[j] != "" && listed(blk_step[j], sources)))
			err(blk_line[j], "UNSOURCED_BLOCK", "no source for this step and no # (unverified)")
	pos = 0
	for (k = 1; k <= nreq; k++) {
		f = 0
		for (m = pos + 1; m <= nh; m++) if (hname[m] == req[k]) { f = m; break }
		if (!f) err(0, "SECTION", "missing or out of order: " req[k]); else pos = f
	}
	if (ledger) {
		if (!havemark) err(0, "SOURCES", "sources:begin/end markers not found")
		for (id in url) if (!(id in inblock)) err(0, "SOURCES", id " is in the ledger but not in the Sources table")
		for (id in inblock) if (!(id in url)) err(0, "SOURCES", id " is in the Sources table but not in the ledger")
	}
}
