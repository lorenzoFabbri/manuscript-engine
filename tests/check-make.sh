#!/usr/bin/env bash
# check-make.sh — what document.mk and study.mk say when a document is not
# ready to build, and what their remaining targets run.
#
# Each step copies a document of one sentence, removes or empties one thing,
# runs one target through the file a document's Makefile includes, and asserts
# that make stops, says what is wrong and builds nothing. The targets whose
# work is another program's, `make lint` and `make check`, are checked for
# what they run: lint through a stand-in uvx that records its arguments,
# check through `make -n`, since running the suite from inside the suite
# would never end.
#
# Usage: check-make.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-make.XXXXXX") \
    || { echo "[make-check] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT
# As make reports its folders: with every link resolved, /tmp as /private/tmp.
tmp=$(cd "$tmp" && pwd -P)

failures=()
fail() { failures+=("$1"); }

# A document that builds: one sentence, a build: block, a bibliography, and
# the engine linked beside it as `engine`.
fresh() {
    local doc="$tmp/$1"
    rm -rf "$doc"
    mkdir -p "$doc"
    printf 'A sentence.\n' > "$doc/main.md"
    printf 'title: "%s"\nbuild:\n  csl: apa\n  journal: lancet-comment\n  zotero-collection: Projects/Test\n' \
        "$1" > "$doc/paper.yml"
    : > "$doc/references.bib"
    ln -s "$ENGINE_ROOT" "$doc/engine"
    echo "$doc"
}

# expect <name> <document> <target> <text the output must hold> [PATH]
# make must fail, say the text, and leave build/ without a document in it.
expect() {
    local name="$1" doc="$2" target="$3" says="$4" path="${5:-$PATH}" out
    if out=$(PATH="$path" make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" \
        ENGINE=engine "$target" 2>&1); then
        fail "$name: make $target succeeded"
    elif ! grep -qF -- "$says" <<< "$out"; then
        fail "$name: make $target did not say: $says; it said: $(tail -3 <<< "$out" | tr '\n' ' ')"
    elif compgen -G "$doc/build/*.docx" > /dev/null || compgen -G "$doc/build/*.pdf" > /dev/null; then
        fail "$name: make $target built a document"
    fi
}

# document.mk needs ENGINE before anything else can be found.
doc=$(fresh guard)
if out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE= docx 2>&1); then
    fail "no ENGINE: make docx succeeded"
elif ! grep -qF "set ENGINE to the engine's folder before including document.mk" <<< "$out"; then
    fail "no ENGINE: document.mk did not say to set ENGINE: $out"
fi

# A folder of links to every command in /usr/bin and /bin but the ones named,
# for a PATH that lacks a tool. A system folder cannot simply be listed, since
# a system may install the tool there, as GitHub's Ubuntu runner does yq.
system_without() {
    local dir=$1 cmd name
    shift
    mkdir -p "$dir"
    for cmd in /usr/bin/* /bin/*; do
        name=${cmd##*/}
        [[ -x "$cmd" && ! -e "$dir/$name" ]] || continue
        [[ " $* " == *" $name "* ]] && continue
        ln -s "$cmd" "$dir/$name"
    done
}

# Without yq, every target that reads paper.yml says so. PATH holds the
# system's commands and typst, so make pdf reaches the yq check.
system_without "$tmp/no-yq" yq
ln -sf "$(command -v typst)" "$tmp/no-yq/typst"
no_yq="$tmp/no-yq"
for target in docx docx-live pdf submit bib; do
    expect "no yq" "$(fresh no-yq-doc)" "$target" "[paper] ERROR: yq not on PATH; paper.yml cannot be read." "$no_yq"
done

# Without pandoc-crossref, every target that builds names it and where to
# get it, before the driver runs. PATH holds the system's commands and the
# other tools a build calls.
system_without "$tmp/no-crossref" pandoc-crossref
for tool in yq pandoc typst python3; do ln -sf "$(command -v "$tool")" "$tmp/no-crossref/$tool"; done
no_crossref="$tmp/no-crossref"
for target in docx docx-live pdf submit; do
    for says in "[paper] ERROR: pandoc-crossref not on PATH" \
        "https://github.com/lierdakil/pandoc-crossref/releases"; do
        expect "no pandoc-crossref" "$(fresh no-crossref-doc)" "$target" "$says" "$no_crossref"
    done
