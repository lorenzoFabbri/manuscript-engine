#!/usr/bin/env bash
# init-paper.sh — turn a fresh clone of the template into a paper.
#
# Writes paper.yml from the answers given, replaces the template's README with
# one about the paper, and removes the scaffolding that exists only to develop
# the template: CLAUDE.md, .claude/, CHANGELOG.md, this script and its make
# target. The filter tests stay, because they are what tells you a Pandoc
# upgrade has changed your output.
#
# Answers are read from stdin in the order prompted, so the script can be
# driven by a heredoc as well as by hand.

set -euo pipefail

ROOT="${1:?paper root required}"
ENGINE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -f "$ROOT/Makefile" ]]; then
    echo "[init] ERROR: $ROOT does not look like the template (no Makefile)." >&2
    exit 2
fi

ask() {
    local prompt="$1" default="${2:-}" reply
    if [[ -t 0 ]]; then
        read -r -p "  $prompt${default:+ [$default]}: " reply || reply=""
    else
        read -r reply || reply=""
    fi
    printf '%s' "${reply:-$default}"
}

echo "Setting up your paper. Press enter to accept a default."
echo
title=$(ask "Title" "Untitled manuscript")
short_title=$(ask "Short title" "Untitled")
author_name=$(ask "First author")
author_email=$(ask "First author email")
author_orcid=$(ask "First author ORCID")
institute=$(ask "Affiliation")
journal=$(ask "Target journal key" "aje")
csl=$(ask "Citation style" "vancouver")
collection=$(ask "Zotero collection path")

# Every answer is written as a double-quoted YAML scalar, so an affiliation
# containing a colon, or a title containing a quote, stays valid YAML.
yq_quote() { printf '"%s"' "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"; }

cat > "$ROOT/paper.yml" <<YAML
# The only file this paper needs you to edit.
#
# Read twice: Pandoc consumes the whole file as --metadata-file, and the
# Makefile reads the \`build:\` block with yq.

title: $(yq_quote "$title")
short-title: $(yq_quote "$short_title")

# Author keys, all rendered: name, institute (ids from the block below),
# correspondence, email, equal_contributor, orcid.
author:
  - name: $(yq_quote "$author_name")
    institute: [inst1]
    correspondence: true
    email: $(yq_quote "$author_email")
    orcid: $(yq_quote "$author_orcid")

institute:
  - id: inst1
    name: $(yq_quote "$institute")

keywords: []

build:
  journal: $(yq_quote "$journal")
  csl: $(yq_quote "$csl")
  typst-theme: "default"
  zotero-collection: $(yq_quote "$collection")
YAML

cat > "$ROOT/README.md" <<MARKDOWN
# $title

## Writing

Prose lives in \`main.md\`. Everything after the \`{#sec:supp}\` heading is supplementary material and is split into its own document at build time.

Metadata — title, authors, affiliations, target journal, citation style — lives in \`paper.yml\`, and nowhere else.

## Building

\`\`\`sh
make docx       # main.docx + supplement.docx
make pdf        # main.pdf via Typst
make bib        # refresh references.bib from Zotero
make submit     # journal-ready bundle
make check      # confirm the filters still behave
\`\`\`

Outputs land in \`build/\`, which is not tracked.

## Revision

\`make docx-live\` builds a DOCX whose citations are real Zotero fields rather than formatted text, so co-authors can add and refresh references in Word. Open Zotero's document preferences once before the first Refresh. It needs Zotero running with Better BibTeX.

## Requirements

pandoc, pandoc-crossref, yq, typst, python3.
MARKDOWN

rm -rf "$ROOT/CLAUDE.md" "$ROOT/.claude" "$ROOT/CHANGELOG.md"

# Drop the init target, its .PHONY entry and this script.
tmp=$(mktemp)
sed '/^# >>> template-init$/,/^# <<< template-init$/d' "$ROOT/Makefile" > "$tmp"
sed -i.bak 's/^\(\.PHONY: help\) init /\1 /' "$tmp" && rm -f "$tmp.bak"
mv "$tmp" "$ROOT/Makefile"
rm -f "$ENGINE/init-paper.sh"

echo
echo "  wrote    paper.yml"
echo "  wrote    README.md"
echo "  removed  CLAUDE.md .claude/ CHANGELOG.md"
echo "  removed  the init target"

# A clone carries the template's commit history, and with it the record of how
# the template was written. That belongs to the template, not to the paper.
# Starting from GitHub's "use this template" gives a fresh history already, in
# which case there is nothing here to replace.
if [[ -d "$ROOT/.git" ]] && git -C "$ROOT" rev-parse HEAD >/dev/null 2>&1; then
    commits=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 0)
    if [[ "$commits" -gt 1 ]]; then
        echo
        printf '  This repository carries %s commits of the template'"'"'s own history.\n' "$commits"
        printf '  Replace it with a single commit for this paper? [y/N]: '
        if [[ -t 0 ]]; then read -r answer || answer=""; else read -r answer || answer=""; fi
        if [[ "${answer:-n}" =~ ^[Yy] ]]; then
            rm -rf "$ROOT/.git"
            git -C "$ROOT" init -q
            git -C "$ROOT" add -A
            git -C "$ROOT" commit -q -m "Start $title"
            echo "  replaced the template's history with one commit"
        else
            echo "  kept the existing history"
        fi
    fi
fi

echo
echo "Next: write main.md, then 'make docx'."
