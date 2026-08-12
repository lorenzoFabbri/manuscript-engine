#!/usr/bin/env bash
# run-tests.sh — golden tests for the whole pipeline.
#
# Each case is a manuscript run through every filter in pipeline.yml, in order,
# exactly as a build does, and rendered to markdown. The result is diffed
# against a committed expected output.
#
# Whole-document cases rather than per-filter ones, because the failures that
# matter happen between filters: a caption rebuilt by one filter before another
# reads it, an item numbered in the wrong sequence, a reference that resolves
# only when its target is at the top level.
#
# Layout:
#   cases/<case-name>/
#     main.md              the manuscript
#     paper.yml            optional; metadata for the case
#     expected-main.md     the main pass
#     expected-supplement.md   optional; the supplement pass
#
# Exit codes: 0 all passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CASES_DIR="$ENGINE_ROOT/tests/cases"
PIPELINE_YML="$ENGINE_ROOT/pipeline.yml"

command -v pandoc >/dev/null 2>&1 || { echo "[tests] ERROR: pandoc not on PATH" >&2; exit 2; }
command -v yq >/dev/null 2>&1 || { echo "[tests] ERROR: yq not on PATH" >&2; exit 2; }
[[ -d "$CASES_DIR" ]] || { echo "[tests] ERROR: no cases at $CASES_DIR" >&2; exit 2; }

pass=0
fail=0
failed_names=()

# Indent captured output under the line that introduced it.
indent() { while IFS= read -r line; do echo "       $line"; done; }

# Expected output is a function of the pandoc and pandoc-crossref that produced
# it, and those two move together. Printing them means a diff after an upgrade
# reads as an upgrade rather than as a mystery.
echo "[tests] $(pandoc --version | head -1), $(pandoc-crossref --version 2>/dev/null | head -1 | cut -d' ' -f1-2)"

# The filter list, in declared order, as the driver assembles it.
# Built with a plain loop rather than mapfile, which macOS's bash 3.2 lacks.
FILTERS=()
while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    filter_type=$(yq ".filters[] | select(.name == \"${name}\") | .type // \"\"" "$PIPELINE_YML")
    if [[ "$filter_type" == "external" ]]; then
        FILTERS+=(--filter "$name")
        continue
    fi
    filter_path=$(yq ".filters[] | select(.name == \"${name}\") | .path" "$PIPELINE_YML")
    FILTERS+=(--lua-filter "$ENGINE_ROOT/$filter_path")
done < <(yq '.filters[].name' "$PIPELINE_YML")

[[ ${#FILTERS[@]} -eq 0 ]] && { echo "[tests] ERROR: no filters in $PIPELINE_YML" >&2; exit 2; }

render() {
    local case_dir="$1" out="$2" side="$3"
    local meta=()
    [[ -f "$case_dir/paper.yml" ]] && meta=(--metadata-file "$case_dir/paper.yml")

    local flag="--metadata=include-supplement:false"
    [[ "$side" == "supplement" ]] && flag="--metadata=include-main:false"

    # Empty arrays expand to an unbound variable under bash 3.2 with `set -u`.
    pandoc "$case_dir/main.md" \
        --metadata-file "$ENGINE_ROOT/crossref.yml" \
        "${meta[@]+"${meta[@]}"}" \
        --from markdown+smart+tex_math_dollars+yaml_metadata_block \
        "${FILTERS[@]}" \
        "$flag" \
        --to markdown --wrap=none \
        --output "$out" 2>&1
}

REGENERATE=0
[[ "${1:-}" == "--regenerate" ]] && REGENERATE=1

run_case() {
    local case_dir="$1"
    local name
    name=$(basename "$case_dir")

    if [[ ! -f "$case_dir/main.md" ]]; then
        echo "[tests] FAIL $name — main.md missing"
        fail=$((fail + 1)); failed_names+=("$name"); return
    fi

    # A case with no recorded expectation asserts nothing. Reporting it as a
    # pass is how a fixture added without --regenerate reads as coverage.
    if [[ $REGENERATE -eq 0 ]] && [[ ! -f "$case_dir/expected-main.md" ]]; then
        echo "[tests] FAIL $name — no expected-main.md; run --regenerate and read the diff"
        fail=$((fail + 1)); failed_names+=("$name"); return
    fi

    local scratch
    scratch=$(mktemp -d)
    local ok=1

    for side in main supplement; do
        local expected="$case_dir/expected-$side.md"
        if [[ $REGENERATE -eq 1 ]]; then
            local log
            log=$(render "$case_dir" "$expected" "$side")
            if [[ ! -s "$expected" ]]; then
                echo "[tests] ERROR $name/$side produced nothing; refusing to record it"
                echo "$log" | indent
                rm -f "$expected"
                ok=0
            else
                echo "[tests] wrote $(basename "$case_dir")/expected-$side.md"
            fi
            continue
        fi
        [[ -f "$expected" ]] || continue

        local actual="$scratch/$side.md"
        local log
        log=$(render "$case_dir" "$actual" "$side")
        # An empty render diffed against an empty expectation would pass, which
        # is how a filter crash could look like a green suite.
        if [[ ! -s "$actual" ]]; then
            echo "[tests] FAIL $name/$side — pandoc produced nothing"
            echo "$log" | indent
            ok=0; continue
        fi
        if ! diff -u "$expected" "$actual" > "$scratch/diff-$side" 2>&1; then
            echo "[tests] FAIL $name/$side — output differs"
            indent < "$scratch/diff-$side"
            ok=0
        fi
    done

    if [[ $ok -eq 1 ]]; then
        echo "[tests] PASS $name"
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); failed_names+=("$name")
    fi
    rm -rf "$scratch"
}

for case_dir in "$CASES_DIR"/*/; do
    [[ -d "$case_dir" ]] && run_case "$case_dir"
done

echo ""
echo "[tests] summary: $pass passed, $fail failed"

if [[ $fail -gt 0 ]]; then
    echo "[tests] failed cases:"
    for name in "${failed_names[@]}"; do echo "  - $name"; done
    exit 1
fi
exit 0
