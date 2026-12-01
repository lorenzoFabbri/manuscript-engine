#!/usr/bin/env bash
# check-pandoc-version.sh — a filter's branch for a pandoc this machine lacks.
#
# checklist-anchor.lua writes a checklist's Word bookmark itself under pandoc
# 3.12 and later, whose DOCX writer hides and hashes the bookmark it makes
# from an identifier, and leaves the bookmark to the writer before 3.12, which
# names it after the identifier. The papers exercise only the branch for the
# pandoc that builds them; CI builds them again under 3.10.1 for the other.
# Here the filter runs under this pandoc with the version it reads,
# PANDOC_VERSION, set to each side of 3.12 before it loads, and the tree it
# returns is read back, so both branches are checked on any machine.
#
# Usage: check-pandoc-version.sh
# Exit codes: 0 passed, 1 a failure, 2 the harness could not run.

set -uo pipefail

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FILTER="$ENGINE_ROOT/filters/checklist-anchor.lua"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/engine-version.XXXXXX") \
    || { echo "[version-check] ERROR: cannot create a temporary directory" >&2; exit 2; }
trap 'rm -rf "$tmp"' EXIT

failures=()
fail() { failures+=("$1"); }

cat > "$tmp/main.md" <<'EOF'
# Introduction {.checklist-strobe-2}

[The outcomes were fixed in advance]{.checklist-strobe-6}, and said so.

::: {.checklist-strobe-7}
A div that answers an item.
:::
EOF

# The filter as the given version of pandoc would run it, followed by a
# filter that writes the tree it returned as JSON.
for version in 3.11.4 3.12; do
    cat > "$tmp/as-$version.lua" <<EOF
PANDOC_VERSION = pandoc.types.Version("$version")
local filters = dofile("$FILTER")
table.insert(filters, { Pandoc = function(doc)
  local out = assert(io.open("$tmp/tree-$version.json", "w"))
  out:write(pandoc.write(doc, "json"))
  out:close()
end })
return filters
EOF
    if ! pandoc "$tmp/main.md" --lua-filter "$tmp/as-$version.lua" --to docx \
        --output "$tmp/main-$version.docx" > "$tmp/log" 2>&1; then
        fail "pandoc $version: the build failed: $(tail -2 "$tmp/log" | tr '\n' ' ')"
        continue
    fi
    # Each tagged block carries its class as its identifier, under either
    # version; the filter writes a named bookmark for each from 3.12, and
    # none before it, where the writer names one after the identifier.
    python3 - "$tmp/tree-$version.json" "$version" "$tmp/why" <<'PY' || fail "pandoc $version: $(cat "$tmp/why")"
import json
import re
import sys

tree = json.load(open(sys.argv[1]))
later = tuple(int(n) for n in sys.argv[2].split(".")) >= (3, 12)
ids, marks = [], []


def walk(node):
    if isinstance(node, dict):
        if node.get("t") in ("Header", "Div"):
            attr = node["c"][1] if node["t"] == "Header" else node["c"][0]
            ids.append(attr[0])
        if node.get("t") in ("RawInline", "RawBlock") and node["c"][0] == "openxml":
            marks.extend(re.findall(r'w:bookmarkStart w:id="\d+" w:name="([^"]+)"', node["c"][1]))
        for value in node.values():
            walk(value)
    elif isinstance(node, list):
        for value in node:
            walk(value)


walk(tree["blocks"])
classes = ["checklist-strobe-2", "checklist-strobe-6", "checklist-strobe-7"]
why = []
if sorted(i for i in ids if i.startswith("checklist-")) != classes:
    why.append(f"the identifiers are {ids}")
if later and sorted(marks) != classes:
    why.append(f"the filter wrote bookmarks {marks}, not one for each of {classes}")
if not later and marks:
    why.append(f"the filter wrote bookmarks {marks}, which the writer names itself")
open(sys.argv[3], "w").write("; ".join(why))
sys.exit(1 if why else 0)
PY
done

if [[ ${#failures[@]} -gt 0 ]]; then
    echo "[tests] FAIL pandoc-version — checklist anchors on each side of pandoc 3.12"
    for f in "${failures[@]}"; do echo "       $f"; done
    exit 1
fi
echo "[tests] PASS pandoc-version"
exit 0
