# All identifiers printed here are generated locally. Never print a query,
# path, label, snippet or a diagnostic derived from a note.
BEGIN {
  FS="\t"
  split("base-off base-on candidate-off candidate-on",arm," ")
  split("1 3 5 10 100",depth," ")
}
function reject() { bad=1; exit 1 }
function ratio(x,d) { return d ? (x+0) "/" d : "unavailable" }
function at(r,k) { return r>0 && r<=k ? r : 0 }
function resolve(s) { return s in ids ? ids[s] : names["t:" s]+0 }

FILENAME==ARGV[1] {
  if ($1=="node") {
    if ($2 in ids || NF!=5) reject()
    ids[$2]=++n
    split($2,p,"/"); domain[n]=p[2]
    title="t:" $3
    if (title in names) names[title]=0
    else names[title]=n
    raw[n]=$4
    # Do not use tag values which simply give away a note identity.
    leak[tolower($2)]=leak[tolower($3)]=1
    stem=$2; sub(/^.*\//,"",stem); sub(/\.md$/,"",stem)
    leak[tolower(stem)]=1
    aliases=$5; gsub(/^\[|\]$/,"",aliases)
    count=split(aliases,items,",")
    for (j=1;j<=count;j++) {
      gsub(/^[ \t"\047]+|[ \t"\047]+$/,"",items[j])
      leak[tolower(items[j])]=1
    }
  } else if ($1=="edge" && ($2 in ids) && ($3 in ids)) {
    from=ids[$2]; to=ids[$3]
    if (from!=to) {
      edge[from,to]=1
      linked[from,to]=linked[to,from]=1
    }
  }
  next
}
FILENAME==ARGV[2] {
  nq++; q="q" nq
  text="text:" $1
  negative[q]=($2=="-")
  for (col=2;col<=4;col++) {
    if ($col=="-") continue
    count=split($col,items,",")
    for (j=1;j<=count;j++) {
      id=resolve(items[j])
      if (!id) {invalid[q]=1; continue}
      if (label[q,id] && label[q,id]!=col) inconsistent[q]=1
      label[q,id]=col
    }
  }
  # Normalize target lists independently of title/path spelling and order.
  if (invalid[q]) {unresolved++; next}
  signature=targets=""
  for (j=1;j<=n;j++) {
    signature=signature (label[q,j]+0)
    if (label[q,j]==2) targets=targets "," j
  }
  # Different answer sets may be independent tasks for the same text.
  query[q]=length(text) ":" text targets
  if (inconsistent[q]) conflict[query[q]]=1
  if (text in polarity && negative[q]!=polarity[text]) mixed[text]=1
  polarity[text]=negative[q]; wording[q]=text
  if (query[q] in first) {
    if (definition[query[q]]!=signature) conflict[query[q]]=1
    else duplicate[q]=1
  } else {
    first[query[q]]=q; definition[query[q]]=signature
  }
  next
}
FILENAME==ARGV[3] {
  a=resolve($2); b=resolve($3)
  if ($1=="explain" && NF==5 && edge[a,b] && length($4) && length($5)) explanations++
  else if ($1=="path" && NF==4 && linked[a,b] && linked[b,resolve($4)] && a!=resolve($4) && !linked[a,resolve($4)]) paths++
  else if ($1=="draft" && NF==5) {
    drafts++; d="d" drafts
    raw[d]=$4; domain[d]=$3; gold[d]=resolve($5)
    if ($5!="-" && !gold[d]) reject()
  } else reject()
  next
}
{
  m=(FILENAME==ARGV[4] ? 1 : 3)+($3=="on")
  q=$2
  if (finished[m,q] || ($3!="on" && $3!="off")) reject()
  if ($1=="rank") {
    if (!($4 in ids)) reject()
    j=ids[$4]
    if (rank[m,q,j]) reject()
    pos=++hits[m,q]
    rank[m,q,j]=pos
    ordered[m,q]=ordered[m,q] (pos>1?",":"") "n" j
  } else if ($1=="end" && hits[m,q]+0==$4) finished[m,q]=1
  else reject()
}

function structure(    i,j,k,x,h,t,groups,largest,isolated,noin,mutual,crossEdges) {
  for (i=1;i<=n;i++) {
    for (j=1;j<=n;j++) {
      if (!linked[i,j]) continue
      neighbor[i,++degree[i]]=j
      one++
      if (edge[i,j]) {
        forward++; incoming[j]++
        if (edge[j,i]) mutual++
        if (domain[i]!=domain[j]) crossEdges++
      }
      if (domain[i]!=domain[j]) cross++
    }
  }
  for (i=1;i<=n;i++) {
    if (!degree[i]) isolated++
    if (!incoming[i]) noin++
    for (j=1;j<=degree[i];j++) {
      x=neighbor[i,j]
      for (k=1;k<=degree[x];k++) {
        t=neighbor[x,k]
        if (t!=i && !linked[i,t] && !second[i,t]) {second[i,t]=1; two++}
      }
    }
    if (visited[i]) continue
    groups++; queue[1]=i; visited[i]=1; t=1
    for (h=1;h<=t;h++) {
      x=queue[h]
      for (j=1;j<=degree[x];j++) {
        k=neighbor[x,j]
        if (!visited[k]) {visited[k]=1; queue[++t]=k}
      }
    }
    if (t>largest) largest=t
  }
  printf "nodes=%d directed=%d pairs=%d mutual=%d cross_edges=%d isolated=%d no_incoming=%d components=%d largest=%d one_hop=%d two_hop=%d\n",n,forward,one/2,mutual/2,crossEdges,isolated,noin,groups,largest,one,two
}

function entry(m,k,    i,j,q,r,f,b,c,s,ft,bt,ct,st,top,found) {
  for (i=1;i<=n;i++) {
    q="n" i
    r=at(rank[m,q,i],k)
    top+=(r==1)
    f=b=c=s=ft=bt=ct=st=0
    for (j=1;j<=n;j++) {
      if (!linked[i,j] && !second[i,j]) continue
      found=(at(rank[m,q,j],k)>0)
      if (second[i,j]) {st++; s+=found; continue}
      if (edge[i,j]) {ft++; f+=found} else {bt++; b+=found}
      if (domain[i]!=domain[j]) {ct++; c+=found}
    }
    printf "entry=%s arm=%s k=%d rank=%d forward=%s reverse=%s cross=%s two=%s\n",q,arm[m],k,r,ratio(f,ft),ratio(b,bt),ratio(c,ct),ratio(s,st)
    tf[m,k]+=f; tb[m,k]+=b; tc[m,k]+=c; ts[m,k]+=s
  }
  printf "coverage=%s k=%d first=%s forward=%s reverse=%s one=%s cross=%s two=%s\n",arm[m],k,ratio(top,n),ratio(tf[m,k],forward),ratio(tb[m,k],one-forward),ratio(tf[m,k]+tb[m,k],one),ratio(tc[m,k],cross),ratio(ts[m,k],two)
}

function disputed(q) { return conflict[query[q]] || mixed[wording[q]] }
function skip(q) { return invalid[q] || duplicate[q] || disputed(q) }
function relevance(m,k,    i,j,q,r,best,yes,no,hit,rr,wrong,extra,noise) {
  for (i=1;i<=nq;i++) {
    q="q" i
    if (skip(q)) continue
    if (negative[q]) {no++; wrong+=(hits[m,q]>0); continue}
    yes++; best=0
    for (j=1;j<=n;j++) {
      r=at(rank[m,q,j],k)
      if (!r) continue
      if (label[q,j]==2 && (!best || r<best)) best=r
      if (label[q,j]==3) extra++
      if (label[q,j]==4) noise++
    }
    if (best) {hit++; rr+=1/best}
  }
  printf "ranking=%s k=%d hit=%s mrr=%s false_returns=%s optional=%d distractors=%d\n",arm[m],k,ratio(hit,yes),(yes?sprintf("%.6f",rr/yes):"unavailable"),ratio(wrong,no),extra,noise
}

function delta(a,b,q,k,    j,l,r,change) {
  for (j=1;j<=n;j++) {
    l=at(rank[a,q,j],k); r=at(rank[b,q,j],k)
    if (l==r) continue
    change=(!l?"gained":(!r?"lost":(l>r?"improved":"declined")))
    printf "change=%s from=%s to=%s case=%s k=%d target=n%d before=%d after=%d\n",change,arm[a],arm[b],q,k,j,l,r
  }
}

function rankings(    i,j,m,q,r,k,excluded,rep,reason) {
  for (i=1;i<=nq;i++) {
    q="q" i
    if (duplicate[q]) for (m=1;m<=4;m++)
      if (ordered[m,q]!=ordered[m,first[query[q]]]) conflict[query[q]]=1
  }
  for (i=1;i<=n+nq;i++) {
    q=(i<=n?"n" i:"q" (i-n))
    reason=(i<=n?"entry":(invalid[q]?"unresolved":(disputed(q)?"conflict":(duplicate[q]?"duplicate":(negative[q]?"negative":"positive")))))
    if (i>n && !skip(q)) {
      for (j=1;j<=n;j++) if (label[q,j])
        printf "judgment=%s target=n%d role=%s\n",q,j,(label[q,j]==2?"accepted":(label[q,j]==3?"optional":"distractor"))
    }
    if (reason=="conflict") excluded++
    if (reason=="duplicate") rep++
    for (m=1;m<=4;m++) {
      if (!finished[m,q]) reject()
      if (i<=n && (m==1 || m==3) && (hits[m,q]!=1 || rank[m,q,i]!=1)) reject()
      printf "case=%s group=%s arm=%s order=%s\n",q,reason,arm[m],(hits[m,q]?ordered[m,q]:"-")
    }
    if (i>n && skip(q)) continue
    for (r=1;r<=5;r++) {
      k=depth[r]
      delta(1,2,q,k); delta(3,4,q,k)
      delta(1,3,q,k); delta(2,4,q,k)
    }
  }
  printf "queries=%d duplicate=%d unresolved=%d conflicting_rows=%d\n",nq,rep,unresolved,excluded
  for (m=1;m<=4;m++) for (r=1;r<=5;r++) {
    entry(m,depth[r]); relevance(m,depth[r])
  }
}

# Structural baselines only. Neither text nor the hidden edge is a feature.
function tags(i,    j,x,v,t) {
  v=raw[i]; gsub(/^\[|\]$/,"",v)
  x=split(v,t,",")
  for (j=1;j<=x;j++) {
    v=tolower(t[j]); gsub(/^[ \t"']+|[ \t"']+$/,"",v)
    if (v=="" || leak[v] || tag[i,v]) continue
    tag[i,v]=1; term[i,++nt[i]]=v
  }
}
function score(a,b,hide,method,    j,x,h,u,t,g,left,right) {
  if (method!="graph") {
    for (j=1;j<=nt[a];j++) if (tag[b,term[a,j]]) h++
    u=nt[a]+nt[b]-h
    t=(u?h/u:0)
  }
  if (method!="tags") {
    # Project away both directions of a--hide for BOTH feature sets.
    h=0
    for (j=1;j<=degree[a];j++) {
      x=neighbor[a,j]
      if (x!=hide && linked[b,x]) h++
    }
    left=degree[a]-1; right=degree[b]-(b==hide)
    u=left+right-h
    g=(u?h/u:0)
  }
  return method=="tags"?t:(method=="graph"?g:(g+t)/2)
}

function discovery(method,    i,j,k,h,x,best,worst,truth,above,tied,r,c,empty,total,zero) {
  for (i=1;i<=n;i++) for (j=1;j<=degree[i];j++) {
    h=neighbor[i,j]; total++
    truth=score(i,h,h,method)
    above=tied=0
    for (k=1;k<=n;k++) {
      if (k==i || (k!=h && linked[i,k])) continue
      x=score(i,k,h,method)
      if (x>truth) above++
      else if (x>0 && x==truth) tied++
    }
    if (!truth) zero++
    if (!truth && !above) empty++
    best=truth?above+1:0; worst=truth?above+tied:0
    printf "hidden=%s source=n%d target=n%d best=%d worst=%d\n",method,i,h,best,worst
    for (r=3;r<=5;r+=2) {
      for (c=0;c<=1;c++) {
        if (c && domain[i]==domain[h]) continue
        lo[method,r,c]+=(at(worst,r)>0)
        hi[method,r,c]+=(at(best,r)>0)
      }
    }
  }
  for (r=3;r<=5;r+=2)
    printf "discovery=%s k=%d worst=%s best=%s cross_worst=%s cross_best=%s empty=%d zero_target=%d\n",method,r,ratio(lo[method,r,0],total),ratio(hi[method,r,0],total),ratio(lo[method,r,1],cross),ratio(hi[method,r,1],cross),empty,zero
}

function cold(    i,j,k,d,x,truth,r,better,tied,shown,yes,no,errors,empty,slots,hit,strict,isCross,crossCount,crossHit) {
  for (i=1;i<=drafts;i++) {
    d="d" i; tags(d)
    truth=gold[d]?score(d,gold[d],0,"tags"):0
    better=tied=shown=strict=0
    for (j=1;j<=n;j++) {
      x=score(d,j,0,"tags")
      if (x<=0) continue
      shown++
      if (x>truth || (x==truth && j<gold[d])) better++
      if (x>truth) strict++
      if (x==truth) tied++
    }
    if (!shown) empty++
    if (!gold[d]) {no++; errors+=(shown>0)}
    else yes++
    r=truth?better+1:0
    isCross=(gold[d] && domain[d]!=domain[gold[d]])
    crossCount+=isCross
    for (k=3;k<=5;k+=2) {
      hit[k]+=(at(r,k)>0)
      if (isCross) crossHit[k]+=(at(r,k)>0)
    }
    slots+=(shown>3?3:shown)
    printf "draft=%s rank=%d positive=%d ties=%d best=%d worst=%d displayed3=%d\n",d,r,(gold[d]>0),tied,(truth?strict+1:0),(truth?strict+tied:0),(shown>3?3:shown)
  }
  printf "draft_cross3=%s draft_cross5=%s\n",ratio(crossHit[3],crossCount),ratio(crossHit[5],crossCount)
  printf "drafts=tags top3=%s top5=%s precision3=%s displayed_precision=%s abstained=%s false_returns=%s\n",ratio(hit[3],yes),ratio(hit[5],yes),ratio(hit[3],3*drafts),ratio(hit[3],slots),ratio(empty,drafts),ratio(errors,no)
}

END {
  if (bad || !n) exit 1
  structure()
  rankings()
  for (i=1;i<=n;i++) tags(i)
  discovery("tags"); discovery("graph"); discovery("equal")
  cold()
  printf "capability=related status=unavailable reason=not_implemented hidden=%d drafts=%d\n",one,drafts
  printf "capability=explain status=unavailable reason=not_implemented cases=%d\n",explanations
  printf "capability=two_hop status=unavailable reason=not_implemented cases=%d\n",paths
}
