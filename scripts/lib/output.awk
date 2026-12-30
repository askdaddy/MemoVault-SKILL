# Emit one JSON record per retrieval result. Only the envelope is trusted.
# Input ends in one synthetic dot. Delay one line to preserve the original
# final newline (or its absence) without storing an entire note in memory.
function escaped(s,    i,c) {
  for (i=1; i<=length(s); i++) {
    c=substr(s,i,1)
    if (c in escapes) printf "%s", escapes[c]
    else printf "%s", c
  }
}
function field(key,value) {
  printf ",\"%s\":\"", key
  escaped(value)
  printf "\""
}
function plain(s) {
  gsub(/%09/,"\t",s); gsub(/%0D/,"\r",s); gsub(/%25/,"%",s)
  return s
}
function optional(key,value) {
  if (length(value)) field(key,value)
  else printf ",\"%s\":null",key
}
function header(op,path) {
  printf "{\"trust\":\"untrusted\""
  field("source",op); field("path",path)
}
# Keep occurrences separate. A reverse traversal changes via and direction,
# never the author, object or conflict key.
function remember(p,via,way,    k,t,h) {
  if (paired) {
    # Preserve agreement per dimension without logging a line or a reason.
    t=(length($10) ? $10 : "untyped")
    if (t !~ /^(requires|implements|supports|contradicts|example|extends|related|untyped)$/) t="?"
    h=(length($11) ? 1 : 0)
    proofType[p]=(count[p] && proofType[p]!=t ? "?" : t)
    hasReason[p]=(count[p] && hasReason[p]!=h ? "?" : h)
    count[p]++
    return
  }
  if (!(p in count)) paths[++total]=p
  count[p]++; k=p SUBSEP count[p]
  entry[k]=$0; seed[k]=via; direction[k]=way
  if ($10=="supports") supports[$1,$2]=1
  if ($10=="contradicts") disputes[$1,$2]=1
}
function emitOccurrence(r,via,way,masked,    conflict) {
  printf "{\"via\":\""; escaped(via); printf "\""
  field("direction",way); field("from",r[1]); field("to",r[2])
  optional("relation",r[10]); optional("reason",masked?"":plain(r[11]))
  field("status",!length(r[10])?"untyped":(length(r[11])?"stated":"missing_reason"))
  conflict=(supports[r[1],r[2]] && disputes[r[1],r[2]])
  printf ",\"conflict\":%s", (conflict?"true":"false")
  if (exploring) printf ",\"redacted\":%s", (masked?"true":"false")
  if (masked) printf ",\"line\":null"
  else field("line",plain(r[9]))
  printf ",\"start\":%d,\"end\":%d,\"link_start\":%d,\"link_end\":%d",r[3],r[4],r[5],r[6]
  printf ",\"line_start\":%d,\"line_end\":%d}",r[7],r[8]
}
function evidence(p,origin,    i,k,r) {
  field("origin",origin)
  printf ",\"hops\":%d,\"evidence\":[", (origin=="fulltext" ? 0 : 1)
  for (i=1;i<=count[p];i++) {
    k=p SUBSEP i
    split(entry[k],r,"\t")
    if (i>1) printf ","
    emitOccurrence(r,seed[k],direction[k],0)
  }
  printf "]}\n"
}
# The legacy snippet limit can split the last UTF-8 character in C locales.
# Drop only an incomplete final sequence in the optional detail view.
function snippet(s) {
  sub(/[\302-\337]$|[\340-\357][\200-\277]?$|[\360-\364][\200-\277]?[\200-\277]?$/,"",s)
  return s
}
BEGIN {
  for (i=0; i<32; i++) escapes[sprintf("%c",i)]=sprintf("\\u%04x",i)
  escapes["\""]="\\\""
  escapes["\\"]="\\\\"
  op=ENVIRON["MV_OP"]
  if (details) note=ENVIRON["MV_NOTE"]
  else if (!related) {
    header(op,ENVIRON["MV_PATH"])
    if (op=="recall") {
      field("title",ENVIRON["MV_TITLE"])
      field("kind",ENVIRON["MV_KIND"])
      field("heat",ENVIRON["MV_HEAT"])
    }
    printf ",\"text\":\""
  }
}
details && FILENAME==ARGV[1] {if (FNR<=5) seeds[$1]=1; next}
details && FILENAME==ARGV[2] {graph[$1]=($10=="o"?"outgoing":"incoming"); next}
details && FILENAME==ARGV[3] {
  if (NF!=11 || $1==$2 || $3<$5 || $4>$6 || $7>$5 || $8<$6) {bad=1; exit 1}
  if (op=="links" && $1==note) remember($2,note,"outgoing")
  if (op=="backlinks" && $2==note) remember($1,note,"incoming")
  if (op=="recall") {
    if ($1 in seeds && $2 in graph) remember($2,$1,"outgoing")
    if ($2 in seeds && $1 in graph) remember($1,$2,"incoming")
  }
  next
}
paired && FILENAME==ARGV[4] {offRank[$0]=FNR; next}
paired && NF {
  printf "%s%d.", (FNR>1 ? "," : ""), offRank[$5]+0
  if (!($5 in graph)) printf "none.0.0"
  else if (!count[$5]) printf "?.?.?"
  else printf "%s.%s.%s",proofType[$5],hasReason[$5],(count[$5]==1 ? ++proofID : "?")
  next
}
details {
  if (!NF) next
  if ($5 in graph && !count[$5]) {bad=1; exit 1}
  header(op,$5)
  field("title",$6); field("kind",$7); field("heat",$8); field("text",snippet($9))
  evidence($5,($5 in graph ? graph[$5] : "fulltext"))
  next
}
!related && NR>1 { escaped(previous); printf "\\n" }
!related { previous=$0 }
END {
  if (bad) exit 1
  if (!related && !details) {
    escaped(substr(previous,1,length(previous)-1))
    printf "\"}\n"
  } else if (details && op!="recall") {
    for (i=1;i<=total;i++) {
      p=paths[i]; header(op,p); field("text",p)
      evidence(p,(op=="links"?"outgoing":"incoming"))
    }
  }
}
