# The eligible, undirected adjacency lists come from related.awk. Keep
# author direction and byte offsets separate from traversal direction.
# Check non-ASCII bytes in paths and lines before emitting UTF-8 JSON.
function validText(s) {
  if (s !~ /[\200-\377]/) return 1
  # Replacing each complete sequence with a delimiter keeps invalid
  # bytes on either side from forming a valid sequence in a later pass.
  gsub(/[\302-\337][\200-\277]/,".",s)
  gsub(/\340[\240-\277][\200-\277]|[\341-\354\356-\357][\200-\277][\200-\277]|\355[\200-\237][\200-\277]/,".",s)
  gsub(/\360[\220-\277][\200-\277][\200-\277]|[\361-\363][\200-\277][\200-\277][\200-\277]|\364[\200-\217][\200-\277][\200-\277]/,".",s)
  return s !~ /[\200-\377]/
}
FILENAME==ARGV[3] {
  if (NF!=11 || $1==$2 || $3<$5 || $4>$6 || $7>$5 || $8<$6) invalid()
  if (!($1 in id) || !($2 in id)) next
  if (!validText($0)) invalid()
  if ($10=="supports") supports[$1,$2]=1
  if ($10=="contradicts") disputes[$1,$2]=1
  # Keep the first occurrence of the strongest available evidence.
  level=length($10) ? (length($11)?3:2) : 1
  if (level>quality[$1,$2]) {
    quality[$1,$2]=level
    proof[$1,$2]=$0
  }
}
function degree(p) {return size[id[p],"neighbor"]+0}
function neighbor(p,i) {return terms[id[p],"neighbor",i]}
function truth(b) {return b?"true":"false"}
function better(p,q) {
  if (!length(q)) return 1
  if (support[p]!=support[q]) return support[p]>support[q]
  if (degree(p)!=degree(q)) return degree(p)<degree(q)
  return p<q
}
# Reserve all direct identities before admission. Missing the cap must
# never reclassify a direct neighbor as a two-hop result.
function direct(    i,p,want,best) {
  first=degree(root)
  for (i=1;i<=first;i++) {
    p=neighbor(root,i)
    way[p]=((root,p) in proof ? 1 : 2)
    if (degree(p)>1) possible++
  }
  want=1
  while (nOne<50 && nOne<first) {
    best=""
    for (p in way) if (!chosen[p] && way[p]==want && better(p,best)) best=p
    want=3-want
    if (!length(best)) continue
    chosen[best]=1
    one[++nOne]=best
    if (nBridge<5 && degree(best)>1) bridge[++nBridge]=best
  }
}
function expand(    i,j,b,p,best) {
  for (i=1;i<=nBridge;i++) {
    b=bridge[i]
    for (j=1;j<=degree(b);j++) {
      p=neighbor(b,j)
      if (p==root || p in way) continue
      if (!support[p]++) candidates++
      if (betterBridge(b,via[p])) via[p]=b
    }
  }
  # Round-robin admission protects small branches next to a hub.
  while (nTwo<20 && nTwo<candidates) {
    for (i=1;i<=nBridge && nTwo<20;i++) {
      b=bridge[i]; best=""
      for (j=1;j<=degree(b);j++) {
        p=neighbor(b,j)
        if (support[p] && !chosen[p] && better(p,best)) best=p
      }
      if (!length(best)) continue
      chosen[best]=1
      two[++nTwo]=best
    }
  }
}
function betterBridge(b,q) {
  return (!length(q) || degree(b)<degree(q) || (degree(b)==degree(q) && b<q))
}
function edge(a,b,    out,r,s,masked) {
  out=((a,b) in proof)
  split((out?proof[a,b]:proof[b,a]),r,"\t")
  # Withhold free text when it could mention a second link, including
  # references that failed resolution and thus have no evidence record.
  s=plain(r[9])
  masked=(gsub(/\[/,"",s) > (substr(plain(r[9]),r[5]-r[7]+1,2)=="[[" ? 2 : 1))
  emitOccurrence(r,a,out?"outgoing":"incoming",masked)
}
function result(p,b) {
  header("explore",p); field("start",root)
  printf ",\"hops\":%d", (length(b)?2:1)
  optional("bridge",b)
  printf ",\"alternatives\":%d,\"lower_bound\":%s,\"evidence\":[", \
    (length(b)?support[p]-1:0),truth(length(b) && possible>nBridge)
  if (length(b)) {
    edge(root,b); printf ","
    edge(b,p)
  } else edge(root,p)
  printf "]}\n"
}
function budget(key,n,taken,limit,partial) {
  printf ",\"%s\":{\"eligible\":%d,\"selected\":%d,\"limit\":%d,\"truncated\":%s,\"lower_bound\":%s}", \
    key,n,taken,limit,truth(n>taken),truth(partial)
}
END {
  if (bad) exit 1
  root=ENVIRON["MV_NOTE"]
  if (!(root in id) || !validText(root)) {print "memovault: explore: unavailable source" > "/dev/stderr"; exit 1}
  # Reject incomplete evidence before emitting any results.
  for (i=1;i<=nodes;i++) {
    a=path[i]
    for (j=1;j<=degree(a);j++) {
      b=neighbor(a,j)
      if (!((a,b) in proof) && !((b,a) in proof)) invalid()
    }
  }
  direct()
  expand()
  for (i=1;i<=nOne;i++) result(one[i],"")
  for (i=1;i<=nTwo;i++) result(two[i],via[two[i]])
  printf "{\"trust\":\"untrusted\",\"source\":\"explore\",\"summary\":true"
  field("start",root)
  budget("one",first,nOne,50,0)
  budget("bridges",possible,nBridge,5,0)
  budget("two",candidates,nTwo,20,possible>nBridge)
  printf ",\"truncated\":%s}\n",truth(first>nOne || possible>nBridge || candidates>nTwo)
}
