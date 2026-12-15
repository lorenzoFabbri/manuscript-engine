#!/usr/bin/env bash
# run-tests.sh — the engine's test suite: the papers, the results and citation
# cases, the study, the live-citation document, the driver's refusals, the
# make targets' messages, a filter's branch for another pandoc, where a page
# breaks and lists that open a table cell, a footnote or a figure.
#
# Each paper under papers/ is built through document.mk, the targets a paper's
# own Makefile includes, so what is tested is what ships: the same settings read
# from paper.yml, the same driver, the same filter order, the same citeproc
# pass, the same metadata stripping. A harness that assembled the filter list
# itself would test a combination no build performs.
#
# Then, per paper:
#   - a diff against the recorded rendering of the built DOCX. Cheap, and
#     it shows exactly what changed.
#   - check-faithful.py, which compares the built documents against the source.
#     It needs no recorded expectation, so regenerating a rendering while a
#     bug is live cannot turn the bug into the expectation.
#
# Usage: run-tests.sh [--regenerate | --skip-renderings]
#   --regenerate       record each paper's rendering again, after its checks pass
#   --skip-renderings  run every check except the comparison with the recorded
#                      renderings, for a pandoc other than the one in
#                      papers/TOOLING, whose renderings differ for reasons that
#                      are not regressions
# Exit codes: 0 all passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAPERS_DIR="$ENGINE_ROOT/tests/papers"
DRIVER="$ENGINE_ROOT/run-pipeline.sh"
CHECKER="$ENGINE_ROOT/tests/check-faithful.py"
PIPELINE_YML="$ENGINE_ROOT/pipeline.yml"
TOOLING="$PAPERS_DIR/TOOLING"

# Every run builds a PDF and packages a bundle, so typst and pdftotext are as
# required here as pandoc is. A tool missing from this list surfaces as several
# failed builds rather than as one line naming what to install.
for tool in pandoc pandoc-crossref yq typst pdftotext pdfinfo python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "[tests] ERROR: $tool not on PATH" >&2; exit 2; }
done
[[ -d "$PAPERS_DIR" ]] || { echo "[tests] ERROR: no papers at $PAPERS_DIR" >&2; exit 2; }

# The suite runs in a TMPDIR of its own, with a mktemp first on PATH that
# refuses any call whose template is not inside it. macOS's mktemp ignores
# TMPDIR when given no template and writes under /var/folders, so a script
# that calls it bare fails every build in a sandbox that allows only TMPDIR;
# on Linux the same call would pass unseen, which is why the guard asks for
# the template rather than looking at where the file landed.
SUITE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/engine-tests.XXXXXX") \
    || { echo "[tests] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$SUITE_TMP"' EXIT