done

# Each file a target needs, missing, and the settings it needs, empty.
for target in docx docx-live pdf submit bib; do
    doc=$(fresh no-paper-yml)
    rm "$doc/paper.yml"
    expect "no paper.yml" "$doc" "$target" "[paper] ERROR: paper.yml missing"
done
for target in docx docx-live pdf submit; do
    doc=$(fresh no-main-md)
    rm "$doc/main.md"
    expect "no main.md" "$doc" "$target" "[paper] ERROR: main.md missing"
    doc=$(fresh no-build-block)
    printf 'title: "No build block"\n' > "$doc/paper.yml"
    expect "no build: block" "$doc" "$target" "[paper] ERROR: paper.yml has no build: block"
done
for target in docx pdf submit; do
    doc=$(fresh no-bib)
    rm "$doc/references.bib"
    expect "no references.bib" "$doc" "$target" "[paper] ERROR: references.bib missing; run 'make bib'"
done
doc=$(fresh no-journal)
yq -i '.build.journal = ""' "$doc/paper.yml"
expect "no journal" "$doc" submit "paper.yml names no journal (build.journal is empty)"
# A journal no profile names, in the engine or beside paper.yml, stops make
# submit listing the keys of both.
doc=$(fresh no-profile)
yq -i '.build.journal = "nosuch"' "$doc/paper.yml"
mkdir -p "$doc/submission-rules"
printf 'journal_key: mine\ndisplay_name: Mine\n' > "$doc/submission-rules/mine.yml"
for says in "[packager] ERROR: no profile for journal 'nosuch'" \
    "This paper's own profiles: mine" "The engine's profiles: aje, ajph,"; do
    expect "no profile" "$doc" submit "$says"
done

# A profile in submission-rules/ beside paper.yml is used before the engine's
# of the same key, and for a key the engine lacks, and make submit says which
# file it used. It is checked as the engine's are.
own_profile() {
    doc=$(fresh "own-profile-$1")
    yq -i ".build.journal = \"$1\"" "$doc/paper.yml"
    mkdir -p "$doc/submission-rules"
    printf '%b' "$2" > "$doc/submission-rules/$1.yml"
}
for journal in lancet-comment mine; do
    own_profile "$journal" "journal_key: $journal\ndisplay_name: The paper's own $journal\nbundle_format: none\n"
    if ! out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine submit 2>&1); then
        fail "a profile of the paper's own ($journal): make submit failed: $(grep ERROR <<< "$out" | head -3 | tr '\n' ' ')"
        continue
    fi
    for says in "[packager] packaging for The paper's own $journal" \
        "[packager] profile: $doc/submission-rules/$journal.yml"; do
        [[ "$(grep -cF -- "$says" <<< "$out")" -eq 1 ]] \
            || fail "a profile of the paper's own ($journal): make submit did not say once: $says"
    done
    [[ -d "$doc/build/submission-$journal" ]] \
        || fail "a profile of the paper's own ($journal): no folder bundle, which the profile asks for"
done
own_profile mine 'journal_key: mine\ndisplay_name: Mine\nlimits:\n  abstract: 200\n'
expect "a profile of the paper's own with an unknown key" "$doc" submit "mine.yml has unrecognised keys: limits"
doc=$(fresh no-collection)
yq -i '.build.zotero-collection = ""' "$doc/paper.yml"
expect "no collection" "$doc" bib "[paper] ERROR: set build.zotero-collection in paper.yml"

