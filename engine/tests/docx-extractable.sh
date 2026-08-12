#!/usr/bin/env bash
# docx-extractable.sh — confirm the built DOCX still holds the manuscript.
#
# The golden suite compares the pipeline's output against a recorded
# expectation, which covers what the filters do. This covers what the DOCX
# writer does after them: that the binary a journal receives contains readable
# text, and that the split put each half in the right file.
#
# Length is deliberately not compared. A build legitimately adds an author
# block and a reference list and legitimately drops the supplement, so any
# ratio wide enough to accept a short comment is too wide to catch anything.
# The golden suite is what notices missing content.
#
# Exit codes: 0 passed, 1 a mismatch, 2 nothing to check.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$ENGINE_ROOT/.." && pwd)"
BUILD="$ROOT/build"
MAIN_MD="$ROOT/main.md"

command -v pandoc >/dev/null 2>&1 || { echo "[extract] ERROR: pandoc not on PATH" >&2; exit 2; }

if [[ ! -f "$BUILD/main.docx" ]]; then
    echo "[extract] ERROR: $BUILD/main.docx missing — run 'make docx' first." >&2
    exit 2
fi

fail=0
note() { echo "[extract] $*"; }

text_of() { pandoc "$1" --to plain --wrap=none 2>/dev/null; }

words=$(text_of "$BUILD/main.docx" | wc -w | tr -d ' ')
if [[ "$words" -eq 0 ]]; then
    note "FAIL main.docx has no extractable text; a parser cannot read it"
    fail=1
else
    note "PASS main.docx holds $words extractable words"
fi

# A manuscript with a supplement must produce one with something in it. A
# manuscript without one should not be shipping an empty file at all.
declares_supplement=$(grep -c '{#sec:supp' "$MAIN_MD" || true)
if [[ -f "$BUILD/supplement.docx" ]]; then
    supp_words=$(text_of "$BUILD/supplement.docx" | wc -w | tr -d ' ')
    if [[ "$declares_supplement" -gt 0 ]] && [[ "$supp_words" -eq 0 ]]; then
        note "FAIL supplement.docx is empty, but main.md declares a supplement"
        fail=1
    elif [[ "$declares_supplement" -eq 0 ]] && [[ "$supp_words" -eq 0 ]]; then
        note "WARN supplement.docx is empty; main.md declares no supplement, so do not submit it"
    else
        note "PASS supplement.docx holds $supp_words extractable words"
    fi
fi

# The boundary is the heading carrying the id, whatever the author titled it
# and whatever else is in its attribute list. Asking pandoc for the heading
# text means this agrees with the filters rather than re-deciding in sed.
supp_heading=$(pandoc "$MAIN_MD" --to plain --wrap=none \
    --lua-filter /dev/stdin <<'LUA' 2>/dev/null
function Pandoc(doc)
  local found = pandoc.Blocks({})
  doc:walk({ Header = function(h)
    if h.identifier == "sec:supp" then found = pandoc.Blocks({pandoc.Plain(h.content)}) end
  end })
  return pandoc.Pandoc(found)
end
LUA
)
supp_heading=$(echo "$supp_heading" | head -1 | sed 's/[[:space:]]*$//')

if [[ -z "$supp_heading" ]]; then
    note "SKIP split — main.md declares no {#sec:supp} heading"
else
    if text_of "$BUILD/main.docx" | grep -qF "$supp_heading"; then
        note "FAIL split — main.docx still contains '$supp_heading'"
        fail=1
    else
        note "PASS split — main.docx carries no supplementary sections"
    fi

    if [[ -f "$BUILD/supplement.docx" ]]; then
        if text_of "$BUILD/supplement.docx" | grep -qF "$supp_heading"; then
            note "PASS split — supplement.docx carries the supplementary sections"
        else
            note "FAIL split — supplement.docx is missing '$supp_heading'"
            fail=1
        fi
    fi
fi

[[ $fail -eq 0 ]] && note "all extractability checks passed"
exit $fail
