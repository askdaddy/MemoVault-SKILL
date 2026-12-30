# Check the exact JSONL contract against a separate scan, including source
# bytes. Consume fields in order so quoted examples cannot impersonate data.
BEGIN {
  entry=ENVIRON["MV_ENTRY"]
  for (i=1;i<32;i++) esc[sprintf("%c",i)]=sprintf("\\u%04x",i)
  esc["\\"]="\\\\"; esc["\""]="\\\""
}
function fail() {bad=1; exit 1}
function json(s,    i,v,c) {
  for (i=1;i<=length(s);i++) {
    c=substr(s,i,1)
    v=v ((c in esc)?esc[c]:c)
  }
  return "\"" v "\""
}
function plain(s) {
  gsub(/%09/,"\t",s); gsub(/%0D/,"\r",s); gsub(/%25/,"%",s)
  return s
}
function bool(x) {return x?"true":"false"}
function take(s) {
  if (index(rest,s)!=1) fail()
  rest=substr(rest,length(s)+1)
}
function note(    k) {
  if (!match(rest,/^"([^"\\]|\\.)*"/)) fail()
  k=substr(rest,1,RLENGTH)
  if (!(k in names)) fail()
  take(k)
  return names[k]
}
FILENAME==ARGV[1] {
  if ($1=="node") {
    names[json($2)]=$2
    nodes[$2]=1
  } else if ($1=="edge" && ($2 in nodes) && ($3 in nodes)) {
    if (!(($2,$3) in adjacent)) {
      adjacent[$2,$3]=adjacent[$3,$2]=1
      degree[$2]++; degree[$3]++
    }
    authored[$2,$3]=1
  }
  next
}
FILENAME==ARGV[2] {
  if (NF!=11) fail()
  if (!(($1,$2) in authored)) next
  if ($10=="supports") yes[$1,$2]=1
  if ($10=="contradicts") no[$1,$2]=1
  strength=1+(length($10)>0)+(length($11)>0)
  if (strength>quality[$1,$2]) {
    proof[$1,$2]=$0
    quality[$1,$2]=strength
  }
  next
}
function checkEdge(a,b,    forward,f,t,r,file,s,off,rc,masked,after) {
  forward=((a,b) in authored)
  f=forward?a:b; t=forward?b:a
  if (split(proof[f,t],r,"\t")!=11) fail()
  file=ENVIRON["MV_ROOT"] "/" f
  off=0
  while ((rc=(getline s < file))>0 && off<r[7]) off+=length(s)+1
  close(file)
  sub(/\r$/,"",s)
  if (rc<=0 || off!=r[7] || off+length(s)!=r[8] || s!=plain(r[9]) ||
      r[5]<off || r[3]<=r[5] || r[4]<=r[3] || r[4]>=r[6] || r[6]>r[8] ||
      substr(s,r[5]-off+1,1)!="[") fail()
  after=substr(s,r[5]-off+2)
  sub(/^\[/,"",after)
  masked=(index(substr(s,1,r[5]-off),"[") || index(after,"["))
  take("{\"via\":" json(a) ",\"direction\":" json(forward?"outgoing":"incoming"))
  take(",\"from\":" json(f) ",\"to\":" json(t))
  take(",\"relation\":" (length(r[10])?json(r[10]):"null"))
  take(",\"reason\":" (!masked && length(r[11])?json(plain(r[11])):"null"))
  take(",\"status\":" json(length(r[11])?"stated":(length(r[10])?"missing_reason":"untyped")))
  take(",\"conflict\":" bool(yes[f,t] && no[f,t]) ",\"redacted\":" bool(masked))
  take(",\"line\":" (masked?"null":json(s)))
  take(",\"start\":" r[3] ",\"end\":" r[4] ",\"link_start\":" r[5] ",\"link_end\":" r[6])
  take(",\"line_start\":" r[7] ",\"line_end\":" r[8] "}")
}
function stage(key,n,used,cap,partial) {
  # The one-hop cap can hide an otherwise eligible bridge.
  if (key!="bridges" && used!=(n>cap?cap:n)) fail()
  take(",\"" key "\":{\"eligible\":" (n+0) ",\"selected\":" (used+0) ",\"limit\":" cap)
  take(",\"truncated\":" bool(n>used) ",\"lower_bound\":" bool(partial) "}")
}
function checkBridges(    b,p) {
  for (b in nodes) if ((entry,b) in adjacent && degree[b]>1) possible++
  for (b in expanded) {
    for (p in nodes) {
      if (p!=entry && !((entry,p) in adjacent) && (b,p) in adjacent) {
        if (!support[p]++) pool++
      }
    }
  }
  partial=(possible>used)
  ready=1
}
{
  if (done || !(entry in nodes)) fail()
  rest=$0
  take("{\"trust\":\"untrusted\",\"source\":\"explore\",")
  if (index(rest,"\"summary\":true,")==1) {
    if (!ready) checkBridges()
    take("\"summary\":true,\"start\":" json(entry))
    stage("one",degree[entry],one,50,0)
    stage("bridges",possible,used,5,0)
    stage("two",pool,two,20,partial)
    cut=(degree[entry]>one || partial || pool>two)
    take(",\"truncated\":" bool(cut) "}")
    if (length(rest)) fail()
    print "summary\t" (cut+0)
    done=1; next
  }
  take("\"path\":")
  p=note()
  if (p==entry || seen[p]++) fail()
  take(",\"start\":" json(entry))
  if ((entry,p) in adjacent) {
    if (ready) fail()
    one++
    if (degree[p]>1 && used<5) {expanded[p]=1; used++}
    take(",\"hops\":1,\"bridge\":null,\"alternatives\":0,\"lower_bound\":false,\"evidence\":[")
    checkEdge(entry,p)
    print "result\t" p "\t1\t-\t0\t0"
  } else {
    if (!ready) checkBridges()
    two++
    take(",\"hops\":2,\"bridge\":")
    b=note()
    if (!(b in expanded) || !((b,p) in adjacent) || !support[p]) fail()
    take(",\"alternatives\":" (support[p]-1) ",\"lower_bound\":" bool(partial) ",\"evidence\":[")
    checkEdge(entry,b); take(","); checkEdge(b,p)
    print "result\t" p "\t2\t" b "\t" (support[p]-1) "\t" (partial+0)
  }
  if (rest!="]}") fail()
}
END {if (bad || !done) exit 1}
