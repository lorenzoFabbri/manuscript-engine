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
# Written as the driver and the layout script print it, without a doubled
# slash from a TMPDIR that ends in one.
tmp=$(cd "$tmp" && pwd -P)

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
expect "an absent Typst theme" 3 "build.typst-theme in paper.yml names nosuch, which is not a theme the engine ships"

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
run_docx "" --colour blue
expect "an argument the driver does not know" 2 "unknown arg: --colour"
run_docx "" --bib-mode zotero
expect "a --bib-mode the driver does not know" 2 "--bib-mode must be static or live (got zotero)"
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" --format typst \
    --bib-mode live --out "$tmp/main.pdf" > "$tmp/log" 2>&1 || status=$?
expect "live citations asked of the PDF" 2 "--bib-mode live writes Zotero fields, which only a DOCX holds"

# drive <arguments>: the driver with these arguments and no others.
drive() {
    status=0
    "$DRIVER" "$@" > "$tmp/log" 2>&1 || status=$?
}
drive --input "$tmp/nosuch.md" --pipeline "$PIPELINE" --format docx
expect "an --input that is not there" 2 "--input $tmp/nosuch.md not found"
drive --input "$tmp/main.md" --format docx
expect "no --pipeline" 2 "--pipeline required"
drive --input "$tmp/main.md" --pipeline "$tmp/nosuch.yml" --format docx
expect "a --pipeline that is not there" 2 "--pipeline $tmp/nosuch.yml not found"
drive --input "$tmp/main.md" --pipeline "$PIPELINE"
expect "no --format" 2 "--format required (docx | typst)"
drive --input "$tmp/main.md" --pipeline "$PIPELINE" --format docx --out-supplement "$tmp/s.docx"
expect "a DOCX build without --out-main" 2 "--out-main required for --format docx"
drive --input "$tmp/main.md" --pipeline "$PIPELINE" --format docx --out-main "$tmp/m.docx"
expect "a DOCX build without --out-supplement" 2 "--out-supplement required for --format docx"
drive --input "$tmp/main.md" --pipeline "$PIPELINE" --format typst
expect "a PDF build without --out" 2 "--out required for --format typst"

# A paper.yml yq cannot read stops the build before the layout is guessed,
# and so does a results file setting yq cannot read, played by a yq that
# fails on that one question.
printf 'build: [\n' > "$tmp/not-yaml.yml"
run_docx "" --metadata-file "$tmp/not-yaml.yml"
expect "a paper.yml that is not YAML" 3 "cannot read build.line-numbers from $tmp/not-yaml.yml"
mkdir -p "$tmp/yq-results"
cat > "$tmp/yq-results/yq" <<STUB
#!/bin/sh
case "\$*" in *results-file*) echo "Error: stand-in failure" >&2; exit 1 ;; esac
exec "$real_yq" "\$@"
STUB
chmod +x "$tmp/yq-results/yq"
printf 'build:\n  csl: apa\n' > "$tmp/plain.yml"
run_docx "$tmp/yq-results" --metadata-file "$tmp/plain.yml"
expect "a results file setting yq cannot read" 3 "cannot read build.results-file from $tmp/plain.yml"

# A reference document that is not a Word file cannot carry the layout, and
# the build stops rather than lose it.
printf 'not a zip\n' > "$tmp/bogus.docx"
run_docx "" --reference-doc "$tmp/bogus.docx"
expect "a reference document that is not a Word file" 3 "could not write the page layout into a copy of $tmp/bogus.docx"
grep -qF "[layout] ERROR: $tmp/bogus.docx cannot be read as a Word document" "$tmp/log" \
    || fail "a reference document that is not a Word file: the layout script did not say why"

# A citation in a build given no bibliography is named, as a key the
# bibliography lacks is.
printf 'As shown [@smith2020].\n' > "$tmp/cites.md"
drive --input "$tmp/cites.md" --pipeline "$PIPELINE" --format docx --bib-mode static \
    --out-main "$tmp/cites.docx" --out-supplement "$tmp/cites-supplement.docx"
expect "a citation with no bibliography" 6 "line 1: @smith2020 is not in the bibliography; the build was given none"

# Typst stopping on something other than the .typ, here a PDF it cannot
# write over a folder, is reported without a word about <stdin>.
mkdir -p "$tmp/folder.pdf"
drive --input "$tmp/main.md" --pipeline "$PIPELINE" --format typst --bib-mode static \
    --out "$tmp/folder.pdf"
