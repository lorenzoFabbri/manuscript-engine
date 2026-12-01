#!/usr/bin/env bash
# check-driver.sh — the driver's refusals, each on a document of one line.
#
# A paper that builds cannot show that the driver stops where it must, so each
# step here calls run-pipeline.sh with one thing wrong and asserts its exit
# code and what it says. Stand-ins first on PATH play the programs whose
# answers a step needs to control.
#
# Usage: check-driver.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DRIVER="$ENGINE_ROOT/run-pipeline.sh"
PIPELINE="$ENGINE_ROOT/pipeline.yml"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-driver.XXXXXX") \
    || { echo "[driver-check] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT

failures=()
fail() { failures+=("$1"); }

printf 'A sentence.\n' > "$tmp/main.md"

# Runs the driver on a DOCX build of $tmp/main.md with the extra arguments
# given, after PATH is prefixed with $1 (or nothing), and leaves its exit code
# in $status and its output in $tmp/log.
status=0
run_docx() {
    local bin="$1"; shift
    status=0
    PATH="${bin:+$bin:}$PATH" "$DRIVER" --input "$tmp/main.md" \
        --pipeline "$PIPELINE" --format docx --bib-mode static "$@" \
        --out-main "$tmp/main.docx" --out-supplement "$tmp/supplement.docx" \
        > "$tmp/log" 2>&1 || status=$?
}

# expect <name> <exit code> <text the output must hold>
expect() {
    if [[ $status -ne $2 ]]; then
        fail "$1: exited $status, not $2: $(tail -2 "$tmp/log" | tr '\n' ' ')"
    elif ! grep -qF -- "$3" "$tmp/log"; then
        fail "$1: exited $2 without saying: $3"
    fi
}

# yq stand-ins: each answers --version as given and hands every other call to
# the real yq.
real_yq=$(command -v yq)
yq_answering() {
    local bin="$tmp/$1"
    mkdir -p "$bin"
    cat > "$bin/yq" <<STUB
#!/bin/sh
if [ "\$1" = "--version" ]; then
$2
    exit 0
fi
exec "$real_yq" "\$@"
STUB
    chmod +x "$bin/yq"
}

# Debian's and Ubuntu's yq, kislyuk's jq wrapper, must be refused by name.
yq_answering kislyuk "    echo 'yq 3.4.3'"
run_docx "$tmp/kislyuk"
expect "kislyuk's yq" 3 "this needs mikefarah/yq v4"

# mikefarah's yq whose answer runs past a pipe's buffer must be accepted. The
# probe that reads it must not stop at the first match, or under pipefail the
# writer it leaves on a closed pipe dies and fails the probe. The stand-in
# writes its whole answer from one process, as yq does.
yq_answering long-version "    exec python3 -c 'print(\"yq (https://github.com/mikefarah/yq/) version v4.44.3\\n\" + \"padding\\n\" * 100000)'"
run_docx "$tmp/long-version"
[[ $status -eq 0 ]] || fail "a long yq --version: the driver exited $status: $(grep ERROR "$tmp/log" | head -2 | tr '\n' ' ')"

# pandoc-crossref reports an undefined reference and carries on, printing
# ¿fig:typo? in the text, so the driver has to stop on its report.
printf 'See @fig:typo.\n' > "$tmp/typo.md"
status=0
"$DRIVER" --input "$tmp/typo.md" --pipeline "$PIPELINE" --format docx \
    --bib-mode static --out-main "$tmp/typo.docx" \
    --out-supplement "$tmp/typo-supplement.docx" > "$tmp/log" 2>&1 || status=$?
expect "an undefined cross-reference" 7 "fig:typo"

# A pipeline.yml that cannot be read, or that names no filter or a filter that
# is not there, would otherwise build a document with filters missing.
printf 'filters: [\n' > "$tmp/unreadable.yml"
printf 'filters: []\n' > "$tmp/empty.yml"
printf 'filters:\n  - name: nosuch\n    path: filters/nosuch.lua\n' > "$tmp/absent.yml"
run_docx "" --pipeline "$tmp/unreadable.yml"
expect "an unreadable pipeline.yml" 3 "cannot read filters from"
run_docx "" --pipeline "$tmp/empty.yml"
expect "a pipeline.yml with no filters" 3 "declares no filters"
run_docx "" --pipeline "$tmp/absent.yml"
expect "a pipeline.yml naming an absent filter" 3 "filter not found"

# A named style or theme that is not on disk stops the build. Pandoc's own
# default would reformat every reference, or the page, without a word.
run_docx "" --csl "$tmp/nosuch.csl" --csl-name nosuch
expect "an absent citation style" 3 "citation style not found"
status=0
"$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" --format typst \
    --bib-mode static --theme nosuch --out "$tmp/main.pdf" > "$tmp/log" 2>&1 || status=$?
expect "an absent Typst theme" 3 "typst theme not found"

