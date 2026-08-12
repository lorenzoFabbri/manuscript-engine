# filters/

Each filter does one thing to the document tree. `pipeline.yml` declares the order they run in, and `tests/cases/` holds whole-manuscript golden tests that exercise all of them together.

Filters transform the abstract syntax tree and nothing else. Cross-references are pandoc-crossref's job, citation rendering is citeproc's, and checking prose is not a build-time concern.

Two rules follow from that, and both have been broken here before. A filter never rebuilds a caption from plain text: it prepends to the inlines the author wrote, so emphasis, maths and citations survive to the writers that handle them. And a filter walks the whole document rather than its top-level blocks, so an item nested inside a div is treated like any other.

| Filter | Does |
|---|---|
| `scholarly-metadata.lua` | Normalises `author:` and `institute:` from `paper.yml` into pandoc's internal representation, resolving affiliation ids to numbers. |
| `author-info-blocks.lua` | Renders the byline, affiliation list, equal-contribution note, correspondence line and ORCID block. |
| `crossref-preprocess.lua` | Numbers table placeholders and supplementary items, and rewrites references to them, before pandoc-crossref runs. |
| `checklist-anchor.lua` | Gives headings and blocks tagged with a reporting-checklist class a stable anchor. Any standard works: the class shape identifies it, so nothing has to be registered first. |
| `coauthor-comments.lua` | Renders a note to a co-author as an annotation in whichever format is built, so it can never read as the manuscript's own prose. |
| `docx-styles.lua` | DOCX only: maps a `style-` div onto the matching Word paragraph style. |
| `main-supplement-split.lua` | Runs last, keeping either the main text or the supplement. |
| `strip-metadata.lua` | Runs after the citation filters, dropping everything that is not document metadata so build settings and local paths do not reach the journal as Word custom properties. |
| `manuscript-stats.lua` | Not in the pipeline. Measures the parsed manuscript for the submission packager: words, distinct citations, and figures in document order. |
| `zotero.lua` | Live-citation lane only: replaces citations with Zotero Word fields. |

## Third-party filters

| File | Source | Licence |
|---|---|---|
| `scholarly-metadata.lua` | [pandoc/scholarly-metadata](https://github.com/pandoc/scholarly-metadata), Albert Krewinkel and Robert Winkler | ISC |
| `author-info-blocks.lua` | [pandoc/lua-filters](https://github.com/pandoc/lua-filters), Albert Krewinkel | ISC |
| `zotero.lua` | [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/), revision `199d652` | MIT |

Both author filters are vendored rather than depended on because their upstreams have stopped: `pandoc/scholarly-metadata` last moved in 2020, and `pandoc-scholar` says in its own README that it is no longer maintained.

`author-info-blocks.lua` carries two local changes: it renders the `orcid` author key, which upstream ignores, and it leaves a document with no authors alone instead of failing on it.

`zotero.lua` carries a local change: the upstream file checks for a newer revision of itself over the network on every run and prints its version to stdout. Both are removed so that a build touches only the local Zotero instance.

To refresh `zotero.lua`, download it from the Better BibTeX link above, re-apply those two removals, and update the revision recorded here and in the file's header.

## Adding a filter

1. Write it in this directory.
2. Append an entry to `../pipeline.yml`, in the position it must run.
3. Add or extend a case under `../tests/cases/`, then record the expectation and read the diff:

   ```sh
   ../tests/run-tests.sh --regenerate
   ```

4. Run `make check`.
