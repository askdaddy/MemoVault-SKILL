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

# q and top are free text on older writers. Versioned rows have an
# ordered suffix. A field-shaped word in the query cannot supply hits.
function recall_fields(    pos,i,j,h,t,n) {
    hits=tokens="invalid"; query=""
    pos=($3=="trace_v=1" ? 6 : 3)
    if ($pos ~ /^qv=/) {
        i=pos+3
        if ($pos!="qv=1" || $(pos+1)!~/^key=/ || $(pos+2)!~/^parent=/) return
        if ($i ~ /^obs=/) i++
        if ($i !~ /^q=/ || NF<i+3 || $(NF-2)!~/^token_n=[0-9]+$/ ||
            $(NF-1)!~/^hits=/ || $NF!~/^top=/) return
        query=substr($i,3)
        for (j=i+1;j<NF-2;j++) {
            if ($j ~ /^token_n=/ && $(j+1) ~ /^hits=/ && $(j+2) ~ /^top=/) return
            query=query "_" $j
        }
        h=substr($(NF-1),6)
        t=substr($(NF-2),9)
    } else {
        # Legacy writers also used hits before token_n and omitted top.
        for (i=pos;i<=NF;i++) {
            if ($i ~ /^hits=/) { n++; h=substr($i,6) }
            if ($i ~ /^token_n=/) t=substr($i,9)
        }
        if (n!=1) return
        query=field("q")
    }
    if (t ~ /^[0-9]+$/ && length(t)<=15) tokens=t
    if (h ~ /^[0-9]+$/ && length(h)<=15) {
        sub(/^0+/,"",h)
        hits=(length(h) ? h : "0")
    }
}

fields_only { recall_fields(); print hits "\t" tokens "\t" query; next }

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
    if (value !~ /^paths=/ || query == "" || tokens !~ /^[0-9]+$/ ||
        $NF !~ /^top=/) return
    n = split(substr(value,7), p, ",")
    if (n != hits+0) return
    for (i=1; i<=n; i++) {
        key = id SUBSEP p[i]
        if (p[i] !~ /^627261696e2f[0-9a-f]+$/ || length(p[i]) % 2 || key in candidate) return
        candidate[key] = 1
    }
    origin[id] = $1
    shown[id] = substr(value,7)
}

# Only the fixed slot after a versioned key and parent can carry dimensions.
# Invalid dimensions cannot override independently valid path evidence.
function context(pos,    parts,n) {
    agent = graph = "unknown"
    codes = obs = ""
    if ($pos != "qv=1" || $(pos+1) !~ /^key=/ || $(pos+2) !~ /^parent=/ ||
        $(pos+3) !~ /^obs=[12]:/ || $(pos+4) !~ /^q=/) return
    obs = $(pos+3)
    if (length(obs)>1024+64*(hits+0)) { obs=""; return }
    n = split(obs, parts, ":")
    if (n!=(parts[1]=="obs=1" ? 5 : 12)) { obs=""; return }
    if (parts[2] in allowed) agent = parts[2]
    if (parts[3] ~ /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/) versions++
    if (parts[4] ~ /^[01]$/) graph = parts[4]
    if (graph == "0" && parts[5] ~ /[oi]/) return
    if (parts[5] ~ /^[foi]+$/ && length(parts[5]) == hits+0) codes = parts[5]
}

function direction(list,i,    tag) {
    tag = substr(list,i,1)
    return (tag in directions ? directions[tag] : "unknown")
}

# Unknown legacy lists are counted as a block. Never loop on an unchecked hits field.
function show_positions(list,num,    i) {
    displayed[""] += num
    if (list == "") {
        displayed["origin_unknown_"] += num
        displayed["rank_unknown_"] += num
        return
    }
    if (num > max_rank) max_rank = num
    for (i=1; i<=num; i++) {
        displayed["origin_" direction(list,i) "_"]++
        displayed["rank_" i "_"]++
    }
}

function conversion(group,rd,ct) {
    linked[group]++
    opened[group] += rd
    cited[group] += ct
}

