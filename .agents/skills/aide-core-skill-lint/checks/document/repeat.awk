# Repeated wording (from lint-common.sh). Prints: pairs of files that share a line.
    function flush_file() { infm = 0; fence = 0 }
    function short(f) { sub("^" root "/", "", f); return f }
    FNR == 1 { flush_file(); nfiles++; if ($0 == "---") infm = 1; else infm = 0; if (infm) next }
    infm { if ($0 == "---") infm = 0; next }
    /^[ \t]*(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^[ \t]*#/ { next }
    /^[ \t|:-]*$/ { next }
    {
      raw = $0
      sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "", raw)
      if (length(raw) < 40) next
      s = tolower(raw)
      gsub(/[^a-z0-9 \t]/, " ", s)
      gsub(/[ \t]+/, " ", s)
      sub(/^ /, "", s); sub(/ $/, "", s)
      if (length(s) < 40) next
      n++
      file[n] = FILENAME; ln[n] = FNR; norm[n] = s; ex[n] = substr(raw, 1, 60)
      nw = split(s, w, " ")
      delete seen
      cnt = 0
      for (i = 1; i <= nw; i++) if (!(w[i] in seen)) { seen[w[i]] = 1; cnt++; words[n, cnt] = w[i] }
      wc[n] = cnt
    }
    END {
      checked = n; warn = 0
      # exact groups
      for (i = 1; i <= n; i++) {
        if (!(norm[i] in first)) { first[norm[i]] = i; continue }
        g[norm[i]] = g[norm[i]] " " short(file[i]) ":" ln[i]
        gfile[norm[i]] = gfile[norm[i]] " " file[i]
      }
      for (k in first) if (k in g) {
        i = first[k]
        nf = split(gfile[k] " " file[i], fl, " ")
        diff = 0
        for (a = 1; a <= nf; a++) if (fl[a] != file[i]) diff = 1
        if (!diff) continue
        printf "WARN  same line in%s %s:%d: \"%s\"\n", g[k], short(file[i]), ln[i], ex[i]
        warn++
        dup[k] = 1
      }
      # near-identical pairs, different files, not exact
      for (i = 1; i <= n; i++) {
        delete a_set
        for (x = 1; x <= wc[i]; x++) a_set[words[i, x]] = 1
        for (j = i + 1; j <= n; j++) {
          if (file[i] == file[j] || norm[i] == norm[j]) continue
          lo = wc[i] < wc[j] ? wc[i] : wc[j]; hi = wc[i] < wc[j] ? wc[j] : wc[i]
          if (lo / hi < thr) continue
          inter = 0
          for (x = 1; x <= wc[j]; x++) if (words[j, x] in a_set) inter++
          sim = inter / (wc[i] + wc[j] - inter)
          if (sim >= thr) {
            printf "WARN  near-identical (%.2f) %s:%d and %s:%d: \"%s\"\n", sim, short(file[i]), ln[i], short(file[j]), ln[j], ex[i]
            warn++
          }
        }
      }
      if (verbose) printf "ok    compared %d lines in %d files\n", n, nfiles
      printf "checked=%d fail=0 warn=%d\n", checked, warn
}