# cites <document> <targets…>: builds the targets, leaving the main DOCX's
# text and the PDF's in $docx_text and $pdf_text, or fails and returns 1.
cites() {
    local doc="$1" out; shift
    docx_text="" pdf_text=""
    if ! out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" \
        ENGINE=engine "$@" 2>&1); then
        fail "$(basename "$doc"): make $* failed: $(grep ERROR <<< "$out" | head -3 | tr '\n' ' ')"
        return 1
    fi
    [[ -f "$doc/build/main.docx" ]] && docx_text=$(pandoc "$doc/build/main.docx" --to plain --wrap=none 2>/dev/null)
    [[ -f "$doc/build/main.pdf" ]] && pdf_text=$(pdftotext "$doc/build/main.pdf" - 2>/dev/null)
    return 0
}
lovelace='@article{lovelace1843,\n  author = {Lovelace, Ada},\n  title = {Notes on the analytical engine},\n  year = {1843}\n}\n'

# Without build.csl, or with it empty, make docx and make pdf cite in APA, as
# make docx-live does: "(Lovelace, 1843)", where pandoc's own default, Chicago
# author-date, prints "(Lovelace 1843)".
for setting in absent empty; do
    doc=$(fresh "no-style-$setting")
    if [[ "$setting" == absent ]]; then
        yq -i 'del(.build.csl)' "$doc/paper.yml"
    else
        yq -i '.build.csl = ""' "$doc/paper.yml"
    fi
    printf 'As shown [@lovelace1843].\n' > "$doc/main.md"
    # shellcheck disable=SC2059 # the entry's newlines are printf's escapes
    printf "$lovelace" > "$doc/references.bib"
    cites "$doc" docx pdf || continue
    grep -qF "(Lovelace, 1843)" <<< "$docx_text" \
        || fail "build.csl $setting: the DOCX does not cite in APA: $(grep -F 'As shown' <<< "$docx_text")"
    grep -qF "(Lovelace, 1843)" <<< "$pdf_text" \
        || fail "build.csl $setting: the PDF does not cite in APA: $(grep -F 'As shown' <<< "$pdf_text")"
done

# build.csl may give the path to a .csl file from the document's folder, and
# make docx, make pdf and make submit cite with it: here a copy of
# vancouver.csl kept as styles/my-journal.csl, which numbers the citation
# where APA, the style without build.csl, names the author.
doc=$(fresh own-style)
mkdir -p "$doc/styles"
cp "$ENGINE_ROOT/styles/vancouver.csl" "$doc/styles/my-journal.csl"
yq -i '.build.csl = "styles/my-journal.csl"' "$doc/paper.yml"
printf 'As shown [@lovelace1843].\n' > "$doc/main.md"
# shellcheck disable=SC2059 # the entry's newlines are printf's escapes
printf "$lovelace" > "$doc/references.bib"
if cites "$doc" docx pdf submit; then
    submitted=$(pandoc "$doc/build/submission/main.docx" --to plain --wrap=none 2>/dev/null)
    for output in DOCX PDF submission; do
        case "$output" in
            DOCX) text="$docx_text" ;;
            PDF) text="$pdf_text" ;;
            submission) text="$submitted" ;;
        esac
        grep -qF "As shown (1)." <<< "$text" \
            || fail "a style of the paper's own: the $output does not cite with it: $(grep -F 'As shown' <<< "$text")"
    done
fi

# A name the engine does not ship, and a path to a file that is not there,
# stop every build before it starts, naming what build.csl gave and the
# styles the engine ships.
for style in "harvard|which is not a style the engine ships" \
    "styles/none.csl|and $tmp/bad-style/styles/none.csl is not there" \
    "../styles/apa|which is neither a style the engine ships nor a path ending in .csl"; do
    for target in docx docx-live pdf submit; do
        doc=$(fresh bad-style)
        yq -i ".build.csl = \"${style%%|*}\"" "$doc/paper.yml"
        expect "build.csl ${style%%|*}" "$doc" "$target" "build.csl in paper.yml names ${style%%|*}, ${style#*|}"
        expect "build.csl ${style%%|*}" "$doc" "$target" "The engine ships ama, apa, nature and vancouver."
    done
done

