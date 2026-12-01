# filters/

Each filter does one thing to the document tree. `pipeline.yml` declares the order they run in, and the complete papers under `tests/papers/` exercise every filter except `zotero.lua`, which runs only in the live-citation build, `make docx-live`. `../tests/check-live.sh` runs it against a stand-in for Better BibTeX.

Filters transform the abstract syntax tree and nothing else. Cross-references are pandoc-crossref's job, citation rendering is citeproc's, and checking prose is not a build-time concern. The one exception is a figure or table number typed where a cross-reference belongs, which `typed-numbers.lua` and `numbering.lua` warn about without stopping the build, since a number like "Table 2 of Smith et al." can be meant.

Two rules follow from that, and breaking either loses content without an error. A filter never rebuilds a caption from plain text: it prepends to the inlines the author wrote, so emphasis, maths and citations survive to the writers that handle them. And a filter walks the whole document rather than its top-level blocks, so an item nested inside a div is treated like any other.

| Filter | Does |
|---|---|
| `scholarly-metadata.lua` | Normalises `author:` and `institute:` from `paper.yml` into pandoc's internal representation, resolving affiliation ids to numbers. |
| `front-matter.lua` | Heads an abstract written as a `.style-abstract` div with `abstract-title`, or the word pandoc's translations give for "Abstract" in the document's `lang`, as the writers head one given in `paper.yml`: in the DOCX as a paragraph in Word's "Abstract Title" style, in the PDF as a bold line. A paragraph rather than a heading, so it is not numbered and joins no table of contents. A heading the author wrote directly before the div, or an empty div, gets none. |
| `author-info-blocks.lua` | Renders the byline, affiliation list, equal-contribution note, correspondence line and ORCID block. |
| `fill-results.lua` | Replaces each `[key]{.result digits=N}` span with the value the study's results file holds under that key, rounded as R's `formatC(format = "f")` rounds it, and stops the build on any number it cannot trace. It runs before every filter that reads text, so a co-author comment or caption that quotes a number sees the number. The driver reads `build.results-file` and `build.results-big-mark` from `paper.yml` and passes them as plain strings, since metadata read from `paper.yml` reaches a filter parsed as Markdown. The rules an author writes to are in `../README.md`. |
| `image-files.lua` | Stops the build on an image whose file is not there, naming its path and its line in `main.md`, in every build. The DOCX writer would print the caption alone and warn; Typst would stop on a line of the intermediate `.typ`. An image given by an address stops it too, since the DOCX writer would download it, and so does one given by an absolute path, which Typst reads from the top of the document's folder; a `data:` URI is left alone. |
| `figure-formats.lua` | Shows a figure given as PDF, EPS or TIFF through `<name>.png` beside it, in every build, since Word may not display a PDF or an EPS and Typst reads neither an EPS nor a TIFF. Without the PNG it warns once per build, naming it, and in the PDF prints a line in place of an EPS or a TIFF, which Typst would stop on. |
| `supplement-marker.lua` | Stops the build on a heading meant to start the supplement that would not: a label starting with `sec:supp` that is not exactly `sec:supp`, or a level-one heading beginning "Supplement" without `{#sec:supp}`, before the heading that has it. Each is named with its line and the label to write. |
| `typed-numbers.lua` | Runs before `crossref-preprocess.lua`, while every cross-reference is still a citation, and records each figure or table number typed into the prose, such as "Table 3" or "Figures 1 and 2", with its line, in the metadata for `numbering.lua` to warn about. Code, maths, raw content and citations are skipped. |
| `crossref-preprocess.lua` | Numbers every table, placeholder or written in the manuscript, in one sequence, numbers supplementary items, and rewrites references to them, before pandoc-crossref runs, honouring pandoc-crossref's number-only form, `[-@tbl:x]`, and its capitalised one, `@Tbl:x`, and keeping a group's citations and references in the order the author wrote them. It also splits a group of section references into single ones, which pandoc-crossref then prints as each heading's title (`../crossref.yml`), so three consecutive sections are not collapsed into a range of titles. |
| `numbering.lua` | Runs after pandoc-crossref and, when the driver passes a path as `engine-numbering-out`, which it does for the main DOCX pass, writes there each figure, table and equation label with the number the document prints for it, read from the bold label each caption opens with and from each equation's tag. `make docx` names `build/numbering.tsv`. With the same map it warns about each number `typed-numbers.lua` recorded, naming the label to write, once per build. The document itself is left unchanged. |
| `checklist-anchor.lua` | Gives headings and blocks tagged with a reporting-checklist class a stable anchor; in a DOCX it is a Word bookmark named after the class, such as `checklist-strobe-2`. Any standard works: the class shape identifies it, so nothing has to be registered first. A class on two blocks stops the build, naming the class and its lines, since Word keeps only one of two bookmarks with the same name. A class on a heading or div whose label a cross-reference needs, `sec:`, `tbl:`, `fig:`, `eq:` or `lst:`, gets no anchor, and the build warns, once, saying to wrap the block in a div that carries the class. |
| `coauthor-comments.lua` | Renders a note to a co-author so it can never read as the manuscript's own prose: in the DOCX as a Word comment with the author and date the note gives, anchored where the note stands, or over the text the span holds when the note is given as `note`; in the PDF as highlighted bracketed text after that text. The note's own text is stringified, so a citation in it does not reach the reference list. |
| `references-position.lua` | When the manuscript has no `::: {#refs}` div and cites something, writes a References heading and the div before the supplement heading, or at the end of a document without one, so the DOCX and the PDF both close the main text with the bibliography. Without it citeproc appends the list wherever the document ends, which in the PDF is after the supplement. |
| `placement.lua` | Sets each table placeholder's table, read from `tables/<id>.docx` with pandoc's DOCX reader, after its caption, inside a div of the class `table-file`, so the DOCX and the PDF show every table in place. For `make submit` the driver may pass another form for tables and for figures, `end` or `separate`, and in the DOCX the filter moves the tables, with their captions, to the end of each half on pages of their own, or leaves a table's caption alone, and moves figure legends to the end or leaves a legend alone in place, in Word's Image Caption style. It runs after the numbering, so a table's cells are never read as prose or as a caption, and after `references-position.lua`, so the end of a half is after its reference list. A placeholder without its file is warned about once per build; any other file for a placeholder, such as `tables/<id>.xlsx`, stops the build, naming it. |
| `docx-styles.lua` | DOCX only: maps a `style-` div onto the matching Word paragraph style, and gives a table placeholder the "Table Caption" style, as a figure's caption has "Image Caption". Where a table caption directly precedes a figure it puts an empty one-point paragraph between them, because pandoc's DOCX reader would otherwise read the table caption back as the figure's. It also clears each figure's identifier, which pandoc-crossref has finished with and which would otherwise become a hidden bookmark between paragraphs; Word moves that bookmark into the image's paragraph on saving, and pandoc then reads the caption twice. |
| `main-supplement-split.lua` | DOCX only. Runs last of the filters in `pipeline.yml`, keeping either the main text or the supplement, and the `byline` div in both; the citation filters and `strip-metadata.lua` run after it. The PDF is built without it and holds both halves. |
| `strip-metadata.lua` | Runs after the citation filters, dropping everything that is not document metadata so build settings and local paths do not reach the journal as Word custom properties. It keeps the settings a writer or the Typst theme reads: `abstract-title`, `toc`, `toc-depth` and `toc-title`, and for the PDF `header-includes`. |
| `manuscript-stats.lua` | Not in the pipeline. Measures the parsed manuscript for the submission packager: words, distinct citations, figures and tables in document order, each table marked as a placeholder or as written in the manuscript, the images set in the text rather than as a figure, the notes to a co-author still in the manuscript or in `paper.yml`, and whether the manuscript has a supplement. |
| `zotero.lua` | `make docx-live` only: replaces citations with Zotero Word fields. |
| `citeproc-parts.lua` | Not in `pipeline.yml`: the driver adds it in place of `--citeproc` for the PDF. It cuts the document where `main-supplement-split.lua` cuts the DOCX, runs citeproc on each half and joins them, so the PDF numbers the supplement's citations from 1 with its own reference list, as the supplementary DOCX does. Citeproc renders the citations; the filter only chooses what it is given. |
| `narrative-citations.lua` | Not in `pipeline.yml`: the driver adds it ahead of the citation filters, with static and live citations alike, when the style's Citation Style Language (CSL) file declares `citation-format="numeric"`. It stops the build on an in-text `@key`, which a numeric style prints as its number alone, and names each with its line and how to write it. It renders no names itself, since that is citeproc's job and the form of a name in the text is the journal's. |

