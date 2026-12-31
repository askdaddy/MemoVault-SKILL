# Development-only adapter for the production scorer. The read-only graph
# stays fixed. Each request subtracts a single pair from both neighbor sets.
function fraction(x,n) {return n ? (x+0) "/" n : "unavailable"}
function domainOf(p,    x) {split(p,x,"/");return x[2]}
function within(r,k) {return r>0 && r<=k}
# Only the private exposure stream contains trial and candidate IDs.
function exposure(trial,kind,src,    j,items) {
  for (j=1;j<=shown && j<=3;j++) items=items (j==1?"":",") "n" top[j]
  printf "show\t%s\t%s\t%s\t%s\t%s\n",exportArm,trial,kind,src,(items?items:"-")
}
function hidden(a,h,m,    b,v,above,ties,prior,best,worst,stable,cross,k,ctrl,x,y) {
  if (exportArm && m=="all") {
    rankNotes(a,h,exportModel)
    exposure("h" a "-" h,"hidden","n" a)
  }
  rankNotes(a,h,m)
  v=score[h]
  if (v) {
    for (b=1;b<=nodes;b++) {
      if (score[b]>v) above++
      if (score[b]==v) {ties++; if (b<h) prior++}
    }
    best=above+1; worst=above+ties; stable=best+prior
  }
  cross=(domainOf(path[a])!=domainOf(path[h]))
  cases[m]++; crosses[m]+=cross; empty[m]+=(!shown)
  printf "trial=%s source=n%d target=n%d rank=%d best=%d worst=%d cross=%d shown=%d\n",m,a,h,stable,best,worst,cross,shown
  for (k=3;k<=5;k+=2) {
    x=within(stable,k)
    hits[m,k]+=x; low[m,k]+=within(worst,k); high[m,k]+=within(best,k)
    if (cross) {
      crossHit[m,k]+=x; crossLow[m,k]+=within(worst,k); crossHigh[m,k]+=within(best,k)
    }
    for (ctrl=1;ctrl<=3;ctrl++) {
      if (!((base[ctrl],a,h) in control)) invalid()
      y=within(control[base[ctrl],a,h],k)
      before[ctrl,k]+=y
      if (x==y) continue
      if (x) gain[m,ctrl,k]++; else loss[m,ctrl,k]++
      if (m=="all") printf "delta=%s control=%s k=%d source=n%d target=n%d\n",(x?"gain":"loss"),base[ctrl],k,a,h
    }
  }
}
function recover(m,    a,j,b,k,c) {
  for (a=1;a<=nodes;a++) for (j=1;j<=size[a,"neighbor"];j++) {
    b=id[terms[a,"neighbor",j]]
    if (!b || !((b,"neighbor",path[a]) in seen)) invalid()
    hidden(a,b,m)
  }
  if (3*cases[m]!=referenceCount) invalid()
  for (k=3;k<=5;k+=2) {
    printf "recovery=%s k=%d stable=%s worst=%s best=%s cross=%s cross_worst=%s cross_best=%s empty=%s\n",m,k, \
      fraction(hits[m,k],cases[m]),fraction(low[m,k],cases[m]),fraction(high[m,k],cases[m]), \
      fraction(crossHit[m,k],crosses[m]),fraction(crossLow[m,k],crosses[m]),fraction(crossHigh[m,k],crosses[m]),fraction(empty[m],cases[m])
    for (c=1;c<=3;c++) {
      printf "against=%s model=%s k=%d baseline=%s gains=%d losses=%d\n",base[c],m,k,fraction(before[c,k],cases[m]),gain[m,c,k],loss[m,c,k]
      before[c,k]=0
    }
  }
}
function clearDraft(    j,l,f) {
  for (j=1;j<=5;j++) {
    f=category[j]
    for (l=1;l<=size[0,f];l++) delete seen[0,f,terms[0,f,l]]
    size[0,f]=0
  }
}
function measure(g,m,q,src,dom,    j,b,correct,wrong,crossWrong,order,t,k) {
  rankNotes(src,0,m)
  if (exportArm && m==exportModel && g!="legacy")
    exposure("t" q,(g=="note"?"note":"draft"),(src?"n" src:draftId[q]))
  t=g SUBSEP m
  for (j=1;j<=shown && j<=3;j++) {
    b=top[j]; order=order (j==1?"":",") "n" b
    if (gold[q,b]) correct++
    else {wrong++; crossWrong+=(domainOf(path[b])!=dom)}
  }
  printf "labeled=q%d group=%s model=%s results=%s accepted=%d hits=%d cross_errors=%d\n",q,g,m,(length(order)?order:"-"),targets[q],correct,crossWrong
  totalRows[t]++; relevant[t]+=correct; displays[t]+=correct+wrong
  rejected[t]+=(!shown); mistakes[t]+=wrong; across[t]+=crossWrong
  if (targets[q]) {positive[t]++; foundTarget[t]+=(correct>0)}
  else {negative[t]++; falseReturn[t]+=(shown>0)}
}
function labeled(q,    a,g,j,m,x,n,b,d) {
  g=group[q]; d=where[q]
  if (g=="note") {
    a=id[subject[q]]
    if (!a) invalid()
    d=domainOf(path[a])
  } else {
    a=0; clearDraft()
    title[0]=subject[q];tagList[0]=labels[q]
    for (b=1;b<=nodes;b++) if (tolower(title[b])==tolower(title[0])) invalid()
    features(0); collectText(0,summary[q])
  }
  if (wanted[q]!="-") {
    n=split(wanted[q],x,",")
    for (j=1;j<=n;j++) {
      b=id[x[j]]
      if (!b || a==b || gold[q,b] || ((a,"neighbor",path[b]) in seen)) invalid()
      gold[q,b]=1; targets[q]++
    }
  }
  for (j=1;j<=7;j++) measure(g,models[j],q,a,d)
}
function report(g,m,    t) {
  t=g SUBSEP m
  if (!totalRows[t]) return
  printf "precision=%s model=%s hit3=%s fixed3=%s displayed=%s abstain=%s false_returns=%s cross_errors=%s\n",g,m, \
    fraction(foundTarget[t],positive[t]),fraction(relevant[t],3*totalRows[t]),fraction(relevant[t],displays[t]), \
    fraction(rejected[t],totalRows[t]),fraction(falseReturn[t],negative[t]),fraction(across[t],mistakes[t])
}
BEGIN {
  mask=(mode=="hidden")
  split("tags graph equal",base," ")
  split("tag neighbor title body identifier simple all",models," ")
  split("draft note disputed legacy",groups," ")
}
FILENAME==ARGV[3] {
  if (NF!=5 || $1!="control" || (($2,$3,$4) in control)) invalid()
  control[$2,$3,$4]=$5; referenceCount++; next
}
FILENAME==ARGV[4] {
  if (NF!=8 || $2!~/^(draft|note|disputed)$/ || unique[$1]++ || !length($3) || !length($8)) invalid()
  group[++rows]=$2; subject[rows]=$3; where[rows]=$4
  if (exportArm && $2!="note") {
    draftKey=$3 SUBSEP $4 SUBSEP $5 SUBSEP $6
    if (!(draftKey in firstDraft)) firstDraft[draftKey]="d" rows
    draftId[rows]=firstDraft[draftKey]
  }
  labels[rows]=($5=="-"?"":$5); summary[rows]=($6=="-"?"":$6); wanted[rows]=$7
  next
}
FILENAME==ARGV[5] && $1=="draft" {
  group[++rows]="legacy"; subject[rows]=$2; where[rows]=$3; labels[rows]=$4; wanted[rows]=$5
}
END {
  if (bad || !nodes) exit 1
  if (exportArm) {
    for (i=1;i<=nodes;i++) {
      if ((getline p < ARGV[1])<=0 || path[i]!=p) invalid()
    }
    if ((getline p < ARGV[1])!=0) invalid()
    close(ARGV[1])
  }
  for (i=1;i<=nodes;i++) features(i)
  if (mask) {
    recover("simple"); recover("all")
  } else {
    for (i=1;i<=rows;i++) labeled(i)
    for (i=1;i<=4;i++) for (j=1;j<=7;j++) report(groups[i],models[j])
  }
}
