# Loaded after value.awk. Assignments and reasons remain in the private
# input files. Never echo an input label, reviewer ID, reason or path.
{
  r=(FILENAME==ARGV[4]?1:(FILENAME==ARGV[5]?2:3))
  if (NF!=7 || $1!=batch || !token($2) || $3!~/^(link|help)$/ || !token($4) ||
      $5!~/^(high|useful|weak|irrelevant|misleading|unknown)$/ ||
      ($6!="-" && ($6!~/^(0|[1-9][0-9]*)$/ || length($6)>7)) || $7!~/[^[:space:]]/ ||
      (r in judge && judge[r]!=$4) || ($4 in role && role[$4]!=r) || ((r,$2,$3) in grade)) reject()
  judge[r]=$4; role[$4]=r; grade[r,$2,$3]=$5; returned[$2]=1
  if ($6!="-") timeSpent[$2,$3]+=$6
  else noTime[$2,$3]=1
  work[$3]++
  if ($6=="-") missingTime[$3]++
  else seconds[$3]+=$6
}
function ratio(n,d) {return d ? (n+0) "/" d : "unavailable(empty_denominator)"}
function verdicts(axis,    j,u,x,y,z,g,both,agree,ruled,knownCount) {
  for (j=1;j<=items;j++) {
    u=code[item[j]]
    x=grade[1,u,axis]; y=grade[2,u,axis]; z=grade[3,u,axis]
    if (z && (!x || !y || x==y)) reject()
    g="unknown"
    if (x && y) {
      both++
      if (x==y) { agree++; g=x }
      else if (z) { ruled++; g=z }
    }
    if (g!="unknown") knownCount++
    state[item[j]]=(g=="high" || g=="useful" ? "useful" : g)
  }
  printf "review=%s items=%d paired=%d agreement=%s disagreement=%s adjudicated=%d resolved=%d judgments=%d seconds=%s missing_time=%d\n", \
    axis,items,both,ratio(agree,both),ratio(both-agree,both),ruled,knownCount,work[axis], \
    (!work[axis] || missingTime[axis]?"unavailable":seconds[axis]+0),missingTime[axis]
}
function stats(axis,slice,budget,a,n,shown,empty,u,h,q,hits,di,pa,unique,time,    d) {
  d=(budget=="fixed"?3*n:shown)
  printf "axis=%s slice=%s budget=%s arm=%s trials=%d shown=%d hit=%s useful=%s upper=%s known=%s pending=%d misleading=%s misleading_upper=%s abstain=%s directions=%d pairs=%d review_items=%d seconds=%s\n", \
    axis,slice,budget,a,n,shown,ratio(hits,n),ratio(u,d),ratio(u+q,d),ratio(shown-q,shown),q, \
    ratio(h,shown),ratio(h+q,shown),ratio(empty,n),di,pa,unique,time
}
function accumulate(axis,slice,budget,mtr,fam,freq,keys,
                    z,t,m,a,b,j,i,f,s,v,k,p,g,other,limit,hit,dirs,pairs,used,sources) {
  for (z=1;z<=trials;z++) {
    t=trial[z]
    if (!group[t,slice]) continue
    mtr["trials"]++; i=intent[t]; f=family[i]; s=src[t]
    if (!sources[s]++) mtr["sources"]++
    m=(count["A",t]<count["B",t]?count["A",t]:count["B",t])
    for (b=1;b<=2;b++) {
      a=arms[b]; other=arms[3-b]
      limit=(budget=="equal"?m:count[a,t])
      mtr[a,"shown"]+=limit; mtr[a,"empty"]+=(!limit); hit=0
      for (j=1;j<=limit;j++) {
        v=ordered[a,t,j]; k=i SUBSEP s SUBSEP v; g=state[k]
        if (!used[a,k]++) {
          mtr[a,"distinct"]++
          if (noTime[code[k],axis] || !grade[1,code[k],axis] || !grade[2,code[k],axis]) mtr[a,"incomplete"]=1
          mtr[a,"cost"]+=timeSpent[code[k],axis]
        }
        if (g=="useful") {
          hit=1; mtr[a,"useful"]++; fam[f]+=(b==1?-1:1)
          if (!dirs[a,s,v]++) mtr[a,"directions"]++
          p=(s<v?s SUBSEP v:v SUBSEP s)
          if (!pairs[a,p]++) mtr[a,"pairs"]++
        } else if (g=="misleading") mtr[a,"misleading"]++
        else if (g=="unknown") { mtr[a,"unknown"]++; freq[a,k]++; keys[k]=1 }
        if (!position[other,t,v] || position[other,t,v]>(budget=="equal"?m:3)) {
          if (g=="useful") { if (b==1) mtr["lost"]++; else mtr["gained"]++ }
          if (slice=="all" && budget!="fixed")
            printf "change=%s axis=%s budget=%s trial=%d item=%s state=%s\n",(b==1?"out":"in"),axis,budget,z,code[k],g
        }
      }
      mtr[a,"hits"]+=hit
    }
  }
}
# Each unknown is a single latent judgment shared across all its positions.
# Cancel its weights before taking bounds, including for unequal denominators.
function compare(axis,slice,budget,    mtr,fam,freq,keys,n,nsrc,a,b,shown,u,h,q,
                 k,f,lo,hi,dp,dh,harm,delta,w,largest,base) {
  accumulate(axis,slice,budget,mtr,fam,freq,keys)
  n=mtr["trials"]; nsrc=mtr["sources"]
  if (!n && slice!="holdout") return
  for (b=1;b<=2;b++) {
    a=arms[b]; shown[a]=mtr[a,"shown"]
    u[a]=mtr[a,"useful"]; h[a]=mtr[a,"misleading"]; q[a]=mtr[a,"unknown"]
    stats(axis,slice,budget,a,n,shown[a],mtr[a,"empty"],u[a],h[a],q[a],mtr[a,"hits"], \
      mtr[a,"directions"],mtr[a,"pairs"],mtr[a,"distinct"], \
      (!mtr[a,"distinct"] || mtr[a,"incomplete"]?"unavailable":mtr[a,"cost"]+0))
  }
  base=u["B"]-u["A"]; lo=hi=base; harm=h["B"]-h["A"]
  dp=u["B"]*shown["A"]-u["A"]*shown["B"]
  dh=h["B"]*shown["A"]-h["A"]*shown["B"]
  for (k in keys) {
    delta=freq["B",k]-freq["A",k]
    if (delta<0) { lo+=delta; fam[family[request[k]]]+=delta }
    else { hi+=delta; harm+=delta }
    w=freq["B",k]*shown["A"]-freq["A",k]*shown["B"]
    if (w<0) dp+=w
    else dh+=w
  }
  for (f in fam) if (fam[f]>largest) largest=fam[f]
  printf "delta=%s slice=%s budget=%s gained=%d lost=%d net=%d low=%d high=%d per100=%s directions_per100_sources=%s\n", \
    axis,slice,budget,mtr["gained"],mtr["lost"],base,lo,hi,(n?sprintf("%.2f",100*base/n):"unavailable(empty_denominator)"), \
    (nsrc?sprintf("%.2f",100*(mtr["B","directions"]-mtr["A","directions"])/nsrc):"unavailable(empty_denominator)")
  if (slice!="holdout") return
  if (budget=="equal") {
    equalLow=lo; withoutBest=lo-largest
    comparable=(shown["A"]>0)
  }
  if (budget=="natural") {
    # Only held-out trials can qualify. Require both count and rate safety.
    if (!comparable || !shown["A"] || !shown["B"]) decision="unavailable(no_common_budget)"
    else if (equalLow>0 && withoutBest>0 && dp>=0 && harm<=0 && dh<=0) decision="adopt"
    else decision=(q["A"]+q["B"]?"withhold":"do_not_adopt")
    printf "decision=%s axis=%s equal_low=%d leave_family_low=%d precision_safe=%d misleading_safe=%d\n", \
      decision,axis,equalLow,withoutBest,(dp>=0 && comparable),(dh<=0 && harm<=0 && comparable)
  }
}
END {
  if (bad) exit 1
  for (x in returned) if (!(x in known)) reject()
  printf "format=value-v1 batch=%s trials=%d items=%d\n",batch,trials,items
  ns=split("all tune holdout draft note hidden recall local cross isolated noanswer opposite homonym",slices," ")
  nb=split("fixed equal natural",budgets," ")
  for (ax=1;ax<=2;ax++) {
    verdicts(axes[ax])
    for (sl=1;sl<=ns;sl++) for (bu=1;bu<=nb;bu++) compare(axes[ax],slices[sl],budgets[bu])
  }
  print "complete=1 failures=0"
}