expect "Typst stopping on its output" 1 "typst stopped compiling $tmp/folder.typ"
grep -qF 'where it says <stdin>' "$tmp/log" && fail "Typst stopping on its output: the driver speaks of <stdin>"

# An image is found by its path from the folder main.md is in, read with
# pandoc's percent-encoding undone, so a file whose name holds a space is
# found in both outputs. An absolute path stops the build, since Typst reads
# it from the top of the document's folder.
mkdir -p "$tmp/images/figures"
python3 -c 'import base64, sys; open(sys.argv[1], "wb").write(base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=="))' \
    "$tmp/images/figures/my fig.png"
printf '![A figure whose file name holds a space.](figures/my%%20fig.png){#fig:a}\n\nSee @fig:a.\n' \
    > "$tmp/images/main.md"
drive --input "$tmp/images/main.md" --pipeline "$PIPELINE" --format docx --bib-mode static \
    --out-main "$tmp/images/main.docx" --out-supplement "$tmp/images/supplement.docx"
[[ $status -eq 0 ]] || fail "an image whose name holds a space: the DOCX exited $status: $(grep ERROR "$tmp/log" | head -2 | tr '\n' ' ')"
drive --input "$tmp/images/main.md" --pipeline "$PIPELINE" --format typst --bib-mode static \
    --out "$tmp/images/main.pdf"
[[ $status -eq 0 ]] || fail "an image whose name holds a space: the PDF exited $status: $(grep -i error "$tmp/log" | head -2 | tr '\n' ' ')"
printf 'An image by its absolute path: ![](%s)\n' "$tmp/images/figures/my fig.png" | sed 's/ fig/%20fig/' \
    > "$tmp/images/absolute.md"
for format in docx typst; do
    drive --input "$tmp/images/absolute.md" --pipeline "$PIPELINE" --format "$format" --bib-mode static \
        --out-main "$tmp/images/absolute.docx" --out-supplement "$tmp/images/absolute-supplement.docx" \
        --out "$tmp/images/absolute.pdf"
    expect "an image by its absolute path ($format)" 5 "line 1: $tmp/images/figures/my%20fig.png is an absolute path"
done

# A table placeholder with no caption yet still prints its number, and a
# reference to it keeps the prefix and the locator the author wrote, as a
# citation does. Checked here because no paper leaves a caption unwritten.
mkdir -p "$tmp/bare/tables"
cp "$ENGINE_ROOT/tests/papers/causal-cohort/tables/baseline.docx" "$tmp/bare/tables/bare.docx"
printf '::: {#tbl:bare}\n:::\n\nAs [see @tbl:bare, p. 2] shows, and [-@tbl:bare] alone.\n' > "$tmp/bare/main.md"
drive --input "$tmp/bare/main.md" --pipeline "$PIPELINE" --format docx --bib-mode static \
    --out-main "$tmp/bare/main.docx" --out-supplement "$tmp/bare/supplement.docx"
text=$(pandoc "$tmp/bare/main.docx" --to plain --wrap=none 2>/dev/null)
if [[ $status -ne 0 ]]; then
    fail "a placeholder without a caption: the build exited $status: $(grep ERROR "$tmp/log" | head -2 | tr '\n' ' ')"
else
    # Pandoc's smart punctuation joins "p." to its number with a no-break space.
    nbsp=$(printf '\302\240')
    for said in "Table 1." "As see Table 1, p.${nbsp}2 shows, and 1 alone."; do
        grep -qF -- "$said" <<< "$text" || fail "a placeholder without a caption: the DOCX does not read: $said"
    done
fi

# An abstract div under a heading the author wrote is headed by that heading
# alone, in the DOCX and the PDF. Checked here because every paper's abstract
# div opens the manuscript.
mkdir -p "$tmp/headed"
printf '# Abstract\n\n::: {.style-abstract}\nWhat the study found.\n:::\n\n# Introduction\n\nText.\n' \
    > "$tmp/headed/main.md"
for format in docx typst; do
    drive --input "$tmp/headed/main.md" --pipeline "$PIPELINE" --format "$format" --bib-mode static \
        --out-main "$tmp/headed/main.docx" --out-supplement "$tmp/headed/supplement.docx" \
        --out "$tmp/headed/main.pdf"
    if [[ $status -ne 0 ]]; then
        fail "an abstract under the author's heading ($format): the build exited $status"
        continue
    fi
    if [[ "$format" == docx ]]; then
        text=$(pandoc "$tmp/headed/main.docx" --to plain --wrap=none 2>/dev/null)
    else
        text=$(pdftotext "$tmp/headed/main.pdf" - 2>/dev/null)
    fi
    count=$(grep -c '^Abstract$' <<< "$text" || true)
    [[ "$count" -eq 1 ]] || fail "an abstract under the author's heading ($format): headed $count times, not once"