function link_positions(id,a,    p,n,i,rd,ct,path,rank) {
    n = split(shown[id],p,",")
    if (a != "unknown" && !(a in known)) { known[a]=1; agents++ }
    for (i=1; i<=n; i++) {
        path = p[i]
        rd = ((id SUBSEP path) in read_path)
        ct = ((id SUBSEP path) in cite_path)
        rank = (sources[id] == "" ? "unknown" : i)
        conversion("",rd,ct)
        conversion("origin_" direction(sources[id],i) "_",rd,ct)
        conversion("rank_" rank "_",rd,ct)
        if (!ct || a == "unknown") continue
        if (!(path in first_agent)) first_agent[path] = a
        else if (a != first_agent[path] && !shared[path]++) shared_count++
    }
}

function positions(group,    t) {
    t = linked[group]+0
    print group "exposures_7d=" displayed[group]+0
    print group "tracked_exposures_7d=" t
    print group "read_exposures_7d=" opened[group]+0
    print group "cite_exposures_7d=" cited[group]+0
    print group "exposure_read_rate=" rate(opened[group],t)
    print group "exposure_citation_rate=" rate(cited[group],t)
}

function caller(a,    g) {
    g = "agent_" a "_"
    print g "recall_7d=" calls[a]+0
    print g "recall_hits_7d=" returned[a]+0
    print g "tracked_hits_7d=" good[a]+0
    print g "tracked_read_hits_7d=" read_calls[a]+0
    print g "tracked_cite_hits_7d=" cite_calls[a]+0
    print g "miss_7d=" zeros[a]+0
    print g "miss_tracked_7d=" parents[a]+0
    print g "miss_recovered_7d=" wins[a]+0
    print g "miss_followed_unrecovered_7d=" failures[a]+0
    print g "miss_without_followup_7d=" absent[a]+0
}

function dimensions(    i) {
    positions("")
    print "origin_coverage_rate=" rate(displayed[""]-displayed["origin_unknown_"],displayed[""])
    print "shared_paths_7d=" (agents<2 ? -1 : shared_count+0)
    print "graph_enabled_7d=" modes[1]+0
    print "graph_disabled_7d=" modes[0]+0
    print "graph_unknown_7d=" modes["unknown"]+0
    print "version_unknown_7d=" recalls-versions
    for (i=1; i<=4; i++) positions("origin_" labels[i] "_")
    for (i=1; i<=max_rank; i++) positions("rank_" i "_")
    positions("rank_unknown_")
    for (i=1; i<=names; i++) if (calls[hosts[i]]) caller(hosts[i])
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
    names = split("claude pi codex opencode crush gemini cline cursor trae copilot unknown",hosts," ")
    for (i=1; i<=names; i++) allowed[hosts[i]]=1
    split("fulltext outgoing incoming unknown",labels," ")
    directions["f"]="fulltext"
    directions["o"]="outgoing"
    directions["i"]="incoming"
    if (!fields_only) for (i=1; i<=255; i++) {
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
            if (event == "event=read") seen_read[id] = read_path[id,substr($5,6)] = 1
            else seen_cite[id] = cite_path[id,substr($5,6)] = 1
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

    recall_fields()
    pos = ($3 == "trace_v=1" ? 6 : 3)
    context(pos)
    calls[agent]++
    modes[graph]++
    recalls++
    # A later duplicate attempt can invalidate the entire association.
    if (reuse) {
        call_id[recalls]=id
        call_obs[recalls]=obs
        call_agent[recalls]=agent
        call_hits[recalls]=hits
    }
    if (id != "") { host[id] = agent; sources[id] = codes }
    if (hits !~ /^[0-9]+$/) { invalid++; next }
    k = query_key(pos)
    if (reuse && k ~ /^exact:/) keyed[recalls]=1
    if (hits+0 > 0) {
        returned[agent]++
        show_positions(codes,hits+0)
        if (k != "") successes[k]++
        if (id != "" && attempts[id] == 1) remember_hits(id, $5)
    } else {
        zeros[agent]++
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
    if (fields_only) exit
    # A late collision invalidates all evidence involving that attempt.
    for (id in origin) {
        if (attempts[id] != 1) continue
        tracked++
        a = host[id]
        good[a]++
        read_calls[a] += seen_read[id]
        cite_calls[a] += seen_cite[id]
        link_positions(id,a)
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
        a = host[id]
        parents[a]++
        if (id in recovered) { rescued++; wins[a]++ }
        else if (id in followed) { unresolved++; failures[a]++ }
        else { unseen++; absent[a]++ }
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
    dimensions()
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
