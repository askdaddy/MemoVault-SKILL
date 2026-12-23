# Input is already time-validated and in ledger order. Association metadata
# occupies a fixed prefix before user-controlled fields.
function rate(n, d) { return d ? int(n * 100 / d) : -1 }

function valid_id(id) { return id ~ /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/ }

function task(id) { sub(/\..*$/, "", id); return "task:" id }

function field(name,    value) {
    if (!match($0, " " name "=")) return ""
    value = substr($0, RSTART + RLENGTH)
    sub(/ [a-z][a-z0-9_]*=.*/, "", value)
    return value
}

# Group the actual token sequence and the lossy historical q independently.
function query_key(pos,    hex,q,i) {
    if ($pos ~ /^qv=/) {
        if ($pos != "qv=1" || $(pos+1) !~ /^key=[0-9a-f]+$/) return ""
        hex = substr($(pos+1), 5)
        if (length(hex) % 2 || hex ~ /^(..)*00/) return ""
        return "exact:" hex
    }
    q = field("q")
    if (q == "") return ""
    hex = ""
    for (i=1; i<=length(q); i++) hex = hex byte[substr(q,i,1)]
    return "legacy:" hex
}

function display(k,    i,j,c,s) {
    s = ""
    for (i=index(k,":")+1; i<=length(k); i+=2) {
        j = substr(k,i,2)
        c = charmap[j]
        if (c ~ /[[:cntrl:]]/) s = s "\\x" j
        else if (c == "\"" || c == "\\") s = s "\\" c
        else s = s c
    }
    return "\"" s "\""
}

function remember_hits(id, value,    n,p,i,key) {
    if (value !~ /^paths=/ || field("q") == "" || field("token_n") !~ /^[0-9]+$/ ||
        $NF !~ /^top=/) return
    n = split(substr(value,7), p, ",")
    if (n != hits+0) return
    for (i=1; i<=n; i++) {
        key = id SUBSEP p[i]
        if (p[i] !~ /^627261696e2f[0-9a-f]+$/ || length(p[i]) % 2 || key in candidate) return
        candidate[key] = 1
    }
    origin[id] = $1
}

# Each kind of action contributes once per direct parent, never per descendant.
function credit(source, action,    k) {
    if (credited[source,action]++) return
    counts[action]++
    k = source_key[source]
    if (k != "") per_key[k,action]++
}

function record_child(id, parent, action, success) {
    if (!valid_id(parent) || ("id:" id) == ("id:" parent) || task(id) != task(parent)) return
    if (!(parent in miss_time) || $1 < miss_time[parent]) return
    from[id] = parent
    kind[id] = action
    found[id] = success
}

BEGIN {
    for (i=1; i<=255; i++) {
        h = sprintf("%02x", i)
        charmap[h] = sprintf("%c", i)
        byte[charmap[h]] = h
    }
    size = split("retry retry_hit search search_hit new append", actions, " ")
}

{
    id = ($3 == "trace_v=1" && $4 ~ /^trace=/) ? substr($4,7) : ""
    if (!valid_id(id)) id = ""
    event = $2
    if (event == "event=read" || event == "event=cite") {
        if ($5 ~ /^path=/ && $6 ~ /^title=/ && id in origin && $1 >= origin[id] &&
            (id SUBSEP substr($5,6)) in candidate) {
            if (event == "event=read") seen_read[id] = 1
            else seen_cite[id] = 1
        }
        next
    }
    if (event != "event=recall" && event != "event=search" && event != "event=capture") next
    if (id != "") attempts[id]++
    if (event != "event=recall") {
        if (id == "" || $5 !~ /^parent=/) next
        parent = substr($5,8)
        if (event == "event=search" && $NF ~ /^hits=[0-9]+$/)
            record_child(id,parent,"search",substr($NF,6)+0 > 0)
        if (event == "event=capture" && $NF ~ /^op=(new|append)$/)
            record_child(id,parent,substr($NF,4),0)
        next
    }

    hits = field("hits")
    if (hits !~ /^[0-9]+$/) { invalid++; next }
    pos = ($3 == "trace_v=1" ? 6 : 3)
    k = query_key(pos)
    if (hits+0 > 0) {
        if (k != "") successes[k]++
        if (id != "" && attempts[id] == 1) remember_hits(id, $5)
    } else {
        misses++
        if (k == "") unkeyed++
        else freq[k]++
        if (id != "" && $5 == "paths=") {
            miss_time[id] = $1
            source_key[id] = k
        }
    }
    if (id != "" && $6 == "qv=1" && $8 ~ /^parent=/)
        record_child(id,substr($8,8),"retry",hits+0 > 0)
}

END {
    # A late collision invalidates all evidence involving that attempt.
    for (id in origin) {
        if (attempts[id] != 1) continue
        tracked++
        reads += seen_read[id]
        cites += seen_cite[id]
    }
    for (id in from) {
        parent = from[id]
        if (attempts[id] != 1 || attempts[parent] != 1) continue
        credit(parent,kind[id])
        followed[parent] = 1
        if (found[id]) {
            credit(parent,kind[id] "_hit")
            recovered[parent] = 1
        }
    }
    # A retry and a search can recover the same parent. Keep the union.
    for (id in miss_time) {
        if (attempts[id] != 1) continue
        tracked_misses++
        if (id in recovered) rescued++
        else if (id in followed) unresolved++
        else unseen++
    }
    for (k in freq) {
        keys++
        m = freq[k]
        if (m > 1) { repeated++; extra += m-1 }
        status = (successes[k] ? "mixed" : (m > 1 ? "persistent" : "single"))
        classes[status]++
        if (!details) continue
        # Two leading sort columns are removed before returning the report.
        printf "%d %s source=%s query=%s misses=%d hits=%d status=%s", m, k,
            (k ~ /^exact:/ ? "exact" : "legacy"), display(k), m, successes[k], status
        for (i=1; i<=size; i++) printf " %s=%d", actions[i], per_key[k,actions[i]]
        print ""
    }
    if (details) exit
    print "tracked_hits_7d=" tracked+0
    print "untracked_hits_7d=" total-tracked
    print "tracked_read_hits_7d=" reads+0
    print "tracked_cite_hits_7d=" cites+0
    print "trace_coverage_rate=" rate(tracked, total)
    print "read_conversion_rate=" rate(reads, tracked)
    print "cite_conversion_rate=" rate(cites, tracked)
    print "miss_7d=" misses+0
    print "miss_unkeyed_7d=" unkeyed+0
    print "miss_invalid_hits_7d=" invalid+0
    print "miss_keys_7d=" keys+0
    print "miss_repeat_keys_7d=" repeated+0
    print "miss_repeat_7d=" extra+0
    print "miss_persistent_keys_7d=" classes["persistent"]+0
    print "miss_mixed_keys_7d=" classes["mixed"]+0
    print "miss_single_keys_7d=" classes["single"]+0
    print "miss_tracked_7d=" tracked_misses+0
    print "miss_recovered_7d=" rescued+0
    print "miss_followed_unrecovered_7d=" unresolved+0
    print "miss_without_followup_7d=" unseen+0
    print "miss_trace_coverage_rate=" rate(tracked_misses, misses)
    print "miss_recovery_rate=" rate(rescued, tracked_misses)
    print "miss_without_followup_rate=" rate(unseen, tracked_misses)
    for (i=1; i<=size; i++) print "miss_" actions[i] "_7d=" counts[actions[i]]+0
}