mkdir "$SUITE_TMP/bin"
cat > "$SUITE_TMP/bin/mktemp" <<GUARD
#!/bin/sh
for arg do last=\$arg; done
case "\${last-}" in
    "$SUITE_TMP"/*) exec "$(command -v mktemp)" "\$@" ;;
esac
echo "mktemp \$*: give mktemp a template under \\\${TMPDIR:-/tmp}" >&2
exit 1
GUARD
chmod +x "$SUITE_TMP/bin/mktemp"
export TMPDIR="$SUITE_TMP" PATH="$SUITE_TMP/bin:$PATH"

REGENERATE=0
SKIP_RENDERINGS=0
for arg in "$@"; do
    case "$arg" in
        --regenerate) REGENERATE=1 ;;
        --skip-renderings) SKIP_RENDERINGS=1 ;;
        *) echo "[tests] ERROR: unknown argument $arg; use --regenerate or --skip-renderings" >&2; exit 2 ;;
    esac
done
if [[ $REGENERATE -eq 1 ]] && [[ $SKIP_RENDERINGS -eq 1 ]]; then
    echo "[tests] ERROR: --regenerate records the renderings that --skip-renderings skips" >&2
    exit 2
fi

# Expected output is a function of the toolchain that produced it: pandoc and
# pandoc-crossref are compiled against each other, and typst renders the PDF the
# cross-reference check reads. Recorded and compared, not merely printed,
# because a version mismatch otherwise produces a diff that reads exactly like a
# regression.
versions="$(pandoc --version | head -1) / $(pandoc-crossref --version 2>/dev/null | head -1 | cut -d' ' -f1-2) / $(typst --version 2>/dev/null | cut -d' ' -f1-2)"
echo "[tests] $versions"
if [[ $REGENERATE -eq 1 ]]; then
    echo "$versions" > "$TOOLING"
elif [[ $SKIP_RENDERINGS -eq 1 ]]; then
    echo "[tests] the recorded renderings are not compared (--skip-renderings)"
elif [[ -f "$TOOLING" ]] && [[ "$(cat "$TOOLING")" != "$versions" ]]; then
    echo "[tests] NOTE: the renderings were recorded with $(cat "$TOOLING")."
    echo "[tests]       A diff below may be that difference rather than a regression."
fi

pass=0
fail=0
failed_names=()

indent() { while IFS= read -r line; do echo "       $line"; done; }

# Each paper is built through document.mk, the file a paper's own Makefile
# includes, with ENGINE pointing from the paper's folder back to this engine.
build_paper() {
    local paper="$1" log="$2"
    rm -rf "$paper/build"
    make --no-print-directory -C "$paper" -f "$ENGINE_ROOT/document.mk" \
        ENGINE=../../.. docx pdf > "$log" 2>&1
}

run_paper() {
    local paper="$1"
    local name
    name=$(basename "$paper")
    local ok=1
    local log
    log=$(mktemp "${TMPDIR:-/tmp}/engine-log.XXXXXX") || { echo "[tests] ERROR: cannot create a temporary file" >&2; exit 2; }

    if ! build_paper "$paper" "$log"; then
        echo "[tests] FAIL $name — build failed"
        indent < "$log"
        rm -f "$log"
        fail=$((fail + 1)); failed_names+=("$name"); return
    fi

    # A font the machine lacks makes Typst warn and fall back, so the same
    # paper would read differently on another machine.
    if grep -q 'unknown font family' "$log"; then
        echo "[tests] FAIL $name — the PDF asks for a font this machine lacks"
        grep 'unknown font family' "$log" | sort -u | indent
        rm -f "$log"
        fail=$((fail + 1)); failed_names+=("$name"); return
    fi
    rm -f "$log"

    # Before the diff against the recorded rendering, always. It reads the
    # manuscript rather than a recording, so it is the one thing that can say a
    # build is wrong before that build is written down as correct.
    local faithful=1
    if ! python3 "$CHECKER" "$paper"; then
        faithful=0
        ok=0
    fi

    for side in main supplement; do
        [[ $SKIP_RENDERINGS -eq 1 ]] && break
        local built="$paper/build/$side.docx"
        local expected="$paper/expected-$side.md"
        [[ -f "$built" ]] || continue

        # A paper without a supplement has no supplementary DOCX to record;
        # check-faithful.py fails it if one was built.
        if [[ "$side" == "supplement" ]] && ! grep -q '{#sec:supp' "$paper/main.md"; then
            continue
        fi

        local actual
        actual=$(mktemp "${TMPDIR:-/tmp}/engine-rendering.XXXXXX") || { echo "[tests] ERROR: cannot create a temporary file" >&2; exit 2; }
        pandoc "$built" --to markdown --wrap=none --output "$actual" 2>/dev/null

        if [[ $REGENERATE -eq 1 ]]; then
            # Recorded only if the checker below passed, so a rendering that
            # lost the manuscript never becomes the expectation. A fixed word
            # floor cannot decide this: a paper that has just been started
            # renders almost nothing and is correct.
            if [[ $faithful -eq 1 ]]; then
                cp "$actual" "$expected"
                echo "[tests] wrote $name/expected-$side.md"
            else
                echo "[tests] ERROR $name/$side is not faithful to its source; refusing to record it"
                ok=0
            fi
            rm -f "$actual"
            continue
        fi

        if [[ ! -f "$expected" ]]; then
            echo "[tests] FAIL $name/$side — no expected-$side.md; run --regenerate and read the diff"
            ok=0; rm -f "$actual"; continue
        fi
        if ! diff -u "$expected" "$actual" > "$actual.diff" 2>&1; then
            echo "[tests] FAIL $name/$side — output differs from the recorded rendering"
            indent < "$actual.diff"
            ok=0
        fi
        rm -f "$actual" "$actual.diff"
    done

    if [[ $ok -eq 1 ]]; then
        [[ $REGENERATE -eq 0 ]] && echo "[tests] PASS $name"
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); failed_names+=("$name")
    fi
}

for paper in "$PAPERS_DIR"/*/; do
    [[ -d "$paper" ]] && [[ -f "$paper/main.md" ]] && run_paper "${paper%/}"
done

