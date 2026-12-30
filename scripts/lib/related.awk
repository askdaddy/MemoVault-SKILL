# LC_ALL=C keeps the limit byte based. Decode od output only after checking
# UTF-8, including overlong forms, surrogate halves and the Unicode ceiling.
function invalid() {bad=1; print "memovault: related: invalid draft or incomplete view" > "/dev/stderr"; exit 1}
function octet(b) {
  if (++bytes>16384 || b==0 || (b<32 && b!=9 && b!=10 && b!=13)) invalid()
  if (need) {
    if (b<minByte || b>maxByte) invalid()
    need--; minByte=128; maxByte=191
  } else if (b>=128) {
    if (b<194 || b>244) invalid()
    need=(b<224?1:(b<240?2:3))
    minByte=(b==224?160:(b==240?144:128))
    maxByte=(b==237?159:(b==244?143:191))
  }
  if (b==10) {draftLine(buffer); buffer=""}
  else buffer=buffer sprintf("%c",b)
}
function trim(s) {sub(/^[ \t]+/,"",s);sub(/[ \t\r]+$/,"",s);return s}
function scalar(s,    c) {
  s=trim(s); c=substr(s,1,1)
  if (length(s)>1 && (c=="\"" || c=="\047") && substr(s,length(s))==c) {
    s=substr(s,2,length(s)-2)
    if (c=="\047") gsub(/\047\047/,"\047",s)
  }
  return s
}
function draftLine(s,    k,v) {
  sub(/\r$/,"",s)
  if (index(s,"\r")) invalid()
  if (++ln==1) {if (s!="---") invalid(); return}
  if (s=="---") {if (closed) invalid(); closed=1; return}
  if (closed) {collectText(0,s); return}
  if (s!~/^(title|tags|domain):/) invalid()
  k=substr(s,1,index(s,":")-1); v=trim(substr(s,length(k)+2))
  if (found[k]++) invalid()
  if (k=="tags") {
    if (v!="" && v!~/^\[[^][\r]*\]$/) invalid()
    tagList[0]=v
  } else {
    v=scalar(v)
    if (!length(trim(v)) || v ~ /[\/\\[:cntrl:]]|^\.{1,2}$|^[{}\[\]&*!]/) invalid()
    if (k=="title") title[0]=v
    else if (v !~ /^[[:alnum:]_\200-\377][[:alnum:]_.\200-\377-]*$/) invalid()
  }
}

