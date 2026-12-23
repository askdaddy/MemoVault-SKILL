# Filter before trace.awk sees an event. Canonical UTC strings sort by time.
function canonical(t,    y,m,d,last) {
    if (t !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9]Z$/) return 0
    y=substr(t,1,4)+0; m=substr(t,6,2)+0; d=substr(t,9,2)+0
    if (m<1 || m>12 || d<1 || substr(t,12,2)+0>23) return 0
    last=days[m]
    if (m==2 && y%4==0 && (y%100!=0 || y%400==0)) last++
    return d<=last
}
BEGIN { split("31 28 31 30 31 30 31 31 30 31 30 31",days," ") }
NF==0 { next }
{
    stamp=substr($1,4)
    if ($1 !~ /^ts=/ || !canonical(stamp)) { bad_time++; next }
    if (stamp>cutoff) { future++; next }
    if (first=="" || stamp<first) first=stamp
    if (last=="" || stamp>last) last=stamp
    if (stamp<=start || stamp>finish) next
    events[$2]++
    if ($2=="event=recall") {
        amount=field("hits")
        # A value beyond exact integer range cannot describe a result list.
        if (amount ~ /^[0-9]+$/ && length(amount)>15) sub(/ hits=[0-9]+/," hits=invalid")
        else if (amount ~ /^[0-9]+$/ && amount+0>0) total++
    }
}
END {
    print "visible_from=" first
    print "visible_to=" last
    print "invalid_timestamps=" bad_time+0
    print "future_timestamps=" future+0
    print "recall_7d=" events["event=recall"]+0
    print "recall_hits_7d=" total+0
    print "recall_hit_rate=" rate(total,events["event=recall"])
    print "read_7d=" events["event=read"]+0
    print "cite_7d=" events["event=cite"]+0
    print "search_7d=" events["event=search"]+0
    print "capture_7d=" events["event=capture"]+0
}