# check-faithful.py must report a result span it cannot format as a failed
# check, not end in a traceback that hides every check after it. The build
# stops on such a span, so the checker is run on a copy of a built kitchen-sink
# whose manuscript has lost one span's digits and names a key that is not in
# its results file.
check_checker() {
    local copy="$1/kitchen-sink" log="$1/log" status=0
    cp -R "$PAPERS_DIR/kitchen-sink" "$copy"
    python3 - "$copy/main.md" <<'PY'
import re, sys
from pathlib import Path
path = Path(sys.argv[1])
text = re.sub(r"(\{\.result) digits=\d+", r"\1", path.read_text(), count=1)
text = text.replace("[cohort.events]{.result", "[cohort.nosuch]{.result", 1)
path.write_text(text)
PY
    python3 "$CHECKER" "$copy" > "$log" 2>&1 || status=$?
    if [[ $status -eq 1 ]] && ! grep -q Traceback "$log" \
        && grep -qF '[primary.rr] has no digits' "$log" \
        && grep -qF '[cohort.nosuch] names None, not a number' "$log"; then
        echo "[tests] PASS checker"
        pass=$((pass + 1))
    else
        echo "[tests] FAIL checker — a result span it cannot format, exit $status"
        grep -E 'Traceback|Error|number for every' "$log" | indent
        fail=$((fail + 1)); failed_names+=("checker")
    fi
}
if [[ -d "$PAPERS_DIR/kitchen-sink/build" ]] && [[ $REGENERATE -eq 0 ]]; then
    checker_tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-checker.XXXXXX") \
        || { echo "[tests] ERROR: cannot create a temporary directory" >&2; exit 2; }
    check_checker "$checker_tmp"
    rm -rf "$checker_tmp"
fi

# A number that cannot be traced to the results file must stop the build, so
# each case under results-cases/ is a document that must fail, with a
# `fails-with` file whose every line the build's output has to contain and an
# `exits-with` file holding the exit code it must stop with, or, without
# them, a document that must build. Each sits beside results/, as a
# document does in a study repository, and declares its file as ../results/.
# A case that must stop is built as a DOCX and as a PDF, and must stop alike
# in both; one that must build builds both, and warns of exactly what its
# `warns-with` file holds, or of nothing.
#
# The cases under citation-cases/ are built the same way, with the style their
# paper.yml names and their own references.bib, and so are those under
# source-cases/, which hold mistakes in the source that pandoc would only warn
# about.
run_case() {
    local case_dir="$1"
    local name log out status csl=""
    name="$(basename "$(dirname "$case_dir")")/$(basename "$case_dir")"
    log=$(mktemp "${TMPDIR:-/tmp}/engine-log.XXXXXX") || { echo "[tests] ERROR: cannot create a temporary file" >&2; exit 2; }
    out=$(mktemp -d "${TMPDIR:-/tmp}/engine-case.XXXXXX") || { echo "[tests] ERROR: cannot create a temporary file" >&2; exit 2; }

    local opts=()
    csl=$(yq -r '.build.csl // ""' "$case_dir/paper.yml" 2>/dev/null)
    [[ -n "$csl" ]] && opts+=(--csl-name "$csl" --csl "$ENGINE_ROOT/styles/$csl.csl")
    [[ -f "$case_dir/references.bib" ]] && opts+=(--bibliography "$case_dir/references.bib")

    # The PDF goes into a folder outside the document, as the driver allows a
    # caller to ask.
    build_case() {
        local outputs=(--out-main "$out/main.docx" --out-supplement "$out/supplement.docx")
        [[ "$1" == typst ]] && outputs=(--out "$out/main.pdf")
        "$DRIVER" --input "$case_dir/main.md" --metadata-file "$case_dir/paper.yml" \
            --pipeline "$PIPELINE_YML" --format "$1" --bib-mode static \
            "${opts[@]+"${opts[@]}"}" "${outputs[@]}"
    }

    local ok=1 want="" format
    [[ -f "$case_dir/exits-with" ]] && want=$(tr -d '[:space:]' < "$case_dir/exits-with")
    for format in docx typst; do
        status=0
        echo "--- $format" >> "$log"
        build_case "$format" > "$log.$format" 2>&1 || status=$?
        cat "$log.$format" >> "$log"
        if [[ -f "$case_dir/fails-with" ]]; then
            if [[ $status -eq 0 ]]; then
                echo "[tests] FAIL $name ($format) — built, and should have stopped"
                ok=0
            elif [[ "$status" != "$want" ]]; then
                echo "[tests] FAIL $name ($format) — stopped with exit $status, where exits-with says ${want:-nothing}"
                ok=0
            else
                while IFS= read -r expected; do
                    [[ -z "$expected" ]] && continue
                    if ! grep -qF -- "$expected" "$log.$format"; then
                        echo "[tests] FAIL $name ($format) — the build stopped without saying: $expected"
                        ok=0
                    fi
                done < "$case_dir/fails-with"
                # The author is told what to fix; a Lua stack traceback after
                # it names lines of the engine, which they cannot act on.
                if grep -q 'stack traceback' "$log.$format"; then
                    echo "[tests] FAIL $name ($format) — the build stopped with a Lua stack traceback"
                    ok=0
                fi
            fi
        elif [[ $status -ne 0 ]]; then
            echo "[tests] FAIL $name ($format) — did not build"
            ok=0
        else
            # A case that builds says every line of its warns-with file, and
            # warns of nothing else.
            local warned expected_count=0
            warned=$(grep -c '\] WARNING ' "$log.$format")
            if [[ -f "$case_dir/warns-with" ]]; then
                while IFS= read -r expected; do
                    [[ -z "$expected" ]] && continue
                    expected_count=$((expected_count + 1))
                    if ! grep -qF -- "$expected" "$log.$format"; then
                        echo "[tests] FAIL $name ($format) — the build did not warn: $expected"
                        ok=0
                    fi
                done < "$case_dir/warns-with"
            fi
            if [[ "$warned" -ne "$expected_count" ]]; then
                echo "[tests] FAIL $name ($format) — the build gave $warned warnings, where warns-with holds $expected_count"
                ok=0
            fi
        fi
        rm -f "$log.$format"
    done

    if [[ $ok -eq 1 ]]; then
        echo "[tests] PASS $name"
        pass=$((pass + 1))
    else
        indent < "$log"
        fail=$((fail + 1)); failed_names+=("$name")
    fi
    rm -rf "$log" "$out"
}

