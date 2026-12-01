#!/usr/bin/env bash
# check-study.sh — build documents the way a study repository holds them.
#
# A study repository keeps one folder per document (protocol/, analysis-plan/,
# manuscript/), each with its own paper.yml and main.md, and one engine at its
# root, shared by all of them. Each document is built from the root with
# `make -C <document> <target>`, so the engine runs with the document folder as
# its working directory and sits one level above it rather than inside it.
#
# This assembles such a repository in a temporary directory, from the
# documents under tests/study/ and a copy of this engine, and builds every
# document through docx and pdf, and through submit when its paper.yml names a
# journal. While one document builds, the rest of the repository is locked:
# the other documents and the files at the root cannot be read, the root can be
# passed through but not listed or written, and the engine cannot be written.
# A build that reads or writes outside its own folder, other than reading the
# engine, therefore fails. A snapshot of everything outside the folder, compared after the
# build, catches a write the permissions did not stop.
#
# Usage: check-study.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="$ENGINE_ROOT/tests/study"

# The space is deliberate: a study kept under "My Studies/" must build.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-study.XXXXXX") || { echo "[study] ERROR: cannot create a temporary directory" >&2; exit 2; }
STUDY="$tmp/a study"

unlock() {
    [[ -d "$STUDY" ]] || return 0
    chmod u+rwx "$STUDY"
    find "$STUDY" -mindepth 1 -maxdepth 1 -type d -exec chmod u+rwx {} +
    find "$STUDY" -mindepth 1 -maxdepth 1 -type f -exec chmod u+rw {} +
    chmod -R u+w "$STUDY/engine"
}
trap 'unlock; rm -rf "$tmp"' EXIT

failures=()
fail() { failures+=("$1"); }

# The engine is copied rather than linked, so it sits at engine/ exactly as a
# submodule does. Its tests stay behind, because a study's engine never runs
# them from inside a document build.
mkdir -p "$STUDY/engine"
for entry in "$ENGINE_ROOT"/* "$ENGINE_ROOT/.yamllint"; do
    case "$(basename "$entry")" in tests | __pycache__) continue ;; esac
    cp -R "$entry" "$STUDY/engine/"
done

documents=()
for dir in "$FIXTURE"/*/; do
    doc=$(basename "$dir")
    cp -R "${dir%/}" "$STUDY/$doc"
    cp "$FIXTURE/document.mk" "$STUDY/$doc/Makefile"
    documents+=("$doc")
done
cp "$FIXTURE/root.mk" "$STUDY/Makefile"

# Files a careless engine might reach for at the root of a repository.
echo "not a manuscript" > "$STUDY/README.md"
cp "$FIXTURE/manuscript/paper.yml" "$STUDY/paper.yml"
cp "$FIXTURE/manuscript/references.bib" "$STUDY/references.bib"

# A reference document for the protocol alone, marked so the check can tell
# whose styles a built document carries.
MARKER="StudyProtocolReferenceDoc"
pandoc -o "$STUDY/protocol/reference-doc.docx" --print-default-data-file reference.docx
python3 - "$STUDY/protocol/reference-doc.docx" "$MARKER" <<'PY'
import sys, zipfile
path, marker = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(path) as zf:
    parts = {n: zf.read(n) for n in zf.namelist()}
styles = parts["word/styles.xml"].decode()
parts["word/styles.xml"] = styles.replace(
    'w:asciiTheme="minorHAnsi"', f'w:ascii="{marker}"', 1
).encode()
with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
    for name, data in parts.items():
        zf.writestr(name, data)
PY

if [[ "$(id -u)" -eq 0 ]]; then
    echo "[study] NOTE: running as root, which permissions do not bind;"
    echo "[study]       only the snapshot can catch a write outside the document."
fi

# Every path outside the document, with a checksum for each file, so a write
# that the permissions did not stop still shows.
snapshot() {
    local doc="$1"
    (cd "$STUDY" && find . -path "./$doc" -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
        if [[ -f "$p" ]]; then echo "$p $(cksum < "$p")"; else echo "$p"; fi
    done)
}

lock() {
    local doc="$1"
    chmod -R a-w "$STUDY/engine"
    find "$STUDY" -mindepth 1 -maxdepth 1 ! -name "$doc" ! -name engine -exec chmod 000 {} +
    chmod 0111 "$STUDY"
}

# The text of a built DOCX's XML parts, where a title or a path would show.
docx_xml() { unzip -p "$1" '*.xml' 2>/dev/null; }

