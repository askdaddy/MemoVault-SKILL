# Private trial table -> one shuffled item per (intent, source, target).
# Positions remain in the private table even when the review item is shared.
BEGIN { OFS="\t"; split("A B",arms," "); split("link help",axes," ") }
function reject() { bad=1; exit 1 }
function token(s) { return length(s)<=80 && s~/^[a-zA-Z][a-zA-Z0-9_-]*$/ }
function hex(s) { return length(s)==64 && s!~/[^0-9a-f]/ }
# Only curated plain text is eligible. This catches mechanical leaks, not
# semantic hints. A curator must inspect the rendered packet before use.
function clean(s,    t) {
  t=tolower(s)
  return length(s)<=1024 && s~/[^[:space:]]/ && s!~/[[:cntrl:]]/ &&
    t!~/[][<>\\\/@=|]|\.md([^a-z]|$)|https?:|^[-+]/ &&
    t!~/(^|[^a-z])(rank|model|score|method|answer|gold|target|candidate|baseline|arm|label|old link|n[0-9]+)([^a-z]|$)/ &&
    t!~/排名|得分|旧链|答案|算法|候选编号|正确选项/
}
function receipt(a,    pair) {
  if (NF!=10 || manifest[a]++ || ($3!="unknown" && (length($3)!=40 || $3~/[^0-9a-f]/)) ||
      !hex($4) || !hex($5) || !hex($6) || !token($7) || !token($8) ||
      $9!~/^3$/ || !token($10)) reject()
  pair=$5 SUBSEP $6 SUBSEP $7 SUBSEP $8 SUBSEP $9
  if (lock!="" && lock!=pair) reject()
  lock=pair
}
function exposure(a,t,g,s,    j,b,n,x) {
  if (NF!=6 || !length($6) || !token(t) || !token(s) || g!~/^(draft|note|hidden|recall)$/ || present[a,t]++) reject()
  if (t in kind) {
    if (kind[t]!=g || src[t]!=s) reject()
  } else { kind[t]=g; src[t]=s; trial[++trials]=t }
  n=($6=="-"?0:split($6,x,","))
  for (j=1;j<=n;j++) {
    b=x[j]
    if (!token(b) || s==b || position[a,t,b]) reject()
    position[a,t,b]=j; ordered[a,t,j]=b
  }
  count[a,t]=(n>3?3:n)
}
function task(t,f,p,i,    n,x,j) {
  if (NF!=7 || !(t in kind) || (t in intent) || !token(i) || !token(f) ||
      p!~/^(tune|holdout)$/ || !clean($6) || !clean($7)) reject()
  if ((f in partition && partition[f]!=p) || (i in family && family[i]!=f)) reject()
  if ((i in prompt && prompt[i]!=$6) || ((i,src[t]) in context && context[i,src[t]]!=$7)) reject()
  # An identical prompt cannot be assigned new IDs to evade the split.
  if (($6 in wording) && wording[$6]!=f) reject()
  wording[$6]=f; intent[t]=i; partition[f]=p; family[i]=f
  prompt[i]=$6; context[i,src[t]]=$7
  group[t,p]=group[t,"all"]=group[t,kind[t]]=1
  n=split($5,x,",")
  if (!n) reject()
  for (j=1;j<=n;j++) {
    if (x[j]!~/^(local|cross|isolated|noanswer|opposite|homonym)$/ || group[t,x[j]]++) reject()
  }
}
{
  if ($0~/[\001-\010\013-\037\177]/) reject()
}
FILENAME==ARGV[1] {
  if ($2!~/^[AB]$/) reject()
  if ($1=="arm") receipt($2)
  else if ($1=="show") exposure($2,$3,$4,$5)
  else reject()
  next
}
FILENAME==ARGV[2] { task($1,$2,$3,$4); next }
FILENAME==ARGV[3] {
  if (NF!=2 || !token($1) || ($1 in excerpt) || !clean($2)) reject()
  excerpt[$1]=$2; next
}
function deck(    z,t,i,s,a,j,b,k,x,y,tmp) {
  if (!manifest["A"] || !manifest["B"] || !trials) reject()
  for (z=1;z<=trials;z++) {
    t=trial[z]; i=intent[t]; s=src[t]
    if (!i || !present["A",t] || !present["B",t]) reject()
    for (a=1;a<=2;a++) for (j=1;j<=count[arms[a],t];j++) {
      b=ordered[arms[a],t,j]; k=i SUBSEP s SUBSEP b
      if (!(b in excerpt)) reject()
      if (!(k in seen)) {
        seen[k]=1; item[++items]=k
        request[k]=i; source[k]=s; target[k]=b
      }
    }
  }
  # Park-Miller uses exact integers below 2^53 on both supported awks.
  x=seed
  for (j=items;j>1;j--) {
    x=(x*16807)%2147483647; y=1+int(j*x/2147483647)
    tmp=item[y]; item[y]=item[j]; item[j]=tmp
  }
  for (j=1;j<=items;j++) {
    k=item[j]; code[k]="u" j; known[code[k]]=1
    i=request[k]; s=source[k]; b=target[k]
    if (mode=="blind") print batch,code[k],prompt[i],context[i,s],excerpt[b]
    if (mode=="key") print batch,code[k],i,s,b,partition[family[i]]
  }
}
END {
  if (bad) exit 1
  deck()
}
