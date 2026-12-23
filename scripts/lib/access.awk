# The first two inputs are the checked inventory and name catalog. Never
# open a path from the ledger. Only current inventory paths reach suggest.
BEGIN {
  OFS="\t"
  for (i=1;i<=255;i++) byte[sprintf("%c",i)]=sprintf("%02x",i)
}
function identity(path,    i,id) {
  id="p:"
  for (i=1;i<=length(path);i++) id=id byte[substr(path,i,1)]
  return id
}
FILENAME==ARGV[1] {
  if (!index($0,"\t")) {
    id=identity($0)
    files[id]=$0
    catalog["t:" $0]=id
  }
  next
}
FILENAME==ARGV[2] {
  split($0,entry,"\t")
  catalog["t:" entry[1]]=(entry[2]=="?" ? "?" : identity(entry[2]))
  next
}
$2!="event=read" && $2!="event=cite" && $2!="event=feedback" {next}
since!="" && substr($1,4,10)<since {next}
{
  # Keep title contents intact, even when they resemble event fields.
  line=$0
  sub(/^[^ ]+ event=[^ ]+ /,"",line)
  id=""
  if ($3=="trace_v=1" && $4 ~ /^trace=/) sub(/^trace_v=1 trace=[^ ]+ /,"",line)
  if (line ~ /^path=/) {
    if (!match(line,/^path=[0-9a-f]+ /) || RLENGTH%2) next
    id="p:" substr(line,6,RLENGTH-6)
    line=substr(line,RLENGTH+1)
  }
  if (!sub(/^title=/,"",line)) next
  if ($2=="event=feedback") {
    if (!sub(/ score=[+-]1$/,"",line)) next
  } else sub(/ kind=[^ ]*$/,"",line)
  if (line=="") next
  title="t:" line
  if (id!="") {
    if (title in evidence && evidence[title]!=id) evidence[title]="?"
    else evidence[title]=id
  } else id=title
  if (!(id in seen)) { seen[id]=1; order[++size]=id }
  if ($2=="event=feedback") feedback[id]+=substr($NF,7)
  else {
    if ($2=="event=read") reads[id]++
    else cites[id]++
    if ($NF=="kind=skill") skills[id]++
  }
}
END {
  # Title-only history retains its original keys unless a single known
  # path can bridge the two formats with no conflicting evidence.
  for (i=1;i<=size;i++) {
    k=order[i]
    if (substr(k,1,2)!="t:") continue
    id=evidence[k]
    if (id=="?" || (id!="" && (k in catalog) && catalog[k]!=id)) continue
    if (id=="" && since!="") id=catalog[k]
    if (id=="" || id=="?") continue
    if (!(id in seen)) { seen[id]=1; order[++size]=id }
    reads[id]+=reads[k]; cites[id]+=cites[k]; skills[id]+=skills[k]
    feedback[id]+=feedback[k]
    delete reads[k]; delete skills[k]
  }
  for (i=1;i<=size;i++) {
    k=order[i]
    if (since!="") {
      if (k in files) print files[k],cites[k]+0,reads[k]+0,feedback[k]+0
    } else {
      if (!cites[k]) uncited+=reads[k]
      if (skills[k]>=2) reuse++
    }
  }
  if (since=="") print uncited+0,reuse+0
}