for case_dir in "$ENGINE_ROOT/tests/results-cases"/*/ "$ENGINE_ROOT/tests/citation-cases"/*/ \
    "$ENGINE_ROOT/tests/source-cases"/*/; do
    [[ -f "$case_dir/main.md" ]] && run_case "${case_dir%/}"
done

# Each paper above is the root of its own folder. A study repository puts
# several documents beside one engine instead; check-study.sh builds that
# layout and fails on any build that reaches outside its document's folder.
if "$ENGINE_ROOT/tests/check-study.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("study")
fi

# The live-citation build, with a stand-in for Zotero's answer, for what the
# driver writes around the fields: the style Zotero is told to use, the count
# of fields in the build log, and the bibliography field.
if "$ENGINE_ROOT/tests/check-live.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("live")
fi

# The driver's refusals, each on a one-line document with one thing wrong,
# which no paper that builds can show.
if "$ENGINE_ROOT/tests/check-driver.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("driver")
fi

# What document.mk and study.mk say when a document is not ready, and what
# their remaining targets run.
if "$ENGINE_ROOT/tests/check-make.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("make")
fi

# checklist-anchor.lua's branch for the pandoc this machine does not have,
# run with the version the filter reads set to each side of 3.12.
if "$ENGINE_ROOT/tests/check-pandoc-version.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("pandoc-version")
fi

# The byline each form of author and institute paper.yml may take gives,
# where the papers write one form only.
if "$ENGINE_ROOT/tests/check-authors.sh"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed_names+=("authors")
fi

# Tables, figures and equations taller than a page, which no paper holds.
if python3 "$ENGINE_ROOT/tests/check-page-breaks.py"; then
    echo "[tests] PASS page breaks"
    pass=$((pass + 1))
else
    echo "[tests] FAIL page breaks"
    fail=$((fail + 1)); failed_names+=("page breaks")
fi

# Landscape pages around tables written, placed and taller than a page, in
# the main text, inside a style div, and at the end of the supplement.
if python3 "$ENGINE_ROOT/tests/check-landscape.py"; then
    echo "[tests] PASS landscape"
    pass=$((pass + 1))
else
    echo "[tests] FAIL landscape"
    fail=$((fail + 1)); failed_names+=("landscape")
fi

# Lists that open a table cell, a footnote or a figure, which no paper holds.
if python3 "$ENGINE_ROOT/tests/check-opening-lists.py"; then
    echo "[tests] PASS opening lists"
    pass=$((pass + 1))
else
    echo "[tests] FAIL opening lists"
    fail=$((fail + 1)); failed_names+=("opening lists")
fi

echo ""
echo "[tests] summary: $pass passed, $fail failed"

if [[ $fail -gt 0 ]]; then
    echo "[tests] failed:"
    for name in "${failed_names[@]}"; do echo "  - $name"; done
    exit 1
fi
exit 0
