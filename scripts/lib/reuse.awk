# Loaded only for observe --reuse, after the window filter and before trace.
# No current related/explore/feedback command emits item-level outcomes.
# An explicit offline record must bind both events to one attempt and item.
$2 ~ /^event=(related|explore|feedback)$/ {
    channel=substr($2,7)
    if ($3!="evidence_v=1" || NF!=6 || $4!~/^trace=/ || !valid_id(substr($4,7)) ||
        $5!~/^item=[1-9][0-9]*$/ || length($5)>11 || $6!~/^action=/) next
    item=channel SUBSEP $4 SUBSEP $5
    action=substr($6,8)
    if (action=="shown") {
        signal_type[item]=channel
        shown_at[item]=$1
        presentations[item]++
    } else if ((channel=="related" && action~/^(adopted|declined)$/) ||
               (channel=="explore" && action~/^(used|unused)$/) ||
               (channel=="feedback" && action~/^(positive|negative|unrated)$/)) {
        if (item in shown_at && $1>=shown_at[item]) {
            if (item in outcome && outcome[item]!=action) disputed[item]=1
            outcome[item]=action
        }
    } else next
    signal_rows[channel]++
    next
}

function signals(    item,c,s,i,n,types,den,num) {
    for (item in signal_type) {
        if (presentations[item]!=1) continue
        c=signal_type[item]
        signal_shown[c]++
        if (!(item in outcome) || disputed[item]) continue
        signal_resolved[c]++
        if (outcome[item]~/^(adopted|used|positive|negative)$/) signal_used[c]++
    }
    n=split("related explore feedback",types," ")
    for (i=1;i<=n;i++) {
        c=types[i]
        s="signals." c "."
        den=signal_resolved[c]+0
        num=signal_used[c]+0
        print s "shown_7d=" signal_shown[c]+0
        print s "resolved_7d=" den
        print s "matched_7d=" num
        print s "conversion_rate=" (!signal_rows[c] ? -2 : (!den ? -3 : rate(num,den)))
    }
}

function bounded(n) { return length(n)<=6 && n~/^(0|[1-9][0-9]*)$/ }
function valid_bytes(n,h) {
    return length(n)<=12 && (h ? n~/^[1-9][0-9]*$/ && n+0>=h : n=="0")
}

# All public names consist of validated dimensions or fixed categories.
function bump(name,amount) {
    sums[name]+=amount
    breakdown[cohort,name]+=amount
}

function detail(section,ct,rd) {
    if (!(section in detail_seen)) detail_order[++detail_count]=section
    detail_seen[section]++
    detail_cites[section]+=ct
    detail_reads[section]+=rd
}

function classify(id,tag,ct,rd,part,    way,rel,why,local_id,hop) {
    way=direction(tag,1)
    rel=part[2]; why=part[3]; local_id=part[4]
    hop=(tag=="f" ? 0 : (tag~/^[oi]$/ ? 1 : "unknown"))
    if (hop==0) {
        if (rel!="none" || why!="0" || local_id!="0") rel=why="unknown"
    } else {
        if (rel!~/^(requires|implements|supports|contradicts|example|extends|related|untyped)$/) rel="unknown"
        if (why!~/^[01]$/ || (rel=="untyped" && why==1)) why="unknown"
        if (!bounded(local_id) || !local_id || proof_count[id,local_id]!=1)
            bump("evidence_id_unknown",1)
    }
    detail("evidence." way "_h" hop "_" rel "_reason" why,ct,rd)
}

# Validate the entire permutation before giving any credit. A partial
# reference can still establish a rank, but never establish displacement.
function compare_positions(id,n,m,limit,vec,list,    p,j,a,b,r,common,partial,possible,rd,ct,any,added,linked_added,kind,tag,move) {
    if (!n) return vec=="-"
    # Policy p1 always protects one seed at the head. Below K every
    # graph-off hit must fit among the potentially shared positions.
    if (substr(list,1,1)~/^[oi]$/) return 0
    if (split(vec,a,",")!=n || split(shown[id],p,",")!=n) return 0
    for (j=1;j<=n;j++) {
        if (split(a[j],b,"[.]")!=4) return 0
        if (bounded(b[4]) && b[4]+0) proof_count[id,b[4]]++
        r=b[1]
        if (r=="?") {
            partial=1
            if (substr(list,j,1)!~/^[oi]$/) possible++
            continue
        }
        if (!bounded(r) || r+0>m) return 0
        if (r+0) {
            if (off_seen[id,r]++ || substr(list,j,1)~/^[oi]$/) return 0
            common++
        } else if ((j==1 || substr(list,j,1)=="f") && m<limit) return 0
    }
    if (n<limit && common+possible<m) return 0
    if (!partial) {
        bump("complete_pairs",1)
        bump("displaced",m-common)
        bump("filled",n-m)
    } else bump("partial_pairs",1)
    for (j=1;j<=n;j++) {
        split(a[j],b,"[.]")
        r=b[1]
        tag=substr(list,j,1)
        rd=((id SUBSEP p[j]) in read_path)
        ct=((id SUBSEP p[j]) in cite_path)
        classify(id,tag,ct,rd,b)
        if (r=="?") { bump("missing_ranks",1); continue }
        bump("comparable_exposures",1)
        bump("comparable_reads",rd)
        bump("comparable_cites",ct)
        if (!rd && !ct) bump("display_only",1)
        if (rd && !ct) bump("read_only",1)
        if (ct && !rd) bump("direct_cites",1)
        if (ct) any=1
        detail("moves.off" r "_on" j,ct,rd)
        if (r+0) {
            move=(r+0>j ? "up" : (r+0<j ? "down" : "same"))
            bump("common",1)
            bump("rank_" move,1)
            bump("cited_rank_" move,ct)
        } else {
            kind=(tag=="f" ? "fulltext" : (tag~/^[oi]$/ ? "graph" : "unknown"))
            bump("added_exposures",1)
            bump("added_cites",ct)
            bump(kind "_added_cites",ct)
            if (ct) {
                added=1
                if (kind=="graph") linked_added=1
            }
        }
    }
    bump("cited_attempts",any+0)
    bump("added_attempts",added+0)
    bump("graph_added_attempts",linked_added+0)
    return 1
}