done

# Without an abstract, the keywords line follows the byline and comes before
# the text, whether paper.yml lists the keywords or gives them as one string.
# Checked here because every paper has an abstract.
mkdir -p "$tmp/keywords"
printf '# Introduction\n\nText.\n' > "$tmp/keywords/main.md"
for form in '[alpha beta, gamma]' '"alpha beta, gamma"'; do
    printf 'author:\n  - name: Ada\n    institute: [i1]\ninstitute:\n  - id: i1\n    name: Somewhere Institute\nkeywords: %s\n' \
        "$form" > "$tmp/keywords/paper.yml"
    for format in docx typst; do
        drive --input "$tmp/keywords/main.md" --metadata-file "$tmp/keywords/paper.yml" \
            --pipeline "$PIPELINE" --format "$format" --bib-mode static \
            --out-main "$tmp/keywords/main.docx" --out-supplement "$tmp/keywords/supplement.docx" \
            --out "$tmp/keywords/main.pdf"
        if [[ $status -ne 0 ]]; then
            fail "keywords $form without an abstract ($format): the build exited $status"
            continue
        fi
        if [[ "$format" == docx ]]; then
            text=$(pandoc "$tmp/keywords/main.docx" --to plain --wrap=none 2>/dev/null)
        else
            text=$(pdftotext "$tmp/keywords/main.pdf" - 2>/dev/null)
        fi
        order=$(grep -noE 'Somewhere Institute|Keywords: alpha beta, gamma|Introduction' <<< "$text" \
            | cut -d: -f2- | paste -sd'|' -)
        [[ "$order" == "Somewhere Institute|Keywords: alpha beta, gamma|Introduction" ]] \
            || fail "keywords $form without an abstract ($format): the lines read in the order $order"
    done
done

# Two decisions turn on a file in the engine: a live build needs zotero.lua,
# and a reference document named but not there falls back to the engine's
# templates/reference-doc.docx. A copy of the engine has one and lacks the
# other.
engine="$tmp/engine-copy"
mkdir -p "$engine/templates"
cp -R "$ENGINE_ROOT/filters" "$ENGINE_ROOT/styles" "$engine/"
cp -R "$ENGINE_ROOT/templates/typst" "$engine/templates/"
cp "$ENGINE_ROOT/run-pipeline.sh" "$ENGINE_ROOT/pipeline.yml" "$ENGINE_ROOT/crossref.yml" \
    "$ENGINE_ROOT/reference_layout.py" "$ENGINE_ROOT/last_section.py" "$engine/"
rm "$engine/filters/zotero.lua"
status=0
PATH="$tmp/curl-ready:$PATH" "$engine/run-pipeline.sh" --input "$tmp/main.md" \
    --pipeline "$engine/pipeline.yml" --format docx --bib-mode live \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "a live build without zotero.lua" 3 "live citations need $engine/filters/zotero.lua"
marker="EngineReferenceDoc"
pandoc -o "$engine/templates/reference-doc.docx" --print-default-data-file reference.docx
python3 - "$engine/templates/reference-doc.docx" "$marker" <<'PY'
import sys, zipfile
path, marker = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(path) as zf:
    parts = {n: zf.read(n) for n in zf.namelist()}
styles = parts["word/styles.xml"].decode()
parts["word/styles.xml"] = styles.replace('w:asciiTheme="minorHAnsi"', f'w:ascii="{marker}"', 1).encode()
with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
    for name, data in parts.items():
        zf.writestr(name, data)
PY
status=0
"$engine/run-pipeline.sh" --input "$tmp/main.md" --pipeline "$engine/pipeline.yml" \
    --format docx --bib-mode static --reference-doc "$tmp/absent-reference.docx" \
    --out-main "$tmp/styled.docx" --out-supplement "$tmp/styled-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
if [[ $status -ne 0 ]]; then
    fail "the engine's reference document: the build exited $status: $(tail -2 "$tmp/log" | tr '\n' ' ')"
elif ! unzip -p "$tmp/styled.docx" word/styles.xml | grep -qF "$marker"; then
    fail "the engine's reference document: a reference-doc.docx named but not there did not fall back to it"
fi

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

