#!/usr/bin/env bash
# check-live.sh — build the live-citation DOCX against a stand-in for Zotero.
#
# The live-citation build asks Better BibTeX for each citation, so a real build
# depends on Zotero running and on what is in its library. bbt-standin.py
# answers in its place, over HTTP, from the library in tests/live/library.json,
# and every request the build makes, the driver's probe, zotero.lua's lookup
# and refresh-bib.sh's export, reaches it through the real curl.
#
# A Zotero running on this machine holds 127.0.0.1:23119, the address the
# engine asks, so the stand-in listens on a port the system chooses, and a
# curl first on PATH changes Zotero's port in the address to the stand-in's and
# hands every argument to the real curl unchanged. A request for any other
# address fails, so no request can reach the Zotero that is running. Binding
# a port on 127.0.0.1 is the one thing here a sandbox may refuse; the check
# then fails and says so.
#
# Every step runs with http_proxy naming an address nothing answers and
# no_proxy unset, so a request sent without --noproxy '*' goes to the proxy
# and fails, as it would leave the machine outside this test.
#
# What the driver adds around the citations does not depend on the library:
# the document preferences Zotero reads on the first Refresh, and the build
# log's account of the fields. So the document under tests/live/ holds its
# Zotero fields as raw OpenXML and cites nothing, and it is built once per
# style shipped in styles/, through document.mk. The steps below the loop each
# say what they hold; the lookup steps cite works the stand-in's library has.
#
# Usage: check-live.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="$ENGINE_ROOT/tests/live"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-live.XXXXXX") || { echo "[live] ERROR: cannot create a temporary directory" >&2; exit 2; }
bbt_pid=""
trap '[[ -n "$bbt_pid" ]] && kill "$bbt_pid" 2>/dev/null; rm -rf "$tmp"' EXIT

# The stand-in for Better BibTeX, and the curl that reaches it.
bbt="$tmp/bbt"
mkdir -p "$bbt" "$tmp/bin"
python3 "$ENGINE_ROOT/tests/bbt-standin.py" --library "$FIXTURE/library.json" \
    --state "$bbt" 2> "$bbt/log" &
bbt_pid=$!
disown "$bbt_pid"
for _ in $(seq 100); do
    [[ -s "$bbt/port" ]] && break
    kill -0 "$bbt_pid" 2>/dev/null || break
    sleep 0.1
done
if [[ ! -s "$bbt/port" ]]; then
    echo "[tests] FAIL live — the stand-in for Better BibTeX is not listening: $(tr '\n' ' ' < "$bbt/log")"
    echo "       It binds a port on 127.0.0.1, which a sandbox that forbids binding refuses."
    exit 1
fi
real_curl=$(command -v curl)
# A stand-in that listens but cannot be reached would fail every step below
# as though Zotero misbehaved, so it is asked once first. A network namespace
# made with unshare --net starts with loopback down, which is one such case.
if ! answer=$("$real_curl" -s --noproxy '*' --max-time 5 \
    "http://127.0.0.1:$(cat "$bbt/port")/better-bibtex/cayw?probe=probe") \
    || [[ "$answer" != ready ]]; then
    echo "[tests] FAIL live — the stand-in for Better BibTeX listens on 127.0.0.1:$(cat "$bbt/port") but does not answer there"
    echo "       Is the loopback interface up? A namespace made with unshare --net needs: ip link set lo up"
    exit 1
fi
# The client's port is Zotero's, 23119, unless $bbt/client-port names
# Juris-M's, 24119, for a step that plays it; a request for the other fails.
cat > "$tmp/bin/curl" <<STUB
#!/bin/sh
port=\$(cat "$bbt/port")
client=\$(cat "$bbt/client-port" 2>/dev/null || echo 23119)
rewritten=0
for arg do
    shift
    case "\$arg" in
        http://127.0.0.1:\$client/*)
            arg="http://127.0.0.1:\$port/\${arg#http://127.0.0.1:\$client/}"
            rewritten=\$((rewritten + 1)) ;;
    esac
    set -- "\$@" "\$arg"
done
if [ "\$rewritten" -ne 1 ]; then
    echo "stand-in curl: no request for http://127.0.0.1:\$client/ in: \$*" >&2
    exit 7
