# Read a checked inventory, never paths supplied by Markdown. LC_ALL=C
# keeps offsets in bytes on both BSD awk and mawk. See docs/ARCHITECTURE.md.
BEGIN { FS=OFS="\t"; root=ENVIRON["MV_ROOT"]; lookup=ENVIRON["MV_LOOKUP"]; if (moving) focus=ENVIRON["MV_OLD"] }
function trim(s) { sub(/^[ \t]+/,"",s); sub(/[ \t\r]+$/,"",s); return s }
function unquote(s,    q) {
  s=trim(s); q=substr(s,1,1)
  if (length(s)>1 && (q=="\"" || q=="\047") && substr(s,length(s))==q) {
    s=substr(s,2,length(s)-2)
    if (q=="\047") gsub(/\047\047/,"\047",s)
  }
  return s
}
function stem(p) { sub(/^.*\//,"",p); sub(/\.md$/,"",p); return p }
function parent(p) { return sub(/\/[^\/]*$/,"",p) ? p : "" }
function add(map,k,p) {
  if (!length(k)) return
  if ((k in map) && map[k]!=p) map[k]="?"
  else map[k]=p
}
function fail(msg) { print "memovault: " msg > "/dev/stderr"; bad=1; exit 1 }
function named(key,    v) {
  v=(key in names) ? names[key] : aliases[key]
  return v
}
# Fields containing Markdown text may include tabs, CR or literal percent.
function field(s) {
  gsub(/%/,"%25",s); gsub(/\t/,"%09",s); gsub(/\r/,"%0D",s)
  return s
}
function hex(c) { return index("0123456789abcdef",tolower(c))-1 }
function decode(s,    a,b,c,i,out) {
  for (i=1;i<=length(s);i++) {
    c=substr(s,i,1)
    if (c=="%") {
      a=hex(substr(s,i+1,1)); b=hex(substr(s,i+2,1))
      if (i+2>length(s) || a<0 || b<0 || 16*a+b==0) return ""
      c=sprintf("%c",16*a+b); i+=2
      if (c=="/" || c=="\\") return ""
    } else if (c=="\\" && substr(s,i+1,1) ~ /^[() ]$/) c=substr(s,++i,1)
    out=out c
  }
  if (out ~ /%[[:xdigit:]][[:xdigit:]]/) return ""
  return out
}
function localpath(base,s,    parts,k,i,x) {
  k=split(s,parts,"/")
  for (i=1;i<=k;i++) {
    x=parts[i]
    if (x=="." || x=="") continue
    if (x=="..") {
      if (!length(base)) return ""
      base=parent(base)
    } else {
      base=base (length(base)?"/":"") x
      if (base in symlinks) {
        if (exploring) return ""
        base=symlinks[base]
      }
    }
    if (base!="" && base !~ /^(brain|daily)(\/|$)/) return ""
    if (i<k && (base in notes)) return ""
  }
  return base
}
# State and reason belong to this occurrence. Only resolved rows have a target.
function resolve(src,syntax,raw,    s,p) {
  state="resolved"; reason="-"
  if (raw=="") {state="ignored"; reason="page"; return ""}
  if (syntax=="md" && raw ~ /^(\/\/|[A-Za-z][A-Za-z0-9+.-]*:)/) {
    state="ignored"; reason="uri"; return ""
  }
  s=(syntax=="md") ? decode(raw) : raw
  if (s=="" || s ~ /[[:cntrl:]\\]/ || s ~ /^\// || s ~ /^[A-Za-z]:/) {
    state="unsafe"; reason="path"; return ""
  }
  if (syntax=="md" && s !~ /\.md$/) {state="ignored"; reason="non-note"; return ""}
  if (syntax=="wiki" && !index(s,"/")) {
    p=named(s)
    if (p=="" && sub(/\.md$/,"",s)) p=named(s)
  } else {
    if (syntax=="wiki" && s !~ /\.md$/) s=s ".md"
    p=localpath(syntax=="md"?parent(src):"",s)
    if (p=="") {state="unsafe"; reason="boundary"; return ""}
    if (!(p in notes)) p=""
  }
  if (p=="?") {state="ambiguous"; reason="collision"; return ""}
  if (!length(p)) {state="missing"; reason="not-found"; return ""}
  return p
}
function emit(src,pos,syntax,raw,label,first,last,    frag,i,to) {
  i=index(raw,"#")
  if (i) {frag=substr(raw,i+1); raw=substr(raw,1,i-1)}
  to=resolve(src,syntax,raw)
  print "v1",src,syntax,pos,pos+length(raw),field(raw),field(label),field(frag),state,to,reason
  if (proof!="" && state=="resolved" && src!=to) {
    target[++saved]=to; lo[saved]=pos; hi[saved]=pos+length(raw)
    begin[saved]=first; finish[saved]=last
  }
}
# Optional occurrence stream. Do not change the eleven v1 columns used
# for relocation. Parse outside the native link, never inside its label.
function evidence(src,s,offset,    j,left,right,type,why) {
  if (!saved) return
  sub(/\r$/,"",s)
  if (links==1) {
    left=trim(substr(s,1,begin[1]-1))
    right=trim(substr(s,finish[1]+1))
    if (left ~ /^-[ \t]+(requires|implements|supports|contradicts|example|extends|related)[ \t]*\|$/ &&
        substr(right,1,1)=="|") {
      sub(/^-[ \t]+/,"",left); sub(/[ \t]*\|$/,"",left)
      type=left; why=trim(substr(right,2))
    }
  }
  for (j=1;j<=saved;j++)
    print src,target[j],lo[j],hi[j],offset+begin[j]-1,offset+finish[j],
          offset,offset+length(s),field(s),type,field(why) >proof
}
function runlen(s,i,c,    j) {
  j=i
  while (substr(s,j,1)==c) j++
  return j-i
}
# Find the closing bracket/parenthesis with backslash escapes and nesting.
function endpair(s,i,left,right,    j,x,d) {
  d=1
  for (j=i+1;j<=length(s);j++) {
    x=substr(s,j,1)
    if (x=="\\") {j++;continue}
    if (x==left) d++
    if (x==right && --d==0) return j
  }
  return 0
}
function scan(src,s,offset,    i,j,k,r,a,x,dest,label,mark,c,l,stop,skip,depth,tail,n,firstByte) {
  # Strip blockquote markers only for fence detection. Offsets use the original.
  mark=s; depth=0
  while (sub(/^ ? ? ?>[ \t]?/,"",mark)) depth++
  if (depth<fdepth) fence=""
  if (fence!="" && depth>fdepth) return
  sub(/^ ? ? ?/,"",mark); c=substr(mark,1,1)
  if (fence!="") {
    if (c!=fence) return
    n=runlen(mark,1,c)
    if (c==fence && n>=fwidth && substr(mark,n+1) ~ /^[ \t\r]*$/) fence=""
    return
  }
  if (mark ~ /^(```|~~~)/) { fence=c; fdepth=depth; fwidth=runlen(mark,1,c); return }
  for (i=1;i<=length(s);i++) {
    c=substr(s,i,1)
    if (c=="\\") { i++; continue }
    if (c=="`") {
      n=runlen(s,i,c); j=i+n
      while (j<=length(s)) {
        if (substr(s,j,1)!="`") {j++;continue}
        l=runlen(s,j,"`")
        if (l==n) break
        j+=l
      }
      i=(j<=length(s)?j:i)+n-1
      continue
    }
    if (c!="[") continue
    skip=(i>1 && substr(s,i-1,1)=="!")
    j=endpair(s,i,"[","]")
    if (!j) continue
    if (substr(s,i+1,1)=="[" && substr(s,j-1,1)=="]") {
      x=substr(s,i+2,j-i-3)
      k=index(x,"|"); label=k?substr(x,k+1):""
      if (k) x=substr(x,1,k-1)
      # Use the actual first non-space byte, independent of preceding matches.
      a=i+2
      while (substr(s,a,1) ~ /[ \t]/) a++
      links++
      if (!skip) emit(src,offset+a-1,"wiki",trim(x),label,i,j)
      i=j; continue
    }
    label=substr(s,i+1,j-i-1)
    if (substr(s,j+1,1)=="[" && (k=endpair(s,j+1,"[","]"))) {
      links++
      if (!skip) print "v1",src,"md",offset+i-1,offset+i-1,"",field(label),"","unsupported","","reference"
      i=k; continue
    }
    if (substr(s,j+1,1)!="(") {i=j;continue}
    firstByte=i; links++
    a=j+2
    while (substr(s,a,1) ~ /[ \t]/) a++
    if (substr(s,a,1)=="<") {
      a++; k=index(substr(s,a),">")
      if (!k) continue
      k+=a-1; r=k+1
    } else {
      depth=0
      for (k=a;k<=length(s);k++) {
        x=substr(s,k,1)
        if (x=="\\") {k++; continue}
        if (x=="(") depth++
        if (x==")" && --depth<0) break
        if (depth==0 && x ~ /[ \t]/) break
      }
      r=k
    }
    tail=substr(s,r)
    if (!match(tail,/^[ \t]*("[^"]*"|\047[^\047]*\047|\([^()]*\))?[ \t]*\)/)) {
      stop=endpair(s,j+1,"(",")")
      if (!stop) continue
      i=stop;continue
    }
    i=r+RLENGTH-1
    if (skip) continue
    if (label ~ /[][]/) print "v1",src,"md",offset+a-1,offset+k-1,field(substr(s,a,k-a)),field(label),"","unsupported","","nested"
    else emit(src,offset+a-1,"md",substr(s,a,k-a),label,firstByte,i)
  }
}
function readnote(src,    f,ln,s,rc,fm,off,m,parts,k,bytes,t,a) {
  f=root "/" src; fence=""
  while ((rc=(getline s < f))>0) {
    ln++; bytes=length(s)+1
    if (ln==1 && s ~ /^---[ \t]*\r?$/) fm=1
    else if (fm && s ~ /^---[ \t]*\r?$/) {
      fm=0
      add(names,t,src)
      if (focus==src) focusTitle=t
      if (a!="") {
        sub(/^aliases:[ \t]*\[/,"",a); sub(/\][ \t\r]*$/,"",a)
        m=split(a,parts,",")
        for (k=1;k<=m;k++) {
          add(aliases,unquote(parts[k]),src)
          if (focus==src) focusAlias[unquote(parts[k])]=1
        }
      }
    } else if (fm) {
      if (s ~ /^title:/) t=unquote(substr(s,7))
      if (s ~ /^aliases:[ \t]*\[/) a=s
    } else if (lookup!="") break
    else if (index(s,"[") || index(s,"`") || index(s,"~~~")) {
      file[++lines]=src; body[lines]=s; start[lines]=off+0
    }
    off+=bytes
  }
  close(f)
  if (rc<0) fail("cannot read note inventory")
  if (fm && moving) fail("unclosed frontmatter during relocation")
}
NF==2 {symlinks[$1]=$2;next}
NF!=1 {fail("invalid inventory")}
{
  notes[$1]=1; add(names,stem($1),$1); readnote($1)
}
END {
  if (bad) exit 1
  if (lookup!="") {
    p=named(lookup)
    if (p=="?") fail("ambiguous note. Use a vault-relative path")
    if (length(p)) print root "/" p
    exit 0
  }
  if (focus!="") {
    keyfile=ENVIRON["MV_KEYFILE"]
    print stem(focus) >keyfile
    print focusTitle >keyfile
    for (key in focusAlias) print key >keyfile
    close(keyfile)
  }
  catalog=ENVIRON["MV_CATALOG"]
  if (catalog!="") {
    for (key in names) if (key !~ /[[:cntrl:]]/) print key,names[key] >catalog
    for (key in aliases) if (!(key in names) && key !~ /[[:cntrl:]]/) print key,aliases[key] >catalog
    close(catalog)
  }
  if (explain) proof=ENVIRON["MV_PROOF"]
  for (row=1;row<=lines;row++) {
    if (prev!=file[row]) {prev=file[row];fence=""}
    links=saved=0
    scan(file[row],body[row],start[row])
    if (proof!="") evidence(file[row],body[row],start[row])
  }
  if (proof!="" && close(proof)>0) fail("cannot write link evidence")
}
