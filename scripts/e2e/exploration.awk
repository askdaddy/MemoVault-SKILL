# Loaded after compare.awk. Read only verified, canonical results. The
# existing graph, judgments and rank lists are independent of the explorer.
FILENAME==ARGV[8] || FILENAME==ARGV[9] {
  side=(FILENAME==ARGV[8]?"base":"candidate")
  if (missing[side]) reject()
  if ($1=="unsupported" && NF==1 && FNR==1) {missing[side]=1; next}
  if ($1=="entry" && NF==2) {
    if (active || !($2 in ids) || ids[$2]!=++entries[side]) reject()
    active=ids[$2]; next
  }
  if (!active) reject()
  if ($1=="summary" && NF==2 && $2~/^[01]$/) {
    clipped[side,active]=$2; active=0; next
  }
  if (NF!=6 || $1!="result" || !($2 in ids) || $3!~/^[12]$/ || $5!~/^[0-9]+$/ || $6!~/^[01]$/) reject()
  target=ids[$2]
  if (position[side,active,target]) reject()
  if ($3==1) {
    if (!linked[active,target] || $4!="-" || levelCount[side,active,2]) reject()
  } else {
    if (!($4 in ids)) reject()
    bridge=ids[$4]
    if (active==target || linked[active,target] || !linked[active,bridge] || !linked[bridge,target]) reject()
    middle[side,active,target]=bridge
    multiple[side,active,target]=($5>0)
  }
  position[side,active,target]=++shown[side,active]
  result[side,active,$3,++levelCount[side,active,$3]]=target
}
# Explicit exploration does not include the seed. Compare it separately
# with the single-keyword probe, whose first position is normally the seed.
function coverageByDepth(side,k,    i,j,p,gain,loss,firstHits,secondHits,checked,trunc,exact,prior,seen,edges,counted) {
  for (i=1;i<=n;i++) {
    trunc+=clipped[side,i]
    counted=(shown[side,i]<k?shown[side,i]:k)
    seen+=counted
    edges+=counted+(counted>levelCount[side,i,1]?counted-levelCount[side,i,1]:0)
    for (j=1;j<=n;j++) {
      if (!linked[i,j] && !second[i,j]) continue
      p=at(position[side,i,j],k)
      prior=at(rank[(side=="base"?2:4),"n" i,j],k)
      gain+=(p && !prior); loss+=(!p && prior)
      if (!p) continue
      if (linked[i,j]) firstHits++
      else secondHits++
      checked+=(linked[i,j]?1:2)
    }
  }
  for (i=1;i<=paths;i++) {
    p=at(position[side,startNode[i],endNode[i]],k)
    exact+=(p && middle[side,startNode[i],endNode[i]]==viaNode[i])
  }
  if (firstHits+secondHits!=seen || checked!=edges) reject()
  printf "exploration=%s k=%d one=%s two=%s gained=%d lost=%d net=%d verified_edges=%s verified_paths=%s expected_paths=%s truncated=%s\n", \
    side,k,ratio(firstHits,one),ratio(secondHits,two),gain,loss,gain-loss,ratio(checked,edges),ratio(firstHits+secondHits,seen),ratio(exact,paths),ratio(trunc,n)
}
function role(q,j) {
  return (!j?"empty":label[q,j]==2?"accepted":label[q,j]==3?"optional":label[q,j]==4?"distractor":"unjudged")
}
# The trial is a projection of observed results. Never use a label to pick
# a seed, a bridge, an insertion or a replacement. Keep all direct matches
# and reverse-only seats. The only replaceable seats are outgoing neighbors.
function simulate(q,    i,j,a,b,s,r,ns,seeds,slot,old,limit,admitted,used,bridges,budget,chosen,pool,size,skipPath,via,t,clamp,order) {
  limit=hits[4,q]+0
  for (i=1;i<=limit;i++) {
    j=onList[q,i]
    if (rank[3,q,j] && ns<5) seeds[++ns]=j
    rank[5,q,j]=i
  }
  if (!ns && limit) reject()
  if (limit<5) slot=limit+1
  else for (i=2;i<=5;i++) {
    j=onList[q,i]
    if (rank[3,q,j]) continue
    for (s=1;s<=ns;s++) if (edge[seeds[s],j]) slot=i
  }
  for (r=1;r<=50;r++) for (s=1;s<=ns;s++) {
    a=seeds[s]; b=result["candidate",a,1,r]
    if (!b || rank[3,q,b] || used[b]++) continue
    if (budget>=50) {clamp=1; continue}
    budget++
    if (degree[b]<2) continue
    if (bridges<5) {admitted[b]=1; bridges++}
    else clamp=1
  }
  for (r=1;r<=20;r++) for (s=1;s<=ns;s++) {
    a=seeds[s]; t=result["candidate",a,2,r]
    if (!t || chosen[t] || rank[3,q,t]) continue
    b=middle["candidate",a,t]
    if (!admitted[b]) continue
    skipPath=0
    for (i=1;i<=ns;i++) if (linked[seeds[i],t]) skipPath=1
    if (skipPath) continue
    if (size>=20) {clamp=1; continue}
    chosen[t]=a; pool[++size]=t
  }
  for (s=1;s<=ns;s++) if (clipped["candidate",seeds[s]]) clamp=1
  if (hits[3,q]>5) clamp=1
  printf "trial=%s seeds=%d first=%d bridges=%d second=%d truncated=%d\n",q,ns,budget,bridges,size,clamp
  if (size && slot) {
    old=onList[q,slot]; t=pool[1]; a=chosen[t]
    if (old) {
      for (i=6;i<=limit;i++) rank[5,q,onList[q,i]]=i+1
      rank[5,q,old]=6
    }
    rank[5,q,t]=slot; limit++
    via=middle["candidate",a,t]
    printf "insertion=%s rank=%d seed=n%d via=n%d added=n%d added_role=%s replaced=%s replaced_role=%s\n", \
      q,slot,a,via,t,role(q,t),(old?"n" old:"-"),role(q,old)
    # Classify after selection. One observed route can be a lower bound.
    stratum[q,1]=(hits[3,q]==1?"single_match":"multiple_matches")
    stratum[q,2]=(degree[via]<=5?"bridge_degree_le5":"bridge_degree_gt5")
    stratum[q,3]=(multiple["candidate",a,t]?"multiple_routes":"single_observed_route")
    # Never create gaps to circumvent the top-five quota.
    if (limit>=5) for (i=2;i<=size;i++) rank[5,q,pool[i]]=++limit
  }
  hits[5,q]=limit
  for (j=1;j<=n;j++) if (rank[5,q,j]) order[rank[5,q,j]]=j
  for (i=1;i<=limit;i++) {
    if (!order[i]) reject()
    ordered[5,q]=ordered[5,q] (i>1?",":"") "n" order[i]
  }
  printf "case=%s group=trial arm=%s order=%s\n",q,arm[5],(limit?ordered[5,q]:"-")
}
function impact(k,    i,j,q,l,r,gained,lost,direct,noise,unjudged,winner,before,after,g,cases,gains,losses) {
  for (i=1;i<=nq;i++) {
    q="q" i
    if (skip(q)) continue
    delta(4,5,q,k)
    before=after=winner=0
    for (j=1;j<=n;j++) {
      l=at(rank[4,q,j],k); r=at(rank[5,q,j],k)
      if (l && !r && rank[3,q,j]) direct++
      if (!l && r) winner=j
      if (label[q,j]!=2) continue
      before+=(l>0); after+=(r>0)
      gained+=(!l && r); lost+=(l && !r)
    }
    if (before>after && winner) {
      noise+=(label[q,winner]==4)
      unjudged+=(!label[q,winner])
    }
    if (stratum[q,1]!="") for (j=1;j<=3;j++) {
      g=stratum[q,j]
      cases[g]++
      gains[g]+=(after>before); losses[g]+=(after<before)
    }
  }
  printf "impact=%s k=%d accepted_gains=%d accepted_losses=%d net=%d direct_losses=%d distractor_displacements=%d unjudged_displacements=%d\n", \
    arm[5],k,gained,lost,gained-lost,direct,noise,unjudged
  for (j=1;j<=6;j++) {
    g=groups[j]
    printf "stratum=%s k=%d inserted_cases=%d improved=%s declined=%s\n",g,k,cases[g],ratio(gains[g],cases[g]),ratio(losses[g],cases[g])
  }
}
function queryTrial(    i,k,q,same) {
  arm[5]="candidate-trial"
  split("single_match multiple_matches bridge_degree_le5 bridge_degree_gt5 single_observed_route multiple_routes",groups," ")
  for (i=1;i<=n+nq;i++) {
    q=(i<=n?"n" i:"q" (i-n))
    if (ordered[1,q]==ordered[3,q] && ordered[2,q]==ordered[4,q]) same++
    if (i<=n || skip(q)) continue
    simulate(q)
  }
  printf "unchanged=off_and_on matched=%s\n",ratio(same,n+nq)
  for (i=1;i<=5;i++) {
    k=depth[i]
    relevance(5,k); impact(k)
  }
}
END {
  if (bad || active || !n) exit 1
  for (m=1;m<=2;m++) {
    side=(m==1?"base":"candidate")
    if (missing[side]) {
      printf "capability=two_hop arm=%s status=unavailable reason=not_implemented\n",side
      continue
    }
    if (entries[side]!=n) reject()
    printf "capability=two_hop arm=%s status=measured entries=%d cases=%d\n",side,n,paths
    for (i=1;i<=5;i++) coverageByDepth(side,depth[i])
  }
  if (!missing["candidate"]) queryTrial()
}
