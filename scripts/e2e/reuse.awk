# Compare the entire graph-on display to its recorded vector, including
# order. Graph-off paths absent from the display have only aggregate evidence.
function hex(s,   i,out) {
  for (i=1;i<=length(s);i++) out=out sprintf("%02x",byte[substr(s,i,1)])
  return out
}
BEGIN {
  for (i=1;i<256;i++) byte[sprintf("%c",i)]=i
  q=ENVIRON["MV_QUERY"]
}
FILENAME==ARGV[1] || FILENAME==ARGV[2] {
  if (FNR>k || !/^path=brain\/.*\.md title=.* kind=.* heat=.* snippet=/) {bad=1;exit 1}
  path=substr($0,6); sub(/ title=.*/,"",path)
  if (FILENAME==ARGV[1]) {
    if (path in rank) {bad=1;exit 1}
    rank[path]=++off
    offPaths=offPaths (off>1?",":"") path
    offBytes+=length($0)+1
  } else {
    if (shown[path]++) {bad=1;exit 1}
    position[++on]=rank[path]+0
    if (position[on]) shared++
    paths=paths (on>1?",":"") path
    encoded=encoded (on>1?",":"") hex(path)
    onBytes+=length($0)+1
  }
  next
}
$4=="trace=r." id {
  count++
  if ($2!="event=recall" || $3!="trace_v=1" || $5!="paths=" encoded ||
      $6!="qv=1" || $7!="key=" hex(q) || split($9,a,":")!=12 ||
      a[1]!="obs=2" || a[3]!=version || a[4]!=1 || a[6]!="p1" || a[7]!=k ||
      a[8]!=off+0 || a[9]!="t" || a[10]!=onBytes+0 || a[11]!=offBytes+0) bad=1
  if (!on && (a[12]!="-" || a[5]!="-")) bad=1
  if (on && (split(a[12],v,",")!=on || length(a[5])!=on)) bad=1
  for (i=1;i<=on;i++) {
    if (split(v[i],r,"[.]")!=4 || "r:" r[1]!="r:" position[i]) bad=1
  }
}
END {
  if (bad || count!=1 || (off?offPaths:"-")!=ENVIRON["MV_OFF"]) exit 1
  OFS="\t"; print id,q,k,a[6],(on?paths:"-"),on+0,off+0,shared+0
}
