# Input is already time-validated and in ledger order. Read the fixed prefix
# only: free-form titles and snippets may themselves contain field names.
function rate(n, d) { return d ? int(n * 100 / d) : -1 }

function valid_path(p) {
    # Hex-encoded "brain/" prefix. Force string comparison for all-digit paths.
    return p ~ /^627261696e2f[0-9a-f]+$/ && length(p) % 2 == 0
}

$3 == "trace_v=1" && $4 ~ /^trace=[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/ {
    id = substr($4, 7)
    if ($2 == "event=recall") {
        # A later collision must also invalidate earlier reads and citations.
        if (++attempts[id] != 1 || $5 !~ /^paths=/) next
        if ($6 !~ /^q=/ || $7 !~ /^token_n=/ || $8 !~ /^hits=[1-9][0-9]*$/ || $9 !~ /^top=/) next
        n = split(substr($5, 7), paths, ",")
        if (n != substr($8, 6) + 0) next
        for (i = 1; i <= n; i++) {
            key = id SUBSEP paths[i]
            if (!valid_path(paths[i]) || key in candidate) next
            candidate[key] = 1
        }
        origin[id] = $1
    } else if (($2 == "event=read" || $2 == "event=cite") && $5 ~ /^path=/ &&
               $6 ~ /^title=/ && id in origin && $1 >= origin[id] &&
               (id SUBSEP substr($5, 6)) in candidate) {
        if ($2 == "event=read") seen_read[id] = 1
        else seen_cite[id] = 1
    }
}

END {
    for (id in origin) {
        if (attempts[id] != 1) continue
        tracked++
        reads += seen_read[id]
        cites += seen_cite[id]
    }
    print "tracked_hits_7d=" tracked+0
    print "untracked_hits_7d=" total-tracked
    print "tracked_read_hits_7d=" reads+0
    print "tracked_cite_hits_7d=" cites+0
    print "trace_coverage_rate=" rate(tracked, total)
    print "read_conversion_rate=" rate(reads, tracked)
    print "cite_conversion_rate=" rate(cites, tracked)
}
