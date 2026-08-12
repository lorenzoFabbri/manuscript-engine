#!/usr/bin/env bash
# run-tests.sh — golden-file test harness for manuscript-engine Lua filters.
#
# Layout:
#   tests/cases/<filter-name>/<case-name>/
#     input.md
#     expected-<output>.md     (one or more expected outputs; see below)
#     cmd                      (optional; one-line pandoc command template)
#
# For each case, the harness runs pandoc with the named filter over input.md,
# captures the output (stdout for single-output filters, or side-effect files
# named out-<name>.md for multi-output filters like main-supplement-split),
# and diffs against expected-<output>.md.
#
# Exit codes:
#   0 — all tests passed
#   1 — at least one test failed
#   2 — harness setup error (pandoc missing, cases dir missing)
#
# Invoked by `make check`.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CASES_DIR="$ENGINE_ROOT/tests/cases"

if ! command -v pandoc >/dev/null 2>&1; then
    echo "[tests] ERROR: pandoc not found on PATH" >&2
    exit 2
fi

if [[ ! -d "$CASES_DIR" ]]; then
    echo "[tests] ERROR: cases directory missing: $CASES_DIR" >&2
    exit 2
fi

pass=0
fail=0
failed_names=()

run_case() {
    local filter_name="$1"
    local case_dir="$2"
    local case_name
    case_name="${filter_name}/$(basename "$case_dir")"

    local filter_path="$ENGINE_ROOT/filters/${filter_name}.lua"
    if [[ ! -f "$filter_path" ]]; then
        echo "[tests] FAIL $case_name — filter not found: $filter_path"
        fail=$((fail + 1))
        failed_names+=("$case_name")
        return
    fi

    local input="$case_dir/input.md"
    if [[ ! -f "$input" ]]; then
        echo "[tests] FAIL $case_name — input.md missing"
        fail=$((fail + 1))
        failed_names+=("$case_name")
        return
    fi

    local scratch
    scratch=$(mktemp -d)

    local all_passed=1

    local has_stdout_expected=0
    [[ -f "$case_dir/expected-stdout.md" ]] && has_stdout_expected=1

    local pandoc_args=(
        "$input"
        --from markdown
        --to markdown
        --lua-filter "$filter_path"
    )

    local stdout_capture="$scratch/stdout.md"
    if ! pandoc "${pandoc_args[@]}" --output "$stdout_capture" 2> "$scratch/stderr"; then
        echo "[tests] FAIL $case_name — pandoc non-zero exit"
        echo "       stderr: $(cat "$scratch/stderr")"
        fail=$((fail + 1))
        failed_names+=("$case_name")
        rm -rf "$scratch"
        return
    fi

    if [[ $has_stdout_expected -eq 1 ]]; then
        if ! diff -u "$case_dir/expected-stdout.md" "$stdout_capture" > "$scratch/diff-stdout" 2>&1; then
            echo "[tests] FAIL $case_name — stdout differs"
            sed 's/^/       /' < "$scratch/diff-stdout"
            all_passed=0
        fi
    else
        echo "[tests] FAIL $case_name — expected-stdout.md missing"
        all_passed=0
    fi

    if [[ $all_passed -eq 1 ]]; then
        echo "[tests] PASS $case_name"
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        failed_names+=("$case_name")
    fi

    rm -rf "$scratch"
}

# Walk cases directory: tests/cases/<filter-name>/<case-name>/
for filter_dir in "$CASES_DIR"/*/; do
    [[ ! -d "$filter_dir" ]] && continue
    filter_name=$(basename "$filter_dir")
    for case_dir in "$filter_dir"*/; do
        [[ ! -d "$case_dir" ]] && continue
        run_case "$filter_name" "$case_dir"
    done
done

echo ""
echo "[tests] summary: $pass passed, $fail failed"

if [[ $fail -gt 0 ]]; then
    echo "[tests] failed cases:"
    if [[ ${#failed_names[@]} -gt 0 ]]; then
        for name in "${failed_names[@]}"; do
            echo "  - $name"
        done
    fi
    exit 1
fi

exit 0
