# filters/

Each filter does one thing to the document tree. `pipeline.yml` declares the order they run in, and `tests/papers/` holds four complete papers that exercise all of them together.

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
| `scholarly-metadata.lua` | [pandoc/lua-filters](https://github.com/pandoc/lua-filters/tree/master/scholarly-metadata), Albert Krewinkel and Robert Winkler | ISC |
| `author-info-blocks.lua` | [pandoc/lua-filters](https://github.com/pandoc/lua-filters/tree/master/author-info-blocks), Albert Krewinkel | ISC |
| `zotero.lua` | [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/), revision `199d652`, Emiliano Heyns | MIT |
| `zotero.lua`, lines 112-1847 | [lunajson](https://github.com/grafi-tt/lunajson), Shunsuke Shimizu (grafi), bundled into the filter by Better BibTeX upstream | MIT |

The author filters are vendored rather than depended on because a Lua filter has no dependency mechanism: pandoc takes a path. `pandoc/lua-filters` is still maintained, so check it when refreshing; `pandoc-scholar`, which repackaged the same filters, says in its own README that it is not.

All three have been reformatted to the layout used here, so a refresh is a re-application rather than a diff. Two carry behavioural changes as well, listed below; `scholarly-metadata.lua` has none recorded.

`author-info-blocks.lua`:
- renders the `orcid` author key, which upstream ignores
- leaves a document with no authors alone instead of failing on it

`zotero.lua`:
- the upstream check for a newer revision of itself, made over the network on every run, is removed, along with the version banner it printed to stdout
- a debug line that printed the request URL is removed
- `author_in_text_name` is added and called in place of upstream's `itemData.custom.author`, which Better BibTeX returns empty. Without it an in-text `@key` is silently left as plain text instead of becoming a Zotero field.

To refresh it, download the file from the Better BibTeX link above, re-apply all three changes, and update the revision recorded here and in the file's header. The added function is the one easiest to lose.

## Adding a filter

1. Write it in this directory.
2. Append an entry to `../pipeline.yml`, in the position it must run.
3. Add to a paper under `../tests/papers/`, or add another paper, then record the expectation and read the diff:

   ```sh
   ../tests/run-tests.sh --regenerate
   ```

4. Run `make check`.
