#!/usr/bin/env bash
# refresh-bib.sh — regenerate references.bib from a Zotero collection.
#
# Usage: refresh-bib.sh <collection-path> <output.bib> [zotero | jurism]
#
# The collection path is the full path from the library root, exactly as the
# collection is nested in Zotero: "Projects/Bladder/Incidence", not
# "Incidence". Better BibTeX resolves nothing shorter.
#
# The third argument is zotero: client: in paper.yml, zotero without it.
# Zotero listens on 23119 and Juris-M on 24119.

set -euo pipefail

COLLECTION="${1:?collection path required}"
OUT="${2:?output path required}"
case "${3:-zotero}" in
    zotero) PORT=23119; APP=Zotero ;;
    jurism) PORT=24119; APP=Juris-M ;;
    *) echo "[bib] ERROR: zotero.client in paper.yml must be zotero or jurism (got $3)" >&2; exit 2 ;;
esac
BBT="http://127.0.0.1:$PORT/better-bibtex"

# Every request names --noproxy: curl sends even a request for 127.0.0.1
# through $http_proxy unless no_proxy lists it, and the request would then
# leave the machine.
#
# Better BibTeX answers this probe with the literal body "ready", as the
# driver's live-citation build requires too. Any other answer means the port is open but
# the plugin is not there, and the collection request would then fail with
# advice about the collection path.
if [[ "$(curl -s --noproxy "*" -m 5 "$BBT/cayw?probe=probe" || true)" != "ready" ]]; then
    echo "[bib] ERROR: $APP with Better BibTeX is not answering on 127.0.0.1:$PORT." >&2
    echo "[bib]        Start $APP, with Better BibTeX installed, and try again." >&2
    exit 4
fi

encoded=$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$COLLECTION")
tmp=$(mktemp "${TMPDIR:-/tmp}/engine-bib.XXXXXX")
trap 'rm -f "$tmp"' EXIT

# Better BibTeX's BibLaTeX export, not its BibTeX one, since pandoc reads every
# .bib file as BibLaTeX. The BibTeX export brace-protects and title-cases a
# report's type and writes accents as LaTeX commands, and pandoc prints that
# field as written, so "{{PASS}} Protocol" reached the reference list; the
# BibLaTeX export leaves the field as Zotero holds it and keeps Unicode.
status=$(curl -s --noproxy "*" -m 120 -o "$tmp" -w '%{http_code}' "$BBT/collection?/1/${encoded}.biblatex")

if [[ "$status" != "200" ]]; then
    echo "[bib] ERROR: Better BibTeX returned HTTP $status for '$COLLECTION'." >&2
    echo "[bib]        $(head -c 200 "$tmp")" >&2
    echo "[bib]        Give the full path from the library root, e.g. 'Projects/Bladder/Incidence'." >&2
    exit 5
fi

entries=$(grep -c '^@' "$tmp" || true)
if [[ "$entries" -eq 0 ]]; then
    echo "[bib] ERROR: '$COLLECTION' exported no entries; refusing to overwrite $OUT." >&2
    exit 6
fi

# mktemp creates the file readable by its owner alone; the bibliography gets
# the mode any new file gets under the umask.
chmod "$(printf '%o' $((0666 & ~$(umask))))" "$tmp"
mv "$tmp" "$OUT"
trap - EXIT
echo "[bib] $OUT — $entries entries from '$COLLECTION'"