## Third-party filters

| File | Source | Licence |
|---|---|---|
| `scholarly-metadata.lua` | [pandoc/lua-filters](https://github.com/pandoc/lua-filters/tree/master/scholarly-metadata), Albert Krewinkel and Robert Winkler | ISC |
| `author-info-blocks.lua` | [pandoc/lua-filters](https://github.com/pandoc/lua-filters/tree/master/author-info-blocks), Albert Krewinkel | ISC |
| `zotero.lua` | [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/), revision `199d652`, Emiliano Heyns | MIT |
| `zotero.lua`, lines 119-1856 | [lunajson](https://github.com/grafi-tt/lunajson), Shunsuke Shimizu (grafi), bundled into the filter by Better BibTeX upstream | MIT |

A Lua filter has no dependency mechanism — pandoc takes a path — so third-party filters can only arrive by being copied in. That is the whole reason these are here rather than declared somewhere.

`scholarly-metadata.lua` and `author-info-blocks.lua` last changed upstream in December 2021 and February 2021, and `pandoc/lua-filters` has cut no release since November 2021. Treat them as forks: the problem they solve — turning `author:` and `institute:` into a byline with affiliations, correspondence and ORCIDs — has not moved, and neither have they. Nothing upstream is worth watching for. `pandoc-scholar`, which repackaged the same filters, says in its own README that it is unmaintained.

`zotero.lua` is the opposite: Better BibTeX ships releases monthly. The copy here is upstream's file of March 2026, which still reported revision `199d652`. Upstream has changed it three times since, in October 2026, and now reports `5904ae6`; none of the three reaches a DOCX built here. The first, of 5 October, re-bundled the file's modules without changing them, removed the `print(url)` debug line that this copy had already removed, and fixed issue #3623, under which `transferable` always failed; the driver never sets that option. The other two, of 5 and 6 October, make the OpenDocument Text (ODT) writer's document handler run at all (upstream had named it `Doc`, which pandoc never calls) and move the ODT transfer notice into a paragraph, and this engine does not build ODT. Re-vendoring at revision `5904ae6` would change nothing in a DOCX or a PDF. `make check` checks a refresh only as far as its stand-in for Better BibTeX reaches: the lookup, the fields written for the answer, the stop on a key Zotero lacks or holds twice, and the stop on a request Better BibTeX does not answer with items; what Zotero's Word plugin does with the fields on Refresh it cannot check. Check again when Better BibTeX changes behaviour you need, not on a schedule.

All three have been reformatted to the layout used here, so a refresh is a re-application rather than a diff. Two carry behavioural changes as well, listed below; `scholarly-metadata.lua` has none recorded.

`author-info-blocks.lua`:
- renders the `orcid` author key, which upstream ignores
- prints neither the line nor the authors' mark for an institute whose name is empty, as in a paper just cloned, where upstream printed a bare "¹"
- leaves a document with no authors alone instead of failing on it
- joins two authors with "and" alone, where upstream wrote "A, and B"; three or more keep the serial comma
- in a DOCX, wraps the affiliation, equal-contribution, correspondence and ORCID lines in a div with the class `byline`, which `main-supplement-split.lua` keeps in both documents, because the byline and its marks are in both
- in a DOCX, writes the byline's marks as a raw superscript run, which the DOCX writer leaves out of the document's Author property, so Word shows the authors' names there without "1,2" attached

`zotero.lua`:
- the upstream check for a newer revision of itself, made over the network on every run, is removed, along with the version banner it printed to stdout
- a debug line that printed the request URL is removed
- `author_in_text_name` is added and called in place of upstream's `itemData.custom.author`. It returns `custom.author` where Better BibTeX fills it, as 9.0.77 does under an author-date style such as APA, and otherwise builds the name from the item's authors. Better BibTeX 9.0.77 leaves `custom.author` empty under a numeric style, and with upstream's code an in-text `@key` would then be left as plain text instead of becoming a Zotero field.
- in a DOCX, the `{#refs}` div becomes a Zotero bibliography field, `zotero_bibl_docx`, written as the Word plugin's Add/Edit Bibliography writes one; upstream writes the field for ODT only, which left the live DOCX's reference list empty
- the request to Better BibTeX goes through `curl` with `--noproxy '*'`, where upstream calls `pandoc.mediabag.fetch`. Pandoc sends every request through `$http_proxy` whatever `no_proxy` says, so with a proxy set the citekeys left the machine and the request never reached Zotero.

To refresh it, download the file from the Better BibTeX link above, re-apply all five changes, and update the revision recorded here and in the file's header. The added function is the one easiest to lose.

## Why lunajson stays

`zotero.lua` needs JSON: it asks Better BibTeX what a citekey is, over the local HTTP endpoint, and both the question and the answer are JSON. Lua has none built in, so Better BibTeX pasted lunajson inside their file and it came along with it. It is roughly 1,700 of the file's 2,500 lines, and its `sax` parser, about half of that, is never called.

Pandoc supplies `pandoc.json`, so the bundle could in principle go. It does not, deliberately. The two implementations differ where it matters: `pandoc.json` decodes JSON `null` to a sentinel where lunajson drops the key, decodes every number as a float, and sorts keys on encode. Those values become the `ZOTERO_ITEM CSL_CITATION` field that Zotero's Word plugin parses and rewrites, so the swap needs a normalising shim and a round-trip test through Word.

The cost is the reason, though. Removing it would turn every future Better BibTeX refresh into 1,700 lines of surgery plus that round-trip test, against an upstream that releases monthly — trading a licence notice already satisfied for permanent divergence. Leave it.

## Adding a filter

1. Write it in this directory. A filter that stops the build writes each problem to stderr, with its line in `main.md` where it has one, and then calls `os.exit(5, true)`. `error()` would make pandoc follow the message with a Lua stack traceback, which names lines of the engine rather than of the manuscript.
2. Insert an entry into `../pipeline.yml` at the position it must run, which is never after `main-supplement-split`.
3. Add to a paper under `../tests/papers/`, or add another paper, then record the expectation and read the diff:

   ```sh
   make -C .. check-regenerate
   ```

4. Run `make -C .. check`.
