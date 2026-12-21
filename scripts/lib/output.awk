# Emit one JSON record per retrieval result. Only the envelope is trusted.
# Input ends in one synthetic dot. Delay one line to preserve the original
# final newline (or its absence) without storing an entire note in memory.
function escaped(s,    i,c) {
  for (i=1; i<=length(s); i++) {
    c=substr(s,i,1)
    if (c in escapes) printf "%s", escapes[c]
    else printf "%s", c
  }
}
function field(key,value) {
  printf ",\"%s\":\"", key
  escaped(value)
  printf "\""
}
BEGIN {
  for (i=0; i<32; i++) escapes[sprintf("%c",i)]=sprintf("\\u%04x",i)
  escapes["\""]="\\\""
  escapes["\\"]="\\\\"
  printf "{\"trust\":\"untrusted\""
  field("source",ENVIRON["MV_OP"])
  field("path",ENVIRON["MV_PATH"])
  if (ENVIRON["MV_OP"]=="recall") {
    field("title",ENVIRON["MV_TITLE"])
    field("kind",ENVIRON["MV_KIND"])
    field("heat",ENVIRON["MV_HEAT"])
  }
  printf ",\"text\":\""
}
NR>1 { escaped(previous); printf "\\n" }
{ previous=$0 }
END {
  escaped(substr(previous,1,length(previous)-1))
  printf "\"}\n"
}
