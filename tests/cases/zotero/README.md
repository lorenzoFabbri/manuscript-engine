# zotero.lua — no golden-file test

This filter is excluded from the golden-file test harness because it requires
a running Zotero instance with the Better BibTeX plugin (HTTP on port 23119)
to resolve citation keys to CSL JSON. This dependency cannot be satisfied in
CI or in a reproducible test environment.

The filter is conditional in the manuscript-build pipeline (BIB_MODE=live
only; the default BIB_MODE=ci uses static references.bib via citeproc and
skips this filter entirely).

Manual testing with a local Zotero instance:

    pandoc input.md --from markdown --to docx \
      --lua-filter filters/zotero.lua \
      --metadata zotero-client=zotero

The filter only activates for docx or odt FORMAT; --to markdown produces no
transformation.