fi
exec "$real_curl" "\$@"
STUB
chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH" http_proxy=http://127.0.0.1:9 HTTP_PROXY=http://127.0.0.1:9
unset no_proxy NO_PROXY

# One answer of the stand-in changed for one step: misbehave <file> <content>,
# and misbehave <file> alone to restore it.
misbehave() {
    rm -f "$bbt/$1"
    [[ $# -gt 1 ]] && printf '%s' "$2" > "$bbt/$1"
    return 0
}

failures=()
fail() { failures+=("$1"); }

# The style a CSL file names itself by, read with an XML parser rather than
# the driver's own extraction, so the check is not the driver asked about
# itself.
csl_id() {
    python3 - "$1" <<'EOF'
import sys
import xml.etree.ElementTree as ET
ns = {"csl": "http://purl.org/net/xbiblio/csl"}
node = ET.parse(sys.argv[1]).getroot().find("csl:info/csl:id", ns)
print(node.text.strip() if node is not None and node.text else "")
EOF
}

# The style the built document's ZOTERO_PREF_1 names, or nothing.
pref_style_id() {
    unzip -p "$1" docProps/custom.xml 2>/dev/null | python3 -c '
import sys
import xml.etree.ElementTree as ET
custom = ET.fromstring(sys.stdin.read() or "<x/>")
for prop in custom:
    if prop.get("name") == "ZOTERO_PREF_1":
        style = ET.fromstring("".join(prop.itertext())).find("style")
        print(style.get("id") if style is not None else "")
'
}

styles=()
for csl in "$ENGINE_ROOT"/styles/*.csl; do
    name=$(basename "$csl" .csl)
    styles+=("$name")
    # Built through `make docx-live`, as a paper builds it, from a copy of the
    # fixture whose paper.yml names this style. The engine is reached through a
    # link beside the copy, because make cannot include a path with a space.
    doc="$tmp/$name"
    mkdir "$doc"
    cp "$FIXTURE/main.md" "$FIXTURE/paper.yml" "$doc/"
    yq -i ".build.csl = \"$name\"" "$doc/paper.yml"
    ln -s "$ENGINE_ROOT" "$doc/engine"
    out="$doc/build"

    if ! make --no-print-directory -C "$doc" \
        -f "$ENGINE_ROOT/document.mk" ENGINE=engine docx-live > "$doc/log" 2>&1; then
        fail "$name: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
        continue
    fi

    # Zotero looks a document's style up by this id, and fetches it from
    # zotero.org when it has no style of that id. The id the engine's own file
    # declares is the one that names the style the static build used.
    want=$(csl_id "$csl")
    got=$(pref_style_id "$out/main.docx")
    if [[ -z "$want" ]]; then
        fail "$name: styles/$name.csl declares no <id>"
    elif [[ "$got" != "$want" ]]; then
        fail "$name: ZOTERO_PREF_1 names ${got:-no style}, but styles/$name.csl is $want"
    fi

    # The log's count is what tells the author every citation became a field.
    # Pandoc writes a paragraph's fields on one line of document.xml, so the
    # expected count comes from the fixture, never from lines of the output.
    fields=$(python3 -c 'import sys; print(open(sys.argv[1]).read().count("ADDIN ZOTERO_ITEM"))' "$FIXTURE/main.md")
    if ! grep -qF "[driver] $fields Zotero fields in main.docx" "$doc/log"; then
        fail "$name: the log does not count $fields Zotero fields: $(grep 'Zotero fields in main' "$doc/log")"
    fi

    # The reference list is a Zotero field too, written where {#refs} stands,
    # as the Word plugin writes one: a Bibliography paragraph holding the code
    # Zotero recognises by its BIBL prefix and fills on the first Refresh.
    if ! unzip -p "$out/main.docx" word/document.xml | python3 -c '
import re, sys
xml = sys.stdin.read()
paras = [p for p in re.findall(r"<w:p[ >].*?</w:p>", xml, re.S) if "ZOTERO_BIBL" in p]
ok = len(paras) == 1 and "<w:pStyle w:val=\"Bibliography\"" in paras[0] and re.search(
    r"<w:instrText[^>]*> ADDIN ZOTERO_BIBL \{\"uncited\":\[\],\"omitted\":\[\],\"custom\":\[\]\} CSL_BIBLIOGRAPHY </w:instrText>",
    paras[0].replace("&quot;", "\""))
sys.exit(0 if ok else 1)
'; then
        fail "$name: main.docx has no Zotero bibliography field where {#refs} stands"
    fi
done

# A style id holding a double quote must reach ZOTERO_PREF_1 escaped, under
# any bash: from 5.2 an & in a pattern substitution's replacement stands for
# the match. Built with the driver directly, given the file with --csl.
doc="$tmp/quoted-id"
mkdir "$doc"
quoted='http://example.org/styles/a"b'
sed "s|<id>[^<]*</id>|<id>$quoted</id>|" "$ENGINE_ROOT/styles/apa.csl" > "$doc/quoted.csl"
if ! "$ENGINE_ROOT/run-pipeline.sh" --input "$FIXTURE/main.md" \
    --metadata-file "$FIXTURE/paper.yml" --pipeline "$ENGINE_ROOT/pipeline.yml" \
    --format docx --bib-mode live --csl-name quoted --csl "$doc/quoted.csl" \
    --out-main "$doc/main.docx" --out-supplement "$doc/supplement.docx" > "$doc/log" 2>&1; then
    fail "quoted id: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif [[ "$(pref_style_id "$doc/main.docx" 2>&1)" != "$quoted" ]]; then
    fail "quoted id: ZOTERO_PREF_1 names $(pref_style_id "$doc/main.docx" 2>&1 | tail -1), not $quoted"
fi

# A live-citation build that stops leaves none of its temporary files behind. A
# citation escaped in the source reaches the DOCX as citation syntax, which
# Word cannot refresh, so the driver stops with exit 6 without asking Zotero.
# A stand-in mktemp records every file the driver creates.
doc="$tmp/unconverted"
mkdir -p "$doc/bin"
real_mktemp=$(command -v mktemp)
cat > "$doc/bin/mktemp" <<STUB
#!/bin/sh
made=\$("$real_mktemp" "\$@") || exit \$?
echo "\$made" >> "$doc/made"
echo "\$made"
STUB
chmod +x "$doc/bin/mktemp"
printf 'A citation escaped in the source, \\[\\@abcdef\\], reaches Word as text.\n' > "$doc/main.md"
PATH="$doc/bin:$PATH" "$ENGINE_ROOT/run-pipeline.sh" --input "$doc/main.md" \
    --pipeline "$ENGINE_ROOT/pipeline.yml" --format docx --bib-mode live \
    --out-main "$doc/main.docx" --out-supplement "$doc/supplement.docx" > "$doc/log" 2>&1
status=$?
left=()
while IFS= read -r made; do
    [[ -e "$made" ]] && left+=("$made")
done < <(cat "$doc/made" 2>/dev/null)
if [[ $status -ne 6 ]]; then
    fail "unconverted citation: the live build exited $status, not 6: $(tail -2 "$doc/log" | tr '\n' ' ')"
elif ! grep -qF 'main.docx has citations Word cannot refresh' "$doc/log"; then
    fail "unconverted citation: the live build stopped without naming the citation Word cannot refresh"
elif [[ ${#left[@]} -gt 0 ]]; then
    fail "unconverted citation: the stopped build left ${left[*]}"
fi
rm -f "${left[@]+"${left[@]}"}"

# Without build.csl the driver builds in APA, so the advice printed after the
# build names APA's file.
doc="$tmp/no-style"
mkdir "$doc"
cp "$FIXTURE/main.md" "$FIXTURE/paper.yml" "$doc/"
yq -i '.build.csl = ""' "$doc/paper.yml"
ln -s "$ENGINE_ROOT" "$doc/engine"
if ! make --no-print-directory -C "$doc" \
    -f "$ENGINE_ROOT/document.mk" ENGINE=engine docx-live > "$doc/log" 2>&1; then
    fail "no build.csl: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif ! grep -qF "install engine/styles/apa.csl in Zotero" "$doc/log"; then
    fail "no build.csl: the advice names $(grep -o 'install [^ ]*' "$doc/log"), not engine/styles/apa.csl"
fi

# live_doc <name> <paragraph> [style]: a document of one paragraph, under APA
# or the style given, built through make docx-live, its output in $doc/build
# and its log in $doc/log; leaves the exit in $status.
live_doc() {
    doc="$tmp/$1"
    mkdir -p "$doc"
    printf 'title: "%s"\nbuild:\n  csl: %s\n' "$1" "${3:-apa}" > "$doc/paper.yml"
    printf '%s\n' "$2" > "$doc/main.md"
    ln -sfn "$ENGINE_ROOT" "$doc/engine"
    : > "$bbt/requests"
    status=0
    make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine \
        docx-live > "$doc/log" 2>&1 || status=$?
}

# The JSON of each request the stand-in received for citations.
rpc_requests() {
    python3 -c '
import sys, urllib.parse
for line in open(sys.argv[1]):
    if "/better-bibtex/json-rpc?" in line:
        print(urllib.parse.unquote(line.split("?", 1)[1].rstrip("\n")))
' "$bbt/requests"
}

# The names written before the Zotero fields, in order, joined by "|".
in_text_names() {
    unzip -p "$1" word/document.xml 2>/dev/null | python3 -c '
import html, re, sys
xml = sys.stdin.read()
pattern = r"<w:t xml:space=\"preserve\">([^<]*) </w:t></w:r><w:r><w:fldChar w:fldCharType=\"begin\"/>"
print("|".join(html.unescape(n) for n in re.findall(pattern, xml)))
'
}

# zotero.lua asks Better BibTeX for every key the document cites, in one
# request, and each answer becomes a Zotero field naming the item's URI:
# here one bracketed citation and one in-text, whose author's name is written
# before its field.
live_doc lookup 'The engine was described [@lovelace1843], and @lovelace1843 wrote the notes.'
if [[ $status -ne 0 ]]; then
    fail "lookup: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif ! grep -qF "[driver] 2 Zotero fields in main.docx" "$doc/log"; then
    fail "lookup: the log does not count 2 Zotero fields: $(grep 'Zotero fields in main' "$doc/log")"
elif ! unzip -p "$doc/build/main.docx" word/document.xml | python3 -c '
import sys
xml = sys.stdin.read()
ok = xml.count("http://zotero.org/users/local/test/items/LOVELACE") == 2 \
    and "<w:t xml:space=\"preserve\">Lovelace </w:t>" in xml
sys.exit(0 if ok else 1)
'; then
    fail "lookup: main.docx lacks the two fields for the item Zotero returned, or the in-text author"
elif [[ ! -f "$doc/build/numbering.tsv" ]]; then
    fail "lookup: make docx-live wrote no build/numbering.tsv"
fi
# The build asks for nothing but the probe and the one lookup, which names
# the style and the key, and prints no request it makes.
asked=$(cut -d'?' -f1 "$bbt/requests" | tr '\n' ' ')
if [[ "$asked" != "GET /better-bibtex/cayw GET /better-bibtex/json-rpc " ]]; then
    fail "lookup: the build asked the stand-in for: $asked"
elif ! rpc_requests | python3 -c '
import json, sys
r = json.loads(sys.stdin.read())
p = r["params"]
sys.exit(0 if r["method"] == "item.pandoc_filter"
         and p["style"] == "http://www.zotero.org/styles/apa"
         and p["asCSL"] is True and p["citekeys"] == ["lovelace1843"] else 1)
'; then
    fail "lookup: the request for citations is not item.pandoc_filter for lovelace1843 under APA's id: $(rpc_requests)"
elif grep -qF 'json-rpc?' "$doc/log"; then
    fail "lookup: the build log prints the request's address"
fi

# Better BibTeX formats the citations under a style Zotero has installed, and
# installing the engine's vancouver.csl installs nlm-citation-sequence, the id
# the file declares. The lookup asks for that id, not for the file's name.
live_doc lookup-numeric 'The engine was described [@lovelace1843].' vancouver
if [[ $status -ne 0 ]]; then
    fail "lookup under vancouver: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif ! rpc_requests | python3 -c '
import json, sys
p = json.loads(sys.stdin.read())["params"]
sys.exit(0 if p["style"] == "http://www.zotero.org/styles/nlm-citation-sequence" else 1)
'; then
    fail "lookup under vancouver: the request does not ask for vancouver.csl's id: $(rpc_requests)"
fi

# A style of the paper's own, build.csl giving the path to its file, is named
# to Zotero and to Better BibTeX by the id that file declares, and the advice
# after the build names the file as paper.yml gives it.
mkdir -p "$tmp/own-style/styles"
sed 's|<id>[^<]*</id>|<id>http://www.zotero.org/styles/my-journal</id>|' \
    "$ENGINE_ROOT/styles/apa.csl" > "$tmp/own-style/styles/my-journal.csl"
live_doc own-style 'The engine was described [@lovelace1843].' styles/my-journal.csl
if [[ $status -ne 0 ]]; then
    fail "a style of the paper's own: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif [[ "$(pref_style_id "$doc/build/main.docx")" != "http://www.zotero.org/styles/my-journal" ]]; then
    fail "a style of the paper's own: ZOTERO_PREF_1 names $(pref_style_id "$doc/build/main.docx")"
elif ! rpc_requests | python3 -c '
import json, sys
p = json.loads(sys.stdin.read())["params"]
sys.exit(0 if p["style"] == "http://www.zotero.org/styles/my-journal" else 1)
'; then
    fail "a style of the paper's own: the request does not ask for its id: $(rpc_requests)"
elif ! grep -qF "install styles/my-journal.csl in Zotero" "$doc/log"; then
    fail "a style of the paper's own: the advice names $(grep -o 'install [^ ]*' "$doc/log")"
fi

# The name written before an in-text citation is the author part of the
# citation Better BibTeX gives, custom.author, which it fills under an
# author-date style.
live_doc in-text-name 'As @curie1903 and @hilbert1928 showed.'
names=$(in_text_names "$doc/build/main.docx")
if [[ $status -ne 0 ]]; then
    fail "in-text names: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif [[ "$names" != "Curie & Curie|Hilbert et al." ]]; then
    fail "in-text names: the names before the fields are '$names', not Better BibTeX's 'Curie & Curie|Hilbert et al.'"
fi

# Where Better BibTeX leaves custom.author empty, author_in_text_name builds
# the name from the item's authors: one surname, two joined by "and", the
# first and "et al." for three or more, and an institution by its name.
misbehave custom-author empty
live_doc in-text-built 'As @lovelace1843, @curie1903, @hilbert1928 and @who1948 showed.'
misbehave custom-author
names=$(in_text_names "$doc/build/main.docx")
want="Lovelace|Curie and Curie|Hilbert et al.|World Health Organization"
if [[ $status -ne 0 ]]; then
    fail "in-text names built: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif [[ "$names" != "$want" ]]; then
    fail "in-text names built: the names before the fields are '$names', not '$want'"
fi

# A key Zotero does not have, or has twice, stops the build with exit 6 and is
# named with the lines that cite it, as the static build names a key that
# references.bib lacks.
live_doc unresolved "$(printf '%s\n' "Found [@lovelace1843] and missing [@nosuch2020]." "" \
    "Held twice [@twice2020], and missing again, as @nosuch2020 showed.")"
# GNU make 4 names the makefile and its line before the target; make 3.81
# names the target alone.
if [[ $status -eq 0 ]]; then
    fail "unresolved keys: the live build succeeded"
elif ! grep -qE 'make(\[[0-9]+\])?: \*\*\* \[([^]]*: )?docx-live\] Error 6' "$doc/log"; then
    fail "unresolved keys: the live build did not stop with exit 6: $(tail -2 "$doc/log" | tr '\n' ' ')"
fi
for said in "lines 1, 3: @nosuch2020 is not in your Zotero library" \
    "line 3: @twice2020 names more than one item in your Zotero library"; do
    grep -qF "$said" "$doc/log" || fail "unresolved keys: the live build did not say: $said"
done
grep -qF "@lovelace1843" "$doc/log" && fail "unresolved keys: the live build names @lovelace1843, which Zotero has"

# A request for citations that Better BibTeX does not answer with items stops
# the build with exit 6 and says so, with Better BibTeX's reason, rather than
# naming every key as missing from the library: an HTTP error, which curl -f
# fails on; a body that is not JSON; and a JSON-RPC error, here for a style
# Zotero has not installed, which is how Better BibTeX answers one.
sed 's|<id>[^<]*</id>|<id>http://www.zotero.org/styles/apa-local</id>|' \
    "$ENGINE_ROOT/styles/apa.csl" > "$tmp/apa-local.csl"
for failure in "status|json-rpc-status|500|curl" "body|json-rpc-body|Internal error|Internal error" \
    "style||| CSL style \"http://www.zotero.org/styles/apa-local\" not found"; do
    IFS='|' read -r what file content reason <<< "$failure"
    [[ -n "$file" ]] && misbehave "$file" "$content"
    doc="$tmp/failed-$what"
    mkdir -p "$doc"
    printf 'Cited [@lovelace1843] and [@curie1903].\n' > "$doc/main.md"
    style=(--csl-name apa)
    [[ "$what" == style ]] && style=(--csl-name apa-local --csl "$tmp/apa-local.csl")
    status=0
    "$ENGINE_ROOT/run-pipeline.sh" --input "$doc/main.md" --pipeline "$ENGINE_ROOT/pipeline.yml" \
        --format docx --bib-mode live "${style[@]}" \
        --out-main "$doc/main.docx" --out-supplement "$doc/supplement.docx" > "$doc/log" 2>&1 || status=$?
    [[ -n "$file" ]] && misbehave "$file"
    if [[ $status -ne 6 ]]; then
        fail "a failed request ($what): the live build exited $status, not 6: $(tail -2 "$doc/log" | tr '\n' ' ')"
    elif ! grep -qF "Better BibTeX did not answer the request for citations" "$doc/log" \
        || ! grep -F "could not fetch Zotero items" "$doc/log" | grep -qF -- "$reason"; then
        fail "a failed request ($what): the build did not report the request, with '$reason': $(grep ERROR "$doc/log" | head -3 | tr '\n' ' ')"
    elif grep -qF "is not in your Zotero library" "$doc/log"; then
        fail "a failed request ($what): the build blamed the keys"
    fi
    # A style Zotero has not installed is fixed by installing it, and the
    # build says which file; any other failure is Better BibTeX's.
    advice="The citekeys are not the problem"
    [[ "$what" == style ]] && advice="$tmp/apa-local.csl in Zotero once"
    grep -qF -- "$advice" "$doc/log" || fail "a failed request ($what): the build did not advise: $advice"
done

# refresh-bib.sh, behind `make bib`, against the stand-in: the collection
# Projects/Test holds one item and Projects/Empty none.
bib="$tmp/bib"
mkdir -p "$bib"

# A server on Zotero's port that is not Better BibTeX answers the probe with
# something other than "ready", and must stop the refresh with exit 4.
misbehave probe "No endpoint found"
"$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$bib/not-bbt.bib" > "$bib/log" 2>&1
status=$?
misbehave probe
if [[ $status -ne 4 ]]; then
    fail "refresh-bib: a probe answered other than 'ready' exited $status, not 4"
elif [[ -e "$bib/not-bbt.bib" ]]; then
    fail "refresh-bib: a probe answered other than 'ready' wrote a bibliography"
fi

# A refreshed references.bib holds the collection's entries, and takes the
# mode any new file gets under the umask, not the 0600 of the temporary file
# it is written to first.
"$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$bib/references.bib" > "$bib/log" 2>&1
status=$?
want=$(printf '%o' $((0666 & ~$(umask))))
got=$(python3 -c 'import os, sys; print(format(os.stat(sys.argv[1]).st_mode & 0o777, "o"))' "$bib/references.bib" 2>/dev/null)
if [[ $status -ne 0 ]]; then
    fail "refresh-bib: the refresh exited $status: $(tail -2 "$bib/log" | tr '\n' ' ')"
elif ! grep -q '^@article{lovelace1843,' "$bib/references.bib"; then
    fail "refresh-bib: references.bib does not hold the collection's entry"
elif ! grep -qF "1 entries from 'Projects/Test'" "$bib/log"; then
    fail "refresh-bib: the refresh did not report its one entry: $(tail -1 "$bib/log")"
elif [[ "$got" != "$want" ]]; then
    fail "refresh-bib: references.bib has mode $got, not $want"
fi

# make bib, through document.mk, refreshes the document's references.bib from
# the collection paper.yml names.
doc="$tmp/make-bib"
mkdir -p "$doc"
printf 'title: "Bib"\nbuild:\n  zotero-collection: Projects/Test\n' > "$doc/paper.yml"
ln -s "$ENGINE_ROOT" "$doc/engine"
if ! make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine bib \
    > "$doc/log" 2>&1; then
    fail "make bib: failed: $(tail -2 "$doc/log" | tr '\n' ' ')"
elif ! grep -q '^@article{lovelace1843,' "$doc/references.bib" 2>/dev/null; then
    fail "make bib: references.bib does not hold Projects/Test's entry"
fi

# A report's type holding an acronym reaches the reference list as Zotero
# holds it, "PASS Protocol", without the braces Better BibTeX's BibTeX export
# wraps it in and pandoc would print.
"$ENGINE_ROOT/refresh-bib.sh" "Projects/Reports" "$bib/reports.bib" > "$bib/log" 2>&1
printf -- '---\nnocite: "@*"\n---\n' > "$bib/reports.md"
listed=$(pandoc "$bib/reports.md" --citeproc --bibliography "$bib/reports.bib" \
    --csl "$ENGINE_ROOT/styles/apa.csl" --to plain --wrap=none 2>&1)
if ! grep -qF "PASS Protocol" <<< "$listed" || grep -qF "{" <<< "$listed"; then
    fail "refresh-bib: a report's type is not printed as Zotero holds it: $listed"
fi

# A collection with no entries, or a path Better BibTeX has no collection
# for, must stop the refresh and leave the existing references.bib as it
# was, since the build would otherwise cite against an empty bibliography.
cp "$bib/references.bib" "$bib/kept.bib"
for export in "6|Projects/Empty|exported no entries" \
    "5|Projects/Nosuch|returned HTTP 404 for 'Projects/Nosuch'"; do
    IFS='|' read -r code collection says <<< "$export"
    "$ENGINE_ROOT/refresh-bib.sh" "$collection" "$bib/references.bib" > "$bib/log" 2>&1
    status=$?
    if [[ $status -ne $code ]]; then
        fail "refresh-bib: $collection exited $status, not $code"
    elif ! grep -qF "$says" "$bib/log"; then
        fail "refresh-bib: $collection stopped without saying: $says"
    elif ! cmp -s "$bib/references.bib" "$bib/kept.bib"; then
        fail "refresh-bib: $collection changed references.bib"
    fi
done

# With zotero: client: jurism in paper.yml, the driver's probe, zotero.lua's
# lookup, make bib and refresh-bib.sh all ask Juris-M's port, 24119, where
# the stand-in curl now answers, and nothing asks Zotero's.
misbehave client-port 24119
doc="$tmp/jurism"
mkdir -p "$doc"
printf 'title: "Juris-M"\nzotero:\n  client: jurism\nbuild:\n  csl: apa\n  zotero-collection: Projects/Test\n' > "$doc/paper.yml"
printf 'The engine was described [@lovelace1843].\n' > "$doc/main.md"
ln -s "$ENGINE_ROOT" "$doc/engine"
: > "$bbt/requests"
status=0
make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine docx-live \
    > "$doc/log" 2>&1 || status=$?
asked=$(cut -d'?' -f1 "$bbt/requests" | tr '\n' ' ')
if [[ $status -ne 0 ]]; then
    fail "Juris-M: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif [[ "$asked" != "GET /better-bibtex/cayw GET /better-bibtex/json-rpc " ]]; then
    fail "Juris-M: the live build asked the stand-in for: $asked"
fi
if ! make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine bib \
    > "$doc/log" 2>&1; then
    fail "Juris-M: make bib failed: $(tail -2 "$doc/log" | tr '\n' ' ')"
elif ! grep -q '^@article{lovelace1843,' "$doc/references.bib" 2>/dev/null; then
    fail "Juris-M: make bib did not write Projects/Test's entry"
fi
if ! "$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$doc/direct.bib" jurism > "$doc/log" 2>&1; then
    fail "Juris-M: refresh-bib.sh failed: $(tail -2 "$doc/log" | tr '\n' ' ')"
fi
misbehave client-port

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL live — the live-citation DOCX, built against a stand-in for Zotero"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS live (${styles[*]})"
exit 0
