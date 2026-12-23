# Plan target-only edits against relation v1, then render each changed file
# from the same snapshot. No replacement string is evaluated as a pattern.
BEGIN {
  FS=OFS="\t"; old=ENVIRON["MV_OLD"]; dest=ENVIRON["MV_DEST"]
  mode=ENVIRON["MV_STEP"]; src=ENVIRON["MV_SRC"]; bytes=ENVIRON["MV_SIZE"]+0
  name=stem(dest); previous=stem(old)
}
function fail(msg) {
  print "memovault: " msg > "/dev/stderr"; bad=1; exit 1
}
function stem(p) {sub(/^.*\//,"",p); sub(/\.md$/,"",p); return p}
function mapped(p) {return p==old ? dest : p}
function relative(from,to,    f,t,n,m,i,j,p) {
  n=split(from,f,"/"); m=split(to,t,"/")
  for (i=1;i<n && i<m && f[i]==t[i];i++) {}
  for (j=i;j<n;j++) p=p "../"
  for (j=i;j<m;j++) p=p t[j] "/"
  return p t[m]
}
function encode(p) {
  gsub(/%/,"%25",p); gsub(/ /,"%20",p); gsub(/#/,"%23",p)
  gsub(/\(/,"%28",p); gsub(/\)/,"%29",p); gsub(/</,"%3C",p); gsub(/>/,"%3E",p)
  gsub(/\?/,"%3F",p); gsub(/"/,"%22",p); gsub(/:/,"%3A",p)
  gsub(/\[/,"%5B",p); gsub(/\]/,"%5D",p)
  return p
}
function wiki(raw,    key,ext) {
  ext=(raw ~ /\.md$/)
  if (index(raw,"/")) return ext ? dest : substr(dest,1,length(dest)-3)
  key=raw
  if (ext) sub(/\.md$/,"",key)
  if (previous==name || (key!=previous && key!=title)) return raw
  return name (ext ? ".md" : "")
}
mode=="plan" && FILENAME==ARGV[1] {
  keys[$0]=1
  if (FNR==2) title=$0
  next
}
mode=="plan" {
  raw=$6; gsub(/%25/,"%",raw); key=raw; sub(/\.md$/,"",key)
  if ($9=="ambiguous" && (raw in keys || key in keys)) fail("ambiguous reference to moving note")
  if ($9!="resolved" || ($2!=old && $10!=old)) next
  if ($3=="wiki") replacement=($10==old ? wiki(raw) : raw)
  else if ($3=="md") {
    before=relative($2,$10); after=relative(mapped($2),mapped($10))
    replacement=(before==after ? raw : encode(after))
  } else fail("unknown link syntax")
  if (raw!=replacement) print $2,$4,$5,raw,replacement
  next
}
mode=="render" && FILENAME==ARGV[1] {
  if ($1!=src) next
  if ($2<last || $3<=$2 || $3>bytes) fail("overlapping or invalid byte spans")
  lo[++count]=$2; hi[count]=$3; text[count]=$4; edit[count]=$5
  last=$3; next
}
mode=="render" {
  stop=offset+length($0); cursor=offset; line=""
  while (used<count && lo[used+1]<stop) {
    i=++used
    if (lo[i]<cursor || hi[i]>stop || substr($0,lo[i]-offset+1,hi[i]-lo[i])!=text[i])
      fail("relation bytes have changed")
    line=line substr($0,cursor-offset+1,lo[i]-cursor) edit[i]
    cursor=hi[i]
  }
  line=line substr($0,cursor-offset+1)
  if (src==old && name!=previous) {
    if (FNR==1 && line ~ /^---[ \t]*\r?$/) front=1
    else if (front && line ~ /^---[ \t]*\r?$/) front=0
    else if (front && line ~ /^title:/) {
      if (++titles>1) fail("duplicate title fields")
      match(line,/^title:[ \t]*/)
      prefix=substr(line,1,RLENGTH)
      if (prefix=="title:") prefix=prefix " "
      rest=substr(line,RLENGTH+1)
      if (rest ~ /^[|>]/) fail("unsupported multiline title")
      # A trailing YAML comment is outside the editable scalar. Leave the
      # original untouched unless the hash is inside one quoted value.
      if (rest ~ /(^|[ \t])#/ && rest !~ /^(\047([^\047]|\047\047)*\047|"([^"\\]|\\.)*")[ \t]*\r?$/)
        fail("cannot safely rewrite a title with an inline comment")
      match(rest,/[ \t]*\r?$/)
      line=prefix ENVIRON["MV_SCALAR"] substr(rest,RSTART)
    }
  }
  printf "%s%s",line,(stop<bytes ? "\n" : "")
  offset=stop+1
}
END {
  if (bad) exit 1
  if (front) fail("unclosed title header")
  if (mode=="render" && used!=count) fail("incomplete edit")
}
