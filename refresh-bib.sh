#!/usr/bin/env bash
# refresh-bib.sh — regenerate references.bib from a Zotero collection.
#
# Usage: refresh-bib.sh <collection-path> <output.bib>
#
# The collection path is the full path from the library root, exactly as the
# collection is nested in Zotero: "Projects/Bladder/Incidence", not
# "Incidence". Better BibTeX resolves nothing shorter.

set -euo pipefail

COLLECTION="${1:?collection path required}"
OUT="${2:?output path required}"
BBT="http://127.0.0.1:23119/better-bibtex"

# Every request names --noproxy: curl sends even a request for 127.0.0.1
# through $http_proxy unless no_proxy lists it, and the request would then
# leave the machine.
#
# Better BibTeX answers this probe with the literal body "ready", as the
# driver's live-citation build requires too. Any other answer means the port is open but
# the plugin is not there, and the collection request would then fail with
# advice about the collection path.
if [[ "$(curl -s --noproxy "*" -m 5 "$BBT/cayw?probe=probe" || true)" != "ready" ]]; then
    echo "[bib] ERROR: Zotero with Better BibTeX is not answering on 127.0.0.1:23119." >&2
    echo "[bib]        Start Zotero, with Better BibTeX installed, and try again." >&2
    exit 4
fi

encoded=$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$COLLECTION")
tmp=$(mktemp "${TMPDIR:-/tmp}/engine-bib.XXXXXX")
trap 'rm -f "$tmp"' EXIT

status=$(curl -s --noproxy "*" -m 120 -o "$tmp" -w '%{http_code}' "$BBT/collection?/1/${encoded}.bibtex")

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
