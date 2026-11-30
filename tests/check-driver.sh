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

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL driver — its refusals"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS driver"
exit 0
