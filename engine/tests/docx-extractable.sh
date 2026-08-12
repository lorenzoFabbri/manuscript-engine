#!/usr/bin/env bash
# docx-extractable.sh — confirm the built DOCX still contains the manuscript.
#
# A DOCX can be produced successfully and still be wrong in ways the filter
# tests cannot see: a filter drops a section, the main/supplement split takes
# the wrong side, or field markup makes the text unextractable to the parsers
# that journals and screening tools run over a submission. This compares what
# came out against what went in.
#
# Exit codes:
#   0 — the built documents match the source
#   1 — a mismatch
#   2 — nothing to check (build missing, pandoc missing)

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$ENGINE_ROOT/.." && pwd)"
BUILD="$ROOT/build"
MAIN_MD="$ROOT/main.md"

# The build legitimately adds words the source does not have — the author and
# affiliation block, the rendered reference list, caption prefixes — so the
# bounds are asymmetric. Losing a fifth of the text means a filter dropped
# something; trebling it means something was emitted twice.
MIN_RETAINED=80
MAX_GROWTH=3

command -v pandoc >/dev/null 2>&1 || { echo "[extract] ERROR: pandoc not on PATH" >&2; exit 2; }

if [[ ! -f "$BUILD/main.docx" ]]; then
    echo "[extract] ERROR: $BUILD/main.docx missing — run 'make docx' first." >&2
    exit 2
fi

fail=0
note() { echo "[extract] $*"; }

words_in_docx() { pandoc "$1" --to plain 2>/dev/null | wc -w | tr -d ' '; }

# Render one side of the supplement boundary to plain text and count it.
words_in_source() {
    local side="$1"
    awk -v side="$side" '
        /\{#sec:supp\}/ { in_supp = 1 }
        (side == "main" && !in_supp) || (side == "supp" && in_supp) { print }
    ' "$MAIN_MD" | pandoc --from markdown --to plain 2>/dev/null | wc -w | tr -d ' '
}

check_pair() {
    local label="$1" docx="$2" side="$3"
    if [[ ! -f "$docx" ]]; then
        note "FAIL $label — $docx missing"
        fail=1
        return
    fi

    local got want retained
    got=$(words_in_docx "$docx")
    want=$(words_in_source "$side")

    if [[ "$got" -eq 0 ]]; then
        note "FAIL $label — no extractable text; the DOCX cannot be read by a parser"
        fail=1
        return
    fi

    if [[ "$want" -eq 0 ]]; then
        note "PASS $label — $got words (no source baseline to compare)"
        return
    fi

    retained=$(( got * 100 / want ))

    if [[ "$retained" -lt "$MIN_RETAINED" ]]; then
        note "FAIL $label — $got words extracted from $want in source (${retained}%); content was dropped"
        fail=1
    elif [[ "$got" -gt $(( want * MAX_GROWTH )) ]]; then
        note "FAIL $label — $got words extracted from $want in source (${retained}%); content was duplicated"
        fail=1
    else
        note "PASS $label — $got words extracted from $want in source (${retained}%)"
    fi
}

check_pair "main" "$BUILD/main.docx" main
check_pair "supplement" "$BUILD/supplement.docx" supp

# The split must actually separate the two documents. The heading that marks
# the boundary is whatever the author wrote it as, so it is read from the
# source rather than assumed.
supp_marker=$(sed -n 's/^#\{1,\}[[:space:]]*\(.*\)[[:space:]]*{#sec:supp}.*/\1/p' "$MAIN_MD" \
    | head -1 | sed 's/[[:space:]]*$//')

if [[ -z "$supp_marker" ]]; then
    note "SKIP split — main.md declares no {#sec:supp} heading"
else
    if pandoc "$BUILD/main.docx" --to plain 2>/dev/null | grep -qF "$supp_marker"; then
        note "FAIL split — main.docx still contains '$supp_marker'"
        fail=1
    else
        note "PASS split — main.docx carries no supplementary sections"
    fi

    if [[ -f "$BUILD/supplement.docx" ]]; then
        if pandoc "$BUILD/supplement.docx" --to plain 2>/dev/null | grep -qF "$supp_marker"; then
            note "PASS split — supplement.docx carries the supplementary sections"
        else
            note "FAIL split — supplement.docx is missing '$supp_marker'"
            fail=1
        fi
    fi
fi

[[ $fail -eq 0 ]] && note "all extractability checks passed"
exit $fail
