#!/usr/bin/env bash
# check-live.sh — build the live-citation DOCX without Zotero.
#
# The live-citation build asks Better BibTeX for each citation, so a real build
# depends on Zotero running and on what is in its library. What the driver adds
# around those citations does not: the document preferences Zotero reads on
# the first Refresh, and the build log's account of the fields. So the document
# under tests/live/ holds its Zotero fields as raw OpenXML and cites nothing,
# which leaves zotero.lua nothing to ask, and the one probe the driver makes,
# with curl, is answered by a stand-in on PATH. Nothing here opens a connection.
#
# The document is built once per style shipped in styles/, through document.mk,
# and then by the steps below the loop, each of which says what it holds.
#
# Usage: check-live.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="$ENGINE_ROOT/tests/live"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-live.XXXXXX") || { echo "[live] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/bin"
cat > "$tmp/bin/curl" <<'EOF'
#!/bin/sh
# Stands in for Better BibTeX's answer to the driver's probe.
printf 'ready'
EOF
chmod +x "$tmp/bin/curl"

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

    if ! PATH="$tmp/bin:$PATH" make --no-print-directory -C "$doc" \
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
# the match. Built with the driver directly, since make finds styles only in
# the engine's styles/.
doc="$tmp/quoted-id"
mkdir "$doc"
quoted='http://example.org/styles/a"b'
sed "s|<id>[^<]*</id>|<id>$quoted</id>|" "$ENGINE_ROOT/styles/apa.csl" > "$doc/quoted.csl"
if ! PATH="$tmp/bin:$PATH" "$ENGINE_ROOT/run-pipeline.sh" --input "$FIXTURE/main.md" \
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
PATH="$doc/bin:$tmp/bin:$PATH" "$ENGINE_ROOT/run-pipeline.sh" --input "$doc/main.md" \
    --pipeline "$ENGINE_ROOT/pipeline.yml" --format docx --bib-mode live \
    --out-main "$doc/main.docx" --out-supplement "$doc/supplement.docx" > "$doc/log" 2>&1
status=$?
left=()
while IFS= read -r made; do
    [[ -e "$made" ]] && left+=("$made")
done < <(cat "$doc/made" 2>/dev/null)
if [[ $status -ne 6 ]]; then
    fail "unconverted citation: the live build exited $status, not 6: $(tail -2 "$doc/log" | tr '\n' ' ')"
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
if ! PATH="$tmp/bin:$PATH" make --no-print-directory -C "$doc" \
    -f "$ENGINE_ROOT/document.mk" ENGINE=engine docx-live > "$doc/log" 2>&1; then
    fail "no build.csl: the live build failed: $(tail -3 "$doc/log" | tr '\n' ' ')"
elif ! grep -qF "install engine/styles/apa.csl in Zotero" "$doc/log"; then
    fail "no build.csl: the advice names $(grep -o 'install [^ ]*' "$doc/log"), not engine/styles/apa.csl"
fi

# refresh-bib.sh, behind `make bib`, against a stand-in for Better BibTeX:
# a curl that answers the probe with $PROBE_BODY and the collection request
# with $EXPORT_BODY and status $EXPORT_STATUS, by default one BibTeX entry and
# 200.
bib="$tmp/bib"
mkdir -p "$bib/bin"
cat > "$bib/bin/curl" <<'STUB'
#!/bin/sh
out="" fmt="" url=""
entry='@article{key2020, title = {T}, year = {2020}}'
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -w) fmt="$2"; shift 2 ;;
        -m) shift 2 ;;
        -*) shift ;;
        *) url="$1"; shift ;;
    esac
done
case "$url" in
    *cayw*) body="$PROBE_BODY" ;;
    *collection*) body="${EXPORT_BODY-$entry}" ;;
    *) exit 7 ;;
esac
if [ -n "$out" ]; then printf '%s\n' "$body" > "$out"; else printf '%s' "$body"; fi
[ -n "$fmt" ] && printf '%s' "${EXPORT_STATUS:-200}"
exit 0
STUB
chmod +x "$bib/bin/curl"

# A server on Zotero's port that is not Better BibTeX answers the probe with
# something other than "ready", and must stop the refresh with exit 4.
PROBE_BODY="No endpoint found" PATH="$bib/bin:$PATH" \
    "$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$bib/not-bbt.bib" > "$bib/log" 2>&1
status=$?
if [[ $status -ne 4 ]]; then
    fail "refresh-bib: a probe answered other than 'ready' exited $status, not 4"
fi

# A refreshed references.bib takes the mode any new file gets under the
# umask, not the 0600 of the temporary file it is written to first.
PROBE_BODY=ready PATH="$bib/bin:$PATH" \
    "$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$bib/references.bib" > "$bib/log" 2>&1
status=$?
want=$(printf '%o' $((0666 & ~$(umask))))
got=$(python3 -c 'import os, sys; print(format(os.stat(sys.argv[1]).st_mode & 0o777, "o"))' "$bib/references.bib" 2>/dev/null)
if [[ $status -ne 0 ]]; then
    fail "refresh-bib: the refresh exited $status: $(tail -2 "$bib/log" | tr '\n' ' ')"
elif [[ "$got" != "$want" ]]; then
    fail "refresh-bib: references.bib has mode $got, not $want"
fi

# An export with no entries, or one Better BibTeX refuses, must stop the
# refresh and leave the existing references.bib as it was, since the build
# would otherwise cite against an empty bibliography.
cp "$bib/references.bib" "$bib/kept.bib"
for export in "6 200 " "5 404 Collection not found"; do
    read -r code http body <<< "$export"
    cp "$bib/kept.bib" "$bib/references.bib"
    EXPORT_STATUS="$http" EXPORT_BODY="$body" PROBE_BODY=ready PATH="$bib/bin:$PATH" \
        "$ENGINE_ROOT/refresh-bib.sh" "Projects/Test" "$bib/references.bib" > "$bib/log" 2>&1
    status=$?
    if [[ $status -ne $code ]]; then
        fail "refresh-bib: an export answered $http '$body' exited $status, not $code"
    elif ! cmp -s "$bib/references.bib" "$bib/kept.bib"; then
        fail "refresh-bib: an export answered $http '$body' changed references.bib"
    fi
done

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL live — the live-citation DOCX, built without Zotero"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS live (${styles[*]})"
exit 0
