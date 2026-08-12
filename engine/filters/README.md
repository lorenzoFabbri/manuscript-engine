# filters/

Each filter does one thing to the document tree. `pipeline.yml` declares the order they run in, and `tests/cases/<filter>/` holds a golden-file pair for each.

Filters transform the abstract syntax tree and nothing else. Cross-references are pandoc-crossref's job, citation rendering is citeproc's, and checking prose is not a build-time concern.

| Filter | Does |
|---|---|
| `scholarly-metadata.lua` | Normalises `author:` and `institute:` from `paper.yml` into pandoc's internal representation, resolving affiliation ids to numbers. |
| `author-info-blocks.lua` | Renders the byline, affiliation list, equal-contribution note, correspondence line and ORCID block. |
| `crossref-preprocess.lua` | Numbers table placeholders and supplementary items, and rewrites references to them, before pandoc-crossref runs. |
| `checklist-anchor.lua` | Gives headings and blocks tagged with a reporting-checklist class a stable anchor. |
| `docx-tweaks.lua` | DOCX only: co-author comments and paragraph style mapping. |
| `main-supplement-split.lua` | Runs last, keeping either the main text or the supplement. |
| `zotero.lua` | Live-citation lane only: replaces citations with Zotero Word fields. |

## Third-party filters

| File | Source | Licence |
|---|---|---|
| `scholarly-metadata.lua` | [pandoc-scholar](https://github.com/pandoc-ext/scholarly-metadata), Albert Krewinkel and Robert Winkler | ISC |
| `author-info-blocks.lua` | [pandoc-scholar](https://github.com/pandoc-ext/author-info-blocks), Albert Krewinkel | ISC |
| `zotero.lua` | [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/), revision `199d652` | MIT |

`author-info-blocks.lua` carries a local change: it renders the `orcid` author key, which upstream ignores.

`zotero.lua` carries a local change: the upstream file checks for a newer revision of itself over the network on every run and prints its version to stdout. Both are removed so that a build touches only the local Zotero instance.

To refresh `zotero.lua`, download it from the Better BibTeX link above, re-apply those two removals, and update the revision recorded here and in the file's header.

## Adding a filter

1. Write it in this directory.
2. Append an entry to `../pipeline.yml`, in the position it must run.
3. Add `../tests/cases/<filter>/<case>/input.md` and generate the expected output:

   ```sh
   pandoc input.md --from markdown --to markdown \
     --lua-filter ../../../filters/<filter>.lua > expected-stdout.md
   ```

4. Run `make check`.