# Whether the text on stdin names the study or the engine beside it. grep
# reads to the end rather than stopping at the first match, as -q would:
# under pipefail the writer, killed by the closed pipe, would turn a path
# found early in a long document into no path at all.
records_path() { grep -F -e "$STUDY" -e "../engine" >/dev/null; }

# A path at the start of a document longer than a pipe's buffer must still be
# found.
probe="$tmp/probe.docx"
python3 - "$probe" "$STUDY" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as zf:
    zf.writestr("docProps/core.xml", f"<subject>{sys.argv[2]}</subject>\n")
    zf.writestr("word/document.xml", "<w:t>filler</w:t>\n" * 100000)
PY
docx_xml "$probe" | records_path || fail "the path check misses a path early in a long document"

for doc in "${documents[@]}"; do
    targets=(docx pdf)
    journal=$(yq -r '.build.journal // ""' "$STUDY/$doc/paper.yml")
    [[ -n "$journal" ]] && targets+=(submit)

    before=$(snapshot "$doc")
    log=$(mktemp "$tmp/log.XXXXXX") || { echo "[study] ERROR: cannot create a temporary file" >&2; exit 2; }
    lock "$doc"
    for target in "${targets[@]}"; do
        if ! (cd "$STUDY" && make -C "$doc" "$target") > "$log" 2>&1; then
            fail "$doc: make -C $doc $target failed"$'\n'"$(tail -15 "$log" | sed 's/^/         /')"
        fi
    done
    unlock
    rm -f "$log"

    [[ "$before" == "$(snapshot "$doc")" ]] \
        || fail "$doc: the build changed something outside $doc/"

    build="$STUDY/$doc/build"
    expected=(main.docx main.pdf)
    [[ -n "$journal" ]] && expected+=("submission-$journal.zip")
    # A supplementary DOCX exactly when the document has a supplement, whose
    # bundle then carries it.
    if grep -qF '{#sec:supp}' "$STUDY/$doc/main.md"; then
        expected+=(supplement.docx)
        if [[ -n "$journal" ]] && ! unzip -l "$build/submission-$journal.zip" 2>/dev/null \
            | grep -q 'supplementary-material\.docx'; then
            fail "$doc: the bundle lacks the supplement"
        fi
    elif [[ -e "$build/supplement.docx" ]]; then
        fail "$doc: $doc has no supplement, and its build wrote supplement.docx"
    fi
    for out in "${expected[@]}"; do
        [[ -f "$build/$out" ]] || fail "$doc: $doc/build/$out was not written"
    done
    [[ -f "$build/main.docx" ]] || continue

    # Each document carries its own metadata, and none of its neighbour's.
    xml=$(docx_xml "$build/main.docx")
    own=$(yq -r '.title' "$STUDY/$doc/paper.yml")
    grep -qF "$own" <<< "$xml" || fail "$doc: main.docx lacks its own title, \"$own\""
    for other in "${documents[@]}"; do
        [[ "$other" == "$doc" ]] && continue
        theirs=$(yq -r '.title' "$STUDY/$other/paper.yml")
        grep -qF "$theirs" <<< "$xml" && fail "$doc: main.docx carries the title of $other"
    done

    # Only a document with its own reference document is styled by it.
    if [[ -f "$STUDY/$doc/reference-doc.docx" ]]; then
        grep -qF "$MARKER" <<< "$xml" || fail "$doc: main.docx ignores $doc/reference-doc.docx"
    else
        grep -qF "$MARKER" <<< "$xml" && fail "$doc: main.docx is styled by another document's reference-doc.docx"
    fi

    # Where the study sits on this machine must not travel with the document.
    for out in "$build/main.docx" "$build/supplement.docx"; do
        [[ -f "$out" ]] || continue
        if docx_xml "$out" | records_path; then
            fail "$doc: $(basename "$out") records a path into the study"
        fi
    done
    if [[ -f "$build/main.pdf" ]] && pdftotext "$build/main.pdf" - 2>/dev/null | records_path; then
        fail "$doc: main.pdf records a path into the study"
    fi
done

# The root's Makefile, through study.mk, finds every folder that holds a
# paper.yml and cleans and builds each, without a list of documents to keep.
root_log=$(mktemp "$tmp/log.XXXXXX") || { echo "[study] ERROR: cannot create a temporary file" >&2; exit 2; }
if ! (cd "$STUDY" && make --no-print-directory clean) > "$root_log" 2>&1; then
    fail "root: make clean failed"$'\n'"$(tail -15 "$root_log" | sed 's/^/         /')"