# build.typst-theme may give the path to a .typ file from the document's
# folder, or an absolute one, and make pdf lays the document out with it:
# here a copy of default.typ kept as themes/mine.typ, which prints one line
# the engine's theme does not.
doc=$(fresh own-theme)
mkdir -p "$doc/themes"
awk '$0 == "$body$" { print "Set in a theme of the paper."; print "" } { print }' \
    "$ENGINE_ROOT/templates/typst/default.typ" > "$doc/themes/mine.typ"
for theme in themes/mine.typ "$doc/themes/mine.typ"; do
    yq -i ".build.typst-theme = \"$theme\"" "$doc/paper.yml"
    cites "$doc" pdf || continue
    grep -qF "Set in a theme of the paper." <<< "$pdf_text" \
        || fail "build.typst-theme $theme: the PDF is not laid out with it"
done

# A name the engine does not ship, a path to a file that is not there, and a
# path not ending in .typ stop make pdf before it builds, naming what
# build.typst-theme gave and the themes the engine ships.
for theme in "nosuch|which is not a theme the engine ships" \
    "themes/none.typ|and $tmp/bad-theme/themes/none.typ is not there" \
    "../themes/mine|which is neither a theme the engine ships nor a path ending in .typ"; do
    doc=$(fresh bad-theme)
    yq -i ".build.typst-theme = \"${theme%%|*}\"" "$doc/paper.yml"
    expect "build.typst-theme ${theme%%|*}" "$doc" pdf "build.typst-theme in paper.yml names ${theme%%|*}, ${theme#*|}"
    expect "build.typst-theme ${theme%%|*}" "$doc" pdf "The engine ships default."
done

# In the PDF, under each line spacing, a paragraph is set apart from the next:
# the distance from the last line of one paragraph to the first of the next
# exceeds the distance between two lines of one paragraph by at least half
# the 12pt type. The first paragraph wraps onto several lines, so the
# distance between its lines can be read.
for spacing in single 1.5 double; do
    doc=$(fresh "paragraphs-$spacing")
    yq -i ".build.line-spacing = \"$spacing\"" "$doc/paper.yml"
    { printf 'lorem%.0s ' {1..80}; printf '\n\nOmega ends here.\n'; } > "$doc/main.md"
    cites "$doc" pdf || continue
    gap=$(pdftotext -bbox "$doc/build/main.pdf" - | python3 -c '
import re, sys
rows = {}
for x0, y1, word in re.findall(r"xMin=\"([\d.]+)\" yMin=\"[\d.]+\" xMax=\"[\d.]+\" yMax=\"([\d.]+)\">([^<]*)<", sys.stdin.read()):
    if float(x0) >= 2.5 / 2.54 * 72 - 1:
        rows.setdefault(word, set()).add(float(y1))
lorem, omega = sorted(rows.get("lorem", ())), sorted(rows.get("Omega", ()))
if len(lorem) < 3 or len(omega) != 1:
    print(f"unreadable: {len(lorem)} lines of the first paragraph, {len(omega)} of the second")
else:
    print(f"{omega[0] - lorem[-1] - (lorem[1] - lorem[0]):.1f}")')
    if ! [[ "$gap" =~ ^-?[0-9.]+$ ]]; then
        fail "paragraphs, $spacing spacing: $gap"
    elif python3 -c 'import sys; sys.exit(float(sys.argv[1]) >= 6)' "$gap"; then
        fail "paragraphs, $spacing spacing: the next paragraph is ${gap}pt further than the next line, less than 6pt"
    fi
done

# make lint runs the pinned yamllint with the engine's settings over paper.yml,
# and fails when it does. The stand-in uvx records each call and exits with
# $UVX_STATUS.
mkdir -p "$tmp/uvx"
cat > "$tmp/uvx/uvx" <<STUB
#!/bin/sh
echo "\$*" >> "$tmp/uvx/calls"
exit \${UVX_STATUS:-0}
STUB
chmod +x "$tmp/uvx/uvx"
yamllint=$(sed -n 's/^YAMLLINT := //p' "$ENGINE_ROOT/linters.mk")
doc=$(fresh lint)
rm -f "$tmp/uvx/calls"
out=$(PATH="$tmp/uvx:$PATH" make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine lint 2>&1)
want="--quiet $yamllint -c $doc/engine/.yamllint $doc/paper.yml"
if [[ "$(cat "$tmp/uvx/calls" 2>/dev/null)" != "$want" ]]; then
    fail "make lint: ran uvx $(cat "$tmp/uvx/calls" 2>/dev/null), not $want"
elif ! grep -qxF "[paper] lint clean" <<< "$out"; then
    fail "make lint: did not say lint clean: $out"
fi
if out=$(UVX_STATUS=1 PATH="$tmp/uvx:$PATH" make --no-print-directory -C "$doc" \
    -f "$ENGINE_ROOT/document.mk" ENGINE=engine lint 2>&1) || grep -qF "lint clean" <<< "$out"; then
    fail "make lint: passed when yamllint failed"
fi

# make check runs the engine's suite, and make clean removes build/.
out=$(make -n --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine check 2>&1)
grep -qF "$doc/engine/tests/run-tests.sh" <<< "$out" || fail "make check: does not run the engine's suite: $out"
mkdir -p "$doc/build" && : > "$doc/build/main.docx"
out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine clean 2>&1)
if [[ -e "$doc/build" ]] || ! grep -qxF "[paper] removed $doc/build" <<< "$out"; then
    fail "make clean: left build/ or did not say so: $out"