# zotero: client: in paper.yml names Zotero or Juris-M, whose ports differ;
# any other client stops the live build before it asks either.
printf 'zotero:\n  client: endnote\n' > "$tmp/client.yml"
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/main.md" --metadata-file "$tmp/client.yml" \
    --pipeline "$PIPELINE" --format docx --bib-mode live \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "a client other than Zotero or Juris-M" 3 "zotero.client in client.yml must be zotero or jurism (got endnote)"

# The live build names its style to Zotero by the id the style's CSL file
# declares, so a style file that is not there, or one that declares no <id>,
# stops it rather than leave Zotero to fetch whatever a guessed id names.
status=0
PATH="$tmp/curl-ready:$PATH" "$DRIVER" --input "$tmp/main.md" --pipeline "$PIPELINE" \
    --format docx --bib-mode live --csl-name nosuch \
    --out-main "$tmp/live.docx" --out-supplement "$tmp/live-supplement.docx" \
    > "$tmp/log" 2>&1 || status=$?
expect "a live build whose style file is not there" 3 "build.csl in paper.yml names nosuch, which is not a style the engine ships"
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

# A build that stops removes every output it was asked to write, here each
# left by an earlier build beforehand: on pandoc's failure (exit 5), on each
# of the driver's refusals, and on Typst's, and when the supplement stops
# after the main document was written. A build that succeeds keeps them.
outs="$tmp/outs"
mkdir -p "$outs/figures"
printf 'See @fig:typo.\n' > "$outs/typo.md"
printf '![A figure.](figures/none.png){#fig:a}\n\nSee @fig:a.\n' > "$outs/image.md"
printf 'As shown [@smith2020].\n' > "$outs/cites.md"
printf 'Main text.\n\n# Supplement {#sec:supp}\n\nAs shown [@smith2020].\n' > "$outs/supp-cites.md"
printf '~~~{=typst}\n#let x =\n~~~\n' > "$outs/bad-typst.md"
printf 'Main text.\n\n# Supplement {#sec:supp}\n\nMore text.\n' > "$outs/fine.md"
# leaves <name> <exit> <format> <input> [arguments]: runs the build over stale
# outputs and asserts its exit and that it left none of them.
leaves() {
    local name="$1" want="$2" format="$3" input="$4" file left=()
    shift 4
    local files=("$outs/main.docx" "$outs/supplement.docx" "$outs/numbering.tsv")
    [[ "$format" == typst ]] && files=("$outs/main.pdf")
    for file in "${files[@]}"; do printf 'stale\n' > "$file"; done
    status=0
    "$DRIVER" --input "$outs/$input" --pipeline "$PIPELINE" --format "$format" --bib-mode static \
        --out-main "$outs/main.docx" --out-supplement "$outs/supplement.docx" \
        --out-numbering "$outs/numbering.tsv" --out "$outs/main.pdf" "$@" > "$tmp/log" 2>&1 || status=$?
    for file in "${files[@]}"; do [[ -e "$file" ]] && left+=("$(basename "$file")"); done
    if [[ $status -ne $want ]]; then
        fail "a stopped build ($name): exited $status, not $want: $(grep -i error "$tmp/log" | head -2 | tr '\n' ' ')"
    elif [[ $want -ne 0 ]] && [[ ${#left[@]} -gt 0 ]]; then
        fail "a stopped build ($name): left ${left[*]}"
    elif [[ $want -eq 0 ]] && [[ ${#left[@]} -ne ${#files[@]} ]]; then
        fail "a build that succeeds ($name): wrote ${left[*]:-nothing}, not all of ${files[*]##*/}"
    fi
}
leaves "an image whose file is missing, DOCX" 5 docx image.md
leaves "an image whose file is missing, PDF" 5 typst image.md
leaves "an undefined cross-reference" 7 docx typo.md
leaves "a citation the bibliography lacks" 6 docx cites.md
leaves "a citation the supplement's bibliography lacks" 6 docx supp-cites.md
leaves "an absent citation style, DOCX" 3 docx fine.md --csl "$tmp/nosuch.csl"
leaves "an absent citation style, PDF" 3 typst fine.md --csl "$tmp/nosuch.csl"
leaves "an unknown placement" 2 docx fine.md --placement-tables middle
leaves "Typst stopping" 1 typst bad-typst.md
leaves "a manuscript that builds, DOCX" 0 docx fine.md
leaves "a manuscript that builds, PDF" 0 typst fine.md
grep -qx stale "$outs/main.docx" && fail "a build that succeeds: left the earlier main.docx in place"

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL driver — its refusals"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS driver"
exit 0
