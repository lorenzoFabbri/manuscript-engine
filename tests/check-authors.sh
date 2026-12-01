#!/usr/bin/env bash
# check-authors.sh — the byline paper.yml's authors and institutes give.
#
# scholarly-metadata.lua accepts an author's institutes in several forms, and
# author-info-blocks.lua turns what it resolves into the byline, the marks
# and the lines under it. The papers write institutes one way, as a list of
# ids, so each other form paper.yml can take is built here, through the
# driver as a DOCX, and the front matter read back with pandoc is compared
# with what the form must print.
#
# Usage: check-authors.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-authors.XXXXXX") \
    || { echo "[authors-check] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT

failures=()
printf 'Text.\n' > "$tmp/main.md"

INSTITUTES='institute:
  - id: inst1
    name: First Institute
  - id: inst2
    name: Second Institute'

# byline <name> <authors> <expected>: builds a DOCX from paper.yml holding
# the authors given and the two institutes above, and compares everything
# the DOCX holds before the text, read back as Markdown, with what is
# expected.
byline() {
    printf '%s\n%s\n' "$2" "$INSTITUTES" > "$tmp/paper.yml"
    if ! "$ENGINE_ROOT/run-pipeline.sh" --input "$tmp/main.md" --metadata-file "$tmp/paper.yml" \
        --pipeline "$ENGINE_ROOT/pipeline.yml" --format docx --bib-mode static \
        --out-main "$tmp/main.docx" --out-supplement "$tmp/supplement.docx" > "$tmp/log" 2>&1; then
        failures+=("$1: the build failed: $(grep ERROR "$tmp/log" | head -2 | tr '\n' ' ')")
        return
    fi
    local got want
    got=$(pandoc "$tmp/main.docx" --standalone --to markdown --wrap=none | sed '/^Text\.$/,$d')
    want=$(printf '%s\n' "$3")
    if [[ "$got" != "$want" ]]; then
        failures+=("$1: the front matter reads
$got
not
$want")
    fi
}

byline "institutes as lists of ids, an author without one, correspondence and equal contribution" '
author:
  - name: Ada Lovelace
    institute: [inst1, inst2]
    correspondence: true
    email: ada@example.org
    equal_contributor: true
  - name: Bob Bee
    institute: [inst2]
    equal_contributor: true
  - name: Cy Dee' '---
author: Ada Lovelace^\*,1,2,✉^, Bob Bee^\*,2^, and Cy Dee
---

^\*^ These authors contributed equally to this work.

^1^ First Institute\
^2^ Second Institute

^✉^ Correspondence: [Ada Lovelace \<ada@example.org\>](mailto:ada@example.org)
'

byline "an institute as one id, and ids as one string separated by commas" '
author:
  - name: Ada Lovelace
    institute: inst2
  - name: Bob Bee
    institute: "inst1, inst2"' '---
author: Ada Lovelace^2^ and Bob Bee^1,2^
---

^1^ First Institute\
^2^ Second Institute
'

byline "an institute by a name no declared institute has, which it adds" '
author:
  - name: Ada Lovelace
    institute: [inst1, Third Institute]' '---
author: Ada Lovelace^1,3^
---

^1^ First Institute\
^2^ Second Institute\
^3^ Third Institute
'

byline "an institute by its number among those declared, in a list and alone" '
author:
  - name: Ada Lovelace
    institute: [2]
  - name: Bob Bee
    institute: 1' '---
author: Ada Lovelace^2^ and Bob Bee^1^
---

^1^ First Institute\
^2^ Second Institute
'

byline "an institute by the name of a declared institute" '
author:
  - name: Ada Lovelace
    institute: [Second Institute, inst1]' '---
author: Ada Lovelace^2,1^
---

^1^ First Institute\
^2^ Second Institute
'

byline "an author written as a name alone, and as a name holding its keys" '
author:
  - Ada Lovelace
  - Bob Bee:
      institute: [inst2]' '---
author: Ada Lovelace and Bob Bee^2^
---

^1^ First Institute\
^2^ Second Institute
'

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL authors — the byline paper.yml gives"
    for failure in "${failures[@]}"; do
        while IFS= read -r line; do echo "       $line"; done <<< "$failure"
    done
    exit 1
fi
echo "[tests] PASS authors"