# Keep the same note identities as the relation scan. Neither filtered notes
# nor alternate filesystem spellings become vertices or common neighbors.
function inventory(p,    f,line,r,front,k,v,num,kind,status,tags,t,aliases) {
  if (p !~ /^brain\// || p ~ /\/\.|\/_.*-MOC\.md$/) return
  f=ENVIRON["MV_ROOT"] "/" p
  while ((r=(getline line < f))>0) {
    if (++num==1) {front=(line ~ /^---[ \t]*\r?$/); if (!front) break; continue}
    if (line ~ /^---[ \t]*\r?$/) {front=0; break}
    k=substr(line,1,index(line,":")-1); v=scalar(substr(line,length(k)+2))
    if (k=="kind" && (v=="raw" || v=="snippet")) kind=v
    if (k=="status" && v=="superseded") status=v
    if (k=="tags") tags=(exploring ? tags " " v : v)
    if (k=="title") t=v
    if (k=="aliases") aliases=v
  }
  close(f)
  if (r<0) invalid()
  if (front || kind!="" || status!="" || tags ~ /(^|[][ ,"\047\t])moc([][ ,"\047\t]|$)/) return
  if (p in id) invalid()
  path[++nodes]=p; id[p]=nodes
  v=p; sub(/^.*\//,"",v); sub(/\.md$/,"",v)
  title[nodes]=(length(t)?t:v); tagList[nodes]=tags; aliasList[nodes]=aliases
  identity[tolower(v)]=identity[tolower(title[nodes])]=identity[tolower(p)]=1
  listValues(nodes,"alias",aliases)
}
function listValues(a,f,s,    j,n,x,w) {
  sub(/^\[/,"",s); sub(/\]$/,"",s); n=split(s,x,",")
  for (j=1;j<=n;j++) {
    w=tolower(scalar(x[j]))
    if (!length(w)) continue
    if (f=="alias") {identity[w]=1; aliasOf[a,w]=1}
    else if (f=="title") words(a,f,w)
    else if (!mask || !(w in identity)) put(a,f,w)
  }
}
function put(a,f,w) {
  if (w=="" || ((a,f,w) in seen)) return
  if (f!="neighbor" && (length(w)>64 || w ~ /[[:cntrl:]]/ || w in common)) return
  seen[a,f,w]=1
  terms[a,f,++size[a,f]]=w
  if (a) df[f,w]++
}
function words(a,f,s,    n,x,j,w) {
  n=split(tolower(s),x,/[^a-z0-9_.:+\200-\377-]+/)
  for (j=1;j<=n;j++) {
    w=x[j]; gsub(/^[.:-]+|[.:-]+$/,"",w)
    if (length(w)<3 || w !~ /[a-z\200-\377]/) continue
    if (mask && (w in identity)) continue
    if (w ~ /[a-z]/ && w ~ /[0-9_.:+-]/) put(a,"identifier",w)
    else put(a,f,w)
  }
}
function collectText(a,s,    key,lower) {
  # Skip complete link-bearing lines, including fragments, labels and reasons.
  if (s ~ /\[|\]|^[ \t]*-[ \t]+[a-z]+[ \t]*\|/) return
  if (mask) {
    lower=tolower(s)
    for (key in identity) if (length(key) && index(lower,key)) return
  }
  words(a,"body",s)
}
function features(a,    f,r,s,k,fm,num) {
  listValues(a,"tag",tagList[a])
  if (!mask) {
    words(a,"title",title[a])
    listValues(a,"title",aliasList[a])
  }
  if (!a) return
  f=ENVIRON["MV_ROOT"] "/" path[a]
  while ((r=(getline s < f))>0) {
    if (++num==1 && s~/^---[ \t]*\r?$/) {fm=1;continue}
    if (fm) {if (s~/^---[ \t]*\r?$/) fm=0; continue}
    collectText(a,s)
  }
  close(f)
  if (r<0) invalid()
}
BEGIN {
  split("tag neighbor title body identifier",category," ")
  split("4 4 2 1 4",weight," ")
  n=split("the and for with from that this have when into using use are all can how notes note general common misc other related guide data test example default new work project info 相关 关联 通用 其他 笔记 知识",stop," ")
  for (i=1;i<=n;i++) common[stop[i]]=1
}
FILENAME==ARGV[1] {
  if (NF==1) inventory($1)
  else if (NF!=2) invalid()
  next
}
FILENAME==ARGV[2] {
  if ($1!="v1" || NF!=11) invalid()
  if ($9=="resolved" && $2!=$10 && ($2 in id) && ($10 in id)) {
    put(id[$2],"neighbor",$10); put(id[$10],"neighbor",$2)
  }
  next
}
!batch {
  if ($0=="done") {done=1;next}
  nf=split($0,octets,/ +/)
  for (i=1;i<=nf;i++) if (length(octets[i])) octet(octets[i]+0)
}

# The two endpoints of a held-out pair lose each other in both directions.
# A zero-size side makes the signal unavailable. Each token counts once.
function similarity(a,b,hide,model,    c,f,j,w,na,nb,h,mass,points,den,anchors,ok,cost) {
  serial++
  for (c=1;c<=5;c++) {
    f=category[c]; shared[c]=""; part[c]=0
    if (model!="all" && model!=f && !(model=="simple" && c<=2)) continue
    na=size[a,f]; nb=size[b,f]
    if (hide && f=="neighbor") {na--; if (b==hide) nb--}
    if (!na || !nb) continue
    cost=(model=="simple"?1:weight[c]); den+=cost
    h=mass=0
    for (j=1;j<=size[a,f];j++) {
      w=terms[a,f,j]
      if (hide && f=="neighbor" && w==path[hide]) continue
      if (!((b,f,w) in seen)) continue
      if (f!="neighbor" && f!="identifier" && nodes>=6 && df[f,w]*2>nodes) continue
      h++
      mass+=(f=="tag" ? nodes/(nodes+df[f,w]) : 1)
      if (!length(shared[c]) || ("w" w)<("w" shared[c])) shared[c]=w
      if (f=="neighbor" || f=="identifier") ok=1
      else if (anchor[w]!=serial) {anchors++; anchor[w]=serial}
    }
    overlaps[c]=h
    part[c]=cost*mass/(na+nb-h)
    points+=part[c]
  }
  if (!den || (!ok && anchors<2)) return 0
  for (c=1;c<=5;c++) part[c]/=den
  return points/den
}
function eligible(a,b,hide,    s) {
  if (b==a || (b!=hide && ((a,"neighbor",path[b]) in seen))) return 0
  s=tolower(title[a])
  return s!=tolower(title[b]) && !((b,s) in aliasOf) && !((a,tolower(title[b])) in aliasOf)
}
function rankNotes(a,hide,model,    b,x,j,k) {
  shown=0
  for (b=1;b<=nodes;b++) {
    score[b]=0
    if (!eligible(a,b,hide)) continue
    x=score[b]=similarity(a,b,hide,model)
    if (!x) continue
    j=1
    while (j<=shown && (score[top[j]]>x || (score[top[j]]==x && path[top[j]]<path[b]))) j++
    if (j>limit) continue
    if (shown<limit) shown++
    for (k=shown;k>j;k--) top[k]=top[k-1]
    top[j]=b
  }
}
function emitSuggestion(a,b,    j,sep,x) {
  x=similarity(a,b,0,"all")
  header("related",path[b])
  printf ",\"suggestion\":true,\"score\":%.9f,\"evidence\":[",x
  for (j=1;j<=5;j++) if (part[j]>0) {
    printf "%s{\"kind\":\"%s\"",sep,category[j]
    field("shared",shared[j])
    printf ",\"matches\":%d,\"contribution\":%.9f}",overlaps[j],part[j]
    sep=","
  }
  printf "]}\n"
}
END {
  if (bad) exit 1
  if (!batch) {
    if (!done || need) invalid()
    if (draft) {
      if (length(buffer)) draftLine(buffer)
      if (!closed || !found["title"] || !found["domain"] || !found["tags"]) invalid()
      source=0; features(0)
    } else {
      source=id[ENVIRON["MV_NOTE"]]
      if (!source) invalid()
    }
    for (i=1;i<=nodes;i++) features(i)
    rankNotes(source,0,"all")
    for (i=1;i<=shown;i++) emitSuggestion(source,top[i])
  }
}