function paired_call(row,    id,n,x,version,policy,limit,fmt,m,list) {
    id=call_id[row]
    n=call_hits[row]
    split(call_obs[row],x,":")
    version=(length(x[3])<=23 && x[3]~/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/ ? x[3] : "unknown")
    gsub(/[.]/,"_",version)
    policy=(x[1]=="obs=2" && x[6]=="p1" ? "p1" : "unknown")
    limit=(policy=="p1" && bounded(x[7]) && x[7]+0 ? x[7] : "unknown")
    fmt=(policy=="p1" && x[9]~/^[tje]$/ ? x[9] : "unknown")
    cohort="v" version "_" policy "_k" limit "_" fmt "_" call_agent[row]
    if (!cohorts[cohort]++) cohort_order[++cohort_count]=cohort
    if (n=="invalid") { bump("invalid_results",1); return }
    if (n+0) {
        bump("hits",1)
        if (id in origin && attempts[id]==1) {
            bump("tracked_hits",1)
            bump("tracked_cited_positions",tracked_cites[id])
        }
    }
    if (x[1]!="obs=2") { bump("unpaired",1); return }
    if (id=="" || attempts[id]!=1 || (n+0 ? !(id in origin) : !(id in miss_time))) {
        bump("untracked_pairs",1); return
    }
    if (policy=="unknown" || version=="unknown" || limit=="unknown") {
        bump("unknown_policy_or_version_or_k",1); return
    }
    m=x[8]
    list=sources[id]
    if (!keyed[row] || x[4]!="1" || n+0>limit+0 || !bounded(m) || m+0>n+0 ||
        ((m+0==0)!=(n+0==0)) || (!n && x[5]!="-") ||
        !compare_positions(id,n+0,m+0,limit+0,x[12],list)) {
        bump("invalid_pairs",1); return
    }
    bump("paired_calls",1)
    if (n+0) bump("paired_hits",1)
    else bump("complete_pairs",1)
    bump("on_positions",n+0)
    bump("off_positions",m+0)
    if (fmt=="unknown" || !valid_bytes(x[10],n+0) || !valid_bytes(x[11],m+0)) {
        bump("missing_bytes",1); return
    }
    bump("byte_pairs",1)
    bump("on_bytes",x[10]+0)
    bump("off_bytes",x[11]+0)
    bump("byte_delta",x[10]-x[11])
}

function totals(    i,j,n,keys,c,s) {
    n=split("invalid_results unpaired untracked_pairs unknown_policy_or_version_or_k " \
            "invalid_pairs paired_calls paired_hits complete_pairs partial_pairs missing_ranks " \
            "evidence_id_unknown on_positions off_positions comparable_exposures " \
            "comparable_reads comparable_cites display_only read_only direct_cites common " \
            "rank_up rank_down rank_same cited_rank_up cited_rank_down cited_rank_same " \
            "added_exposures displaced filled added_cites graph_added_cites " \
            "fulltext_added_cites unknown_added_cites cited_attempts added_attempts " \
            "graph_added_attempts byte_pairs missing_bytes on_bytes off_bytes byte_delta",keys," ")
    for (i=1;i<=n;i++) printf "%s_7d=%.0f\n",keys[i],sums[keys[i]]
    print "known_origins_7d=" displayed[""]-displayed["origin_unknown_"]
    print "comparable_exposure_coverage_rate=" rate(sums["comparable_exposures"],displayed[""])
    print "paired_hit_coverage_rate=" rate(sums["paired_hits"],total)
    print "comparable_cite_coverage_rate=" rate(sums["comparable_cites"],sums["tracked_cited_positions"])
    print "added_cite_rate=" rate(sums["added_cites"],sums["comparable_cites"])
    print "graph_added_cite_rate=" rate(sums["graph_added_cites"],sums["comparable_cites"])
    print "added_attempt_rate=" rate(sums["added_attempts"],sums["cited_attempts"])
    n=split("hits tracked_hits tracked_cited_positions paired_calls paired_hits " \
            "comparable_exposures comparable_reads comparable_cites added_exposures added_cites " \
            "graph_added_cites fulltext_added_cites unknown_added_cites displaced byte_pairs " \
            "on_bytes off_bytes byte_delta",keys," ")
    for (i=1;i<=cohort_count;i++) {
        c=cohort_order[i]
        s="cohorts." c "."
        print s "recall_7d=" cohorts[c]
        for (j=1;j<=n;j++) printf "%s%s_7d=%.0f\n",s,keys[j],breakdown[c,keys[j]]
    }
    for (j=1;j<=detail_count;j++) {
        s=detail_order[j]
        print s ".exposures_7d=" detail_seen[s]
        print s ".read_exposures_7d=" detail_reads[s]
        print s ".cite_exposures_7d=" detail_cites[s]
    }
}
END {
    for (path in cite_path) {
        split(path,identity,SUBSEP)
        tracked_cites[identity[1]]++
    }
    for (row=1;row<=recalls;row++) paired_call(row)
    totals()
    signals()
}