# typst missing from PATH is named before pandoc runs, and nothing is said
# about <stdin>, which only typst's own messages hold. PATH holds the system's
# folders and links to the other tools the driver calls.
mkdir "$tmp/no-typst"
for tool in pandoc pandoc-crossref yq; do ln -s "$(command -v "$tool")" "$tmp/no-typst/$tool"; done
status=0
PATH="$tmp/no-typst:/usr/bin:/bin" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" \
    --format typst --bib-mode static --out "$tmp/main.pdf" > "$tmp/log" 2>&1 || status=$?
expect "typst missing from PATH" 3 "typst is not on PATH"
grep -qF '<stdin>' "$tmp/log" && fail "typst missing from PATH: the driver speaks of <stdin>"
grep -qF 'Building typst PDF' "$tmp/log" && fail "typst missing from PATH: the driver ran pandoc first"

# Typst calls the file it compiles <stdin>, and the driver says which file
# that is: here raw Typst in the manuscript that does not parse.
printf '~~~{=typst}\n#let x =\n~~~\n' > "$tmp/bad-typst.md"
status=0
"$DRIVER" --input "$tmp/bad-typst.md" --pipeline "$PIPELINE" --format typst \
    --bib-mode static --out "$tmp/bad-typst.pdf" > "$tmp/log" 2>&1 || status=$?
expect "Typst stopping on the .typ" 1 "where it says <stdin>, it means $tmp/bad-typst.typ"

# The arguments make passes, each missing or wrong.
status=0
"$DRIVER" --pipeline "$PIPELINE" --format docx > "$tmp/log" 2>&1 || status=$?
expect "no --input" 2 "--input required"
run_docx "" --format pdf
expect "an unknown format" 2 "--format must be docx or typst"
run_docx "" --bibliography
expect "a flag without its value" 2 "--bibliography needs a value"

# A form for the journal's manuscript the filter does not know, or one asked
# of the PDF, which is the co-authors' copy and shows everything in place.
run_docx "" --placement-tables middle
expect "an unknown placement" 2 "--placement-tables must be inline, end or separate"
status=0
"$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" --format typst \
    --bib-mode static --placement-figures end --out "$tmp/main.pdf" > "$tmp/log" 2>&1 || status=$?
expect "a placement asked of the PDF" 2 "--placement-figures arranges a DOCX for a journal"

# A layout setting in paper.yml the driver does not know stops both outputs,
# where taking the default would ignore what the author asked for.
for setting in "line-numbers: yes|build.line-numbers in bad-layout.yml must be true or false (got yes)" \
    "line-spacing: 2|build.line-spacing in bad-layout.yml must be single, 1.5 or double (got 2)" \
    "page-numbers: on|build.page-numbers in bad-layout.yml must be true or false (got on)"; do
    printf 'build:\n  %s\n' "${setting%%|*}" > "$tmp/bad-layout.yml"
    run_docx "" --metadata-file "$tmp/bad-layout.yml"
    expect "${setting%%|*} in the DOCX" 3 "${setting#*|}"
    status=0
    "$DRIVER" --input "$tmp/main.md" --metadata-file "$tmp/bad-layout.yml" --pipeline "$PIPELINE" \
        --format typst --bib-mode static --out "$tmp/main.pdf" > "$tmp/log" 2>&1 || status=$?
    expect "${setting%%|*} in the PDF" 3 "${setting#*|}"
done

# The live-citation build, against a stand-in curl for Better BibTeX's probe.
for answer in ready nope; do
    mkdir -p "$tmp/curl-$answer"
    printf '#!/bin/sh\nprintf %s\n' "$answer" > "$tmp/curl-$answer/curl"
    chmod +x "$tmp/curl-$answer/curl"
done

# Something on Zotero's port that is not Better BibTeX would resolve nothing.
status=0
PATH="$tmp/curl-nope:$PATH" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" \
    --format docx --bib-mode live --out-main "$tmp/live.docx" \
    --out-supplement "$tmp/live-supplement.docx" > "$tmp/log" 2>&1 || status=$?
expect "a probe not answered by Better BibTeX" 4 "did not answer as Better BibTeX"

# The live build names its style to Zotero by the id the style's CSL file
# declares, so a style file that is not there, or one that declares no <id>,
# stops it rather than leave Zotero to fetch whatever a guessed id names.
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" \
    --format docx --bib-mode live --csl-name nosuch \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "a live build whose style file is not there" 3 "$ENGINE_ROOT/styles/nosuch.csl is not there"
sed 's|<id>[^<]*</id>||' "$ENGINE_ROOT/styles/apa.csl" > "$tmp/no-id.csl"
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" \
    --format docx --bib-mode live --csl-name no-id --csl "$tmp/no-id.csl" \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "a live build whose style declares no <id>" 3 "$tmp/no-id.csl declares no <id>"
[[ -e "$tmp/live.docx" ]] && fail "a live build without a style id wrote live.docx"

# Under a numeric style the live build stops on an in-text citation as the
# static build does, before zotero.lua asks Zotero for anything.
printf 'As @smith2020 showed.\n' > "$tmp/narrative.md"
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/narrative.md" --pipeline "$PIPELINE" \
    --format docx --bib-mode live --csl-name vancouver \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "an in-text citation in a live build under Vancouver" 5 "@smith2020 is an in-text citation"

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL driver — its refusals"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS driver"
exit 0