fi
for doc in "${documents[@]}"; do
    [[ -e "$STUDY/$doc/build" ]] && fail "root: make clean left $doc/build"
done
if ! (cd "$STUDY" && make --no-print-directory docs) > "$root_log" 2>&1; then
    fail "root: make docs failed"$'\n'"$(tail -15 "$root_log" | sed 's/^/         /')"
fi
help=$(cd "$STUDY" && make --no-print-directory help 2>&1)
grep -qxF "make docs    build the DOCX and the PDF of every document: ${documents[*]}" <<< "$help" \
    || fail "root: make help does not list exactly the folders that hold a paper.yml: $help"
for doc in "${documents[@]}"; do
    for out in main.docx main.pdf; do
        [[ -f "$STUDY/$doc/build/$out" ]] || fail "root: make docs did not write $doc/build/$out"
    done
    grep -qw -- "$doc" <<< "$help" || fail "root: make help does not name $doc"
done
rm -f "$root_log"

# A Makefile may add its own lines to `help` after the include, as
# study-template's root Makefile does, and keeps the engine's.
for where in "$STUDY/${documents[0]}" "$STUDY"; do
    printf 'help::\n\t@echo "make own-target  added after the include"\n' >> "$where/Makefile"
    help=$(make --no-print-directory -C "$where" help 2>&1)
    if ! grep -qF "make own-target" <<< "$help" || ! grep -qF "make clean" <<< "$help"; then
        fail "help: a help:: rule after the include does not extend the engine's list in ${where#"$tmp"/}: $help"
    fi
done

# Without typst on PATH, make pdf says so, with where to get it, before it
# builds anything. PATH holds the system's folders and a link to yq, which
# make reads paper.yml with.
no_typst="$tmp/no-typst"
mkdir "$no_typst"
ln -s "$(command -v yq)" "$no_typst/yq"
if out=$(PATH="$no_typst:/usr/bin:/bin" make --no-print-directory -C "$STUDY/${documents[0]}" pdf 2>&1); then
    fail "no typst: make pdf succeeded"
elif ! grep -qF "[paper] ERROR: typst not on PATH" <<< "$out" \
    || ! grep -qF "https://github.com/typst/typst#installation" <<< "$out"; then
    fail "no typst: make pdf does not say typst is missing and where to get it: $out"
elif grep -qF "[driver]" <<< "$out"; then
    fail "no typst: make pdf ran the driver before saying typst is missing"
fi

# A paper.yml that is not YAML is named as such, with yq's own message and
# its line, by every target that reads it. yq 4.54.3 gives the line as
# L4.C7 and yq 4.44.3 as "line 4:". make reads the settings
# when it parses document.mk, so without the check make submit would report an
# empty build.journal instead.
broken="$STUDY/broken"
cp -R "$FIXTURE/protocol" "$broken"
cp "$FIXTURE/document.mk" "$broken/Makefile"
printf 'title: "Broken"\nbuild:\n  journal: aje\n   csl: vancouver\n' > "$broken/paper.yml"
for target in docx pdf submit bib; do
    if out=$(make --no-print-directory -C "$broken" "$target" 2>&1); then
        fail "invalid paper.yml: make $target succeeded"
    elif ! grep -qF "[paper] ERROR: paper.yml is not valid YAML:" <<< "$out" \
        || ! grep -qE 'L4\.C[0-9]+|line 4:' <<< "$out"; then
        fail "invalid paper.yml: make $target does not print yq's error with its line: $out"
    fi
done
rm -rf "$broken"

# An engine submodule that was never checked out is an empty folder. The
# document's Makefile and the root's must then say how to fetch it, since the
# engine cannot report its own absence.
bare="$tmp/bare"
mkdir -p "$bare/engine" "$bare/doc"
cp "$FIXTURE/document.mk" "$bare/doc/Makefile"
cp "$FIXTURE/root.mk" "$bare/Makefile"
for where in "$bare/doc" "$bare"; do
    if out=$(make --no-print-directory -C "$where" help 2>&1); then
        fail "empty engine: make in ${where#"$tmp"/} succeeded"
    elif ! grep -qF "git submodule update --init" <<< "$out"; then
        fail "empty engine: make in ${where#"$tmp"/} does not say to fetch the submodule: $out"
    fi
done

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL study — documents built beside a shared engine"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS study (${documents[*]}, engine one level up, built alone and from the root)"
exit 0