fi

# A document's Makefile may add targets after the include, and document.mk
# gives them ROOT, ENGINE_DIR and the pinned SHELLCHECK and YAMLLINT.
doc=$(fresh own-target)
# shellcheck disable=SC2016 # make expands these, not the shell
printf 'ENGINE := engine\ninclude $(ENGINE)/document.mk\nshow:\n\t@echo "$(ROOT)|$(ENGINE_DIR)|$(SHELLCHECK)|$(YAMLLINT)"\n' > "$doc/Makefile"
out=$(make --no-print-directory -C "$doc" show 2>&1)
[[ "$out" == "$doc|$doc/engine|shellcheck-py=="*"|yamllint@"* ]] \
    || fail "a target of the document's own: sees $out, not the document, the engine and the pinned linters"

# make init in a document says in one line that it is one, and changes
# nothing. In paper-template, whose own Makefile defines init while
# .template/init-paper.sh is there, that recipe runs without make warning
# of a second one.
doc=$(fresh init)
before=$(cd "$doc" && find . -path ./engine -prune -o -type f -print0 | sort -z | xargs -0 cksum)
if ! out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" ENGINE=engine init 2>&1); then
    fail "make init in a document: failed: $out"
elif [[ "$(wc -l <<< "$out" | tr -d ' ')" -ne 1 ]] || ! grep -qF "$doc is already a document" <<< "$out"; then
    fail "make init in a document: did not answer in one line that it is one: $out"
elif [[ "$(cd "$doc" && find . -path ./engine -prune -o -type f -print0 | sort -z | xargs -0 cksum)" != "$before" ]]; then
    fail "make init in a document: changed the document"
fi
doc=$(fresh template)
mkdir -p "$doc/.template"
: > "$doc/.template/init-paper.sh"
# shellcheck disable=SC2016 # make expands these, not the shell
printf 'ENGINE := engine\ninclude $(ENGINE)/document.mk\n.PHONY: init\ninit:\n\t@echo "the template'"'"'s init"\n' > "$doc/Makefile"
out=$(make --no-print-directory -C "$doc" init 2>&1)
[[ "$out" == "the template's init" ]] || fail "make init in the template: ran $out, not the template's own recipe alone"

# An ENGINE given as an absolute path is used as it is.
doc=$(fresh absolute)
if ! out=$(make --no-print-directory -C "$doc" -f "$ENGINE_ROOT/document.mk" \
    ENGINE="$ENGINE_ROOT" docx 2>&1); then
    fail "absolute ENGINE: make docx failed: $(tail -3 <<< "$out" | tr '\n' ' ')"
