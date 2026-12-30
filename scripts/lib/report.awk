# Both formats consume the same ordered, aggregate-only records. Keys come
# from trace.awk and window.awk, never from queries, paths or trace IDs.
BEGIN { FS="="; w="current" }
$0=="---" { w="previous"; next }
NF!=2 { next }
$1 ~ /^(visible_from|visible_to|invalid_timestamps|future_timestamps)$/ {
    info[$1]=$2; next
}
{
    block="metrics"
    key=$1
    if (reuse && key ~ /^(cohorts|moves|signals|evidence)[.]/) {
        split(key,parts,"[.]")
        block=parts[1] "." parts[2]
        key=parts[3]
    } else if (key ~ /^(origin|rank|agent)_/ && key !~ /^rank_(up|down|same)_/) {
        split(key,parts,"_")
        if (parts[1]=="rank") block="ranks." parts[2]
        else if (key=="origin_coverage_rate") block="metrics"
        else if (parts[1]==group) block="groups." parts[2]
        else next
        if (block!="metrics") sub(/^[^_]+_[^_]+_/,"",key)
    }
    if (block!="metrics" && !seen[w,block]++) blocks[w,++nb[w]]=block
    order[w,block,++nk[w,block]]=key
    value[w,block,key]=$2+0
}

# Only fixed enums, canonical timestamps, and numbers reach the serializer.
function begin_object(key) {
    if (json) {
        if (key!="") printf "%s\"%s\":",sep[depth],key
        printf "{"
    }
    depth++
    sep[depth]=""
    path[depth]=path[depth-1] (key=="" ? "" : key ".")
}
function close_object() {
    if (json) printf "}"
    depth--
    sep[depth]=","
}
function emit(key,v,kind,    flat) {
    if (json) {
        printf "%s\"%s\":",sep[depth],key
        if (kind=="string") printf "\"%s\"",v
        else if (kind=="null") printf "null"
        else printf "%.0f",v
        sep[depth]=","
    } else {
        flat=path[depth] key
        sub(/\.metrics\./,".",flat)
        if (kind=="null") v="unavailable"
        printf "%s=%s\n", flat, v
    }
}
function metric(k,v,reason) {
    if (reason!="") {
        emit(k,0,"null")
        emit(k "_reason",reason,"string")
    } else emit(k,v)
}
function ratio(win,section,name,numerator,denominator,    n,d) {
    n=value[win,section,numerator]
    d=value[win,section,denominator]
    metric(name,(d ? int(n*100/d) : 0),(d ? "" : "empty_denominator"))
}
function missing(win,section,k,v) {
    if (k~/^(on_bytes|off_bytes|byte_delta)_7d$/)
        return (value[win,section,"byte_pairs_7d"] ? "" : "no_comparable_bytes")
    if (v>=0) return ""
    if (v==-2) return "no_item_evidence"
    if (v==-3) return "no_matched_outcome"
    return (k=="shared_paths_7d" ? "insufficient_callers" : "empty_denominator")
}
function metrics(win,section,    i,k,v,why) {
    for (i=1; i<=nk[win,section]; i++) {
        k=order[win,section,i]
        v=value[win,section,k]
        metric(k,v,missing(win,section,k,v))
    }
    if (group=="agent" && section ~ /^groups[.]/) {
        ratio(win,section,"recall_hit_rate","recall_hits_7d","recall_7d")
        ratio(win,section,"trace_coverage_rate","tracked_hits_7d","recall_hits_7d")
        ratio(win,section,"read_conversion_rate","tracked_read_hits_7d","tracked_hits_7d")
        ratio(win,section,"cite_conversion_rate","tracked_cite_hits_7d","tracked_hits_7d")
        ratio(win,section,"miss_trace_coverage_rate","miss_tracked_7d","miss_7d")
        ratio(win,section,"miss_recovery_rate","miss_recovered_7d","miss_tracked_7d")
        ratio(win,section,"miss_without_followup_rate","miss_without_followup_7d","miss_tracked_7d")
    }
}
function groups(win,which,    i,b) {
    begin_object(which)
    for (i=1; i<=nb[win]; i++) {
        b=blocks[win,i]
        if (index(b,which ".")!=1) continue
        begin_object(substr(b,length(which)+2))
        metrics(win,b)
        close_object()
    }
    close_object()
}
function window(win,left,right) {
    begin_object(win)
    emit("start_exclusive",left,"string")
    emit("end_inclusive",right,"string")
    begin_object("metrics")
    metrics(win,"metrics")
    close_object()
    groups(win,"ranks")
    if (group!="") groups(win,"groups")
    if (reuse) {
        groups(win,"cohorts")
        groups(win,"moves")
        groups(win,"evidence")
        groups(win,"signals")
    }
    close_object()
}
function differences(    i,k,c,p,why,unit) {
    begin_object("delta")
    for (i=1; i<=nk["current","metrics"]; i++) {
        k=order["current","metrics",i]
        c=value["current","metrics",k]
        p=value["previous","metrics",k]
        why=""
        if (missing("current","metrics",k,c) || missing("previous","metrics",k,p)) why="undefined_window"
        else if (info["visible_from"]=="" || info["visible_from"]>boundary) why="no_previous_evidence"
        else if (k ~ /^(shared_paths_|graph_enabled_|graph_disabled_|exposure_|origin_coverage_)/ &&
                 (value["current","metrics","graph_unknown_7d"] || value["previous","metrics","graph_unknown_7d"]))
            why="incomplete_metadata"
        unit=(k ~ /_rate$/ ? "percentage_points" : "count")
        metric(k,c-p,why)
        emit(k "_unit",unit,"string")
    }
    close_object()
}
END {
    begin_object("")
    emit("schema_version",1)
    emit("status","readable","string")
    if (reuse) emit("report","reuse","string")
    emit("observed_at",now,"string")
    emit("visible_from",info["visible_from"],info["visible_from"]=="" ? "null" : "string")
    emit("visible_to",info["visible_to"],info["visible_to"]=="" ? "null" : "string")
    emit("coverage","visible_records_only","string")
    emit("invalid_timestamps",info["invalid_timestamps"])
    emit("future_timestamps",info["future_timestamps"])
    if (group!="") emit("group_by",group,"string")
    window("current",boundary,now)
    if (compare) {
        window("previous",earliest,boundary)
        differences()
    }
    close_object()
    if (json) print ""
}