elif [[ ! -f "$doc/build/main.docx" ]]; then
    fail "absolute ENGINE: make docx wrote no build/main.docx"
fi

# study.mk: a study of two documents, each with the Makefile a study carries,
# and the root's Makefile.
study="$tmp/study"
mkdir -p "$study"
ln -s "$ENGINE_ROOT" "$study/engine"
cp "$ENGINE_ROOT/tests/study/root.mk" "$study/Makefile"
for name in alpha beta; do
    mkdir -p "$study/$name"
    printf 'A sentence of %s.\n' "$name" > "$study/$name/main.md"
    printf 'title: "%s"\nbuild:\n  csl: apa\n' "$name" > "$study/$name/paper.yml"
    : > "$study/$name/references.bib"
    cp "$ENGINE_ROOT/tests/study/document.mk" "$study/$name/Makefile"
done

if out=$(make --no-print-directory -C "$study" -f "$ENGINE_ROOT/study.mk" ENGINE= help 2>&1); then
    fail "no ENGINE: study.mk's make help succeeded"
elif ! grep -qF "set ENGINE to the engine's folder before including study.mk" <<< "$out"; then
    fail "no ENGINE: study.mk did not say to set ENGINE: $out"
fi

# make <document> builds that document's DOCX and PDF, and no other's.
if ! out=$(make --no-print-directory -C "$study" alpha 2>&1); then
    fail "make alpha: failed: $(tail -3 <<< "$out" | tr '\n' ' ')"
elif [[ ! -f "$study/alpha/build/main.docx" ]] || [[ ! -f "$study/alpha/build/main.pdf" ]]; then
    fail "make alpha: did not write alpha's DOCX and PDF"
elif [[ -e "$study/beta/build" ]]; then
    fail "make alpha: built beta too"
fi

# make lint lints every document, and stops at the first that fails.
rm -f "$tmp/uvx/calls"
out=$(PATH="$tmp/uvx:$PATH" make --no-print-directory -C "$study" lint 2>&1)
calls=$(grep -c yamllint "$tmp/uvx/calls" 2>/dev/null)
if [[ "$calls" -ne 2 ]] || ! grep -qF "$study/alpha/paper.yml" "$tmp/uvx/calls" \
    || ! grep -qF "$study/beta/paper.yml" "$tmp/uvx/calls"; then
    fail "study make lint: linted $(cat "$tmp/uvx/calls" 2>/dev/null), not alpha's and beta's paper.yml"
fi
rm -f "$tmp/uvx/calls"
if UVX_STATUS=1 PATH="$tmp/uvx:$PATH" make --no-print-directory -C "$study" lint > /dev/null 2>&1; then
    fail "study make lint: passed when yamllint failed"
elif [[ "$(grep -c yamllint "$tmp/uvx/calls")" -ne 1 ]]; then
    fail "study make lint: went on after the first document failed"
fi

# make check at the root runs the engine's suite once.
out=$(make -n --no-print-directory -C "$study" check 2>&1)
[[ "$(grep -c "tests/run-tests.sh" <<< "$out")" -eq 1 ]] \
    || fail "study make check: does not run the engine's suite once: $out"

# An absolute ENGINE at the root finds the same documents and the same suite.
out=$(make --no-print-directory -C "$study" -f "$ENGINE_ROOT/study.mk" ENGINE="$ENGINE_ROOT" help 2>&1)
grep -qF "build the DOCX and the PDF of every document: alpha beta" <<< "$out" \
    || fail "absolute ENGINE at the root: make help lists $out"
out=$(make -n --no-print-directory -C "$study" -f "$ENGINE_ROOT/study.mk" ENGINE="$ENGINE_ROOT" check 2>&1)
grep -qxF "\"$ENGINE_ROOT/tests/run-tests.sh\"" <<< "$out" \
    || fail "absolute ENGINE at the root: make check runs $out"

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL make — document.mk's and study.mk's messages and targets"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS make"
exit 0
