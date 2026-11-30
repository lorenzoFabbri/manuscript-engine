# tests/

Five complete papers, built by the same driver a real build uses, then checked two ways; and a study of two documents, built from an engine one level up and checked for any build that reaches outside its document.

## Why two ways

A golden test answers "did this change?". It cannot answer "is this right?", because the answer it compares against is a recording of the code's own output. Regenerate a golden while a bug is live and the bug becomes the expectation. That has happened here.

So the goldens are joined by `check-faithful.py`, which compares the built documents against the **manuscript they came from**. Those checks derive their expectations from the source, so no recording can poison them.

## The papers

Each of `papers/<name>/` is a paper: `paper.yml`, `main.md` and `references.bib` always, then `figures/`, `tables/` and `checklists/` as that paper needs them; `editorial` has none of the last three, which is the point of it. They are built into `papers/<name>/build/`, which is not tracked.

| Paper | Holds against |
|---|---|
| `causal-cohort` | the ordinary case at realistic scale: five main figures, four main tables, a supplement with its own, cross-references between the two, checklist anchors on headings and divs, and a bibliography long enough for an off-by-one to show |
| `systematic-review` | ordered and bullet lists, block quotes, an inline table alongside placeholder divs, `@sec:` references, a required PRISMA checklist |
| `editorial` | the short path: one author, no supplement, no figures, no tables, absent directories |
| `skeleton` | what a paper is the moment it is cloned: headings, the supplement marker, no citations, an empty bibliography, no figures or tables. The state every paper passes through, and the one a fixture is least likely to have. |
| `kitchen-sink` | everything hostile at once — maths inline and display, footnotes, links, code, accented and non-Latin text, a citation with a locator, a mixed cross-reference and citation group, an unlabelled figure, an image with no caption, a div spanning the supplement boundary, co-author comments with and without attributes, a two-word style name, a checklist anchor on a paragraph, three authors with ORCIDs in both accepted forms |

`study/` holds the parts of a study repository, one that keeps several documents beside a single engine: two documents, `manuscript/` and `protocol/`, and `document.mk`, which `check-study.sh` copies into each as its Makefile. The script assembles them in a temporary directory whose name contains a space, with a copy of the engine at its root as `engine/`, and builds each document from the root with `make -C <document>` for `docx`, `pdf` and, when its `paper.yml` names a journal, `submit`. While one document builds, the script removes permissions so that the build cannot read the other document or the files at the root, cannot list or write the root, and cannot write the engine. The root holds a `paper.yml`, a `references.bib` and a `README.md`, so a build that looks for any of them above its own folder fails. The protocol alone has a `reference-doc.docx`, which the script generates with a font name of its own, so a check can tell which documents were styled by it.

Figures are small generated PNGs, each with different bytes, so a check can ask whether `Figure1` is the figure the manuscript calls Figure 1 rather than merely whether a file of that name exists.

The `.docx` files under `tables/` are not documents: each holds the word `placeholder`. The packager copies a table by the name the manuscript declares and never parses it, so a real document would test nothing the filename does not.

## What is checked

Per paper, against the source rather than a recording:

- **no prose is lost** — every content word of the manuscript reaches the document that should hold it
- **no unresolved cross-reference** survives, in the DOCX, the supplement or the PDF
- **no source syntax** survives: no `[@key]`, no bare `@key`
- **every cited work appears in the reference list**, matched by its author from `references.bib`, searched in the reference section alone
- **numbering is gapless and in document order**, separately for the main text and the supplement
- **captions keep their inline formatting**
- **checklist anchors reach the document** as Word bookmarks named after the class, each named once, with an id no other bookmark shares; and every anchor a file in `checklists/` cites exists
- **nothing leaks from the main DOCX** — no build settings in its document properties, no `/Users/` or `/home/` path in any of its XML parts
- **the bundle numbers figures as the manuscript does**, compared by content

Per document of the study, with the rest of the repository locked:

- every target succeeds and writes its outputs into the document's own `build/`
- nothing outside the document changed, compared by checksum, which catches a write the permissions did not stop, as when the suite runs as root
- the document carries its own title and not its neighbour's
- only the document with a `reference-doc.docx` is styled by it
- no path into the study, absolute or `../engine`, reaches the DOCX or the PDF

`make bib` and `make docx-live` are not run, because both talk to Zotero and the result would depend on whether it is running on the machine. `refresh-bib.sh` takes the collection and the output file as arguments and touches nothing else, and `docx-live` goes through the same driver as `docx`.

## Running

```sh
make check              # build every paper, diff, and check
make check-regenerate   # record the renderings again, then read the diff
```

The harness prints the pandoc, pandoc-crossref and typst versions and compares them against those recorded in `papers/TOOLING` when the goldens were made. A mismatch is announced, because otherwise a version difference reads exactly like a regression.

## Adding a check

The checks are worth having only if they fail when they should. Each one was confirmed by reintroducing the bug it exists for and watching it catch it:

| Reintroduce | Caught by |
|---|---|
| rebuilding captions with `stringify` | source syntax, and the golden |
| cataloguing only top-level blocks | numbering |
| returning a bare label from the `Cite` handler | the reference list |
| walking the split bottom-up | prose kept |
| dropping `strip-metadata.lua` | leakage |
| writing `{.consort-6a}` instead of `{.checklist-consort-6a}` | the checklist contract |
| leaving the named bookmark to pandoc 3.12 or later, which hides and hashes it | the checklist contract |
| giving every checklist bookmark the same id | checklist bookmarks |
| sorting packaged figures by filename | the bundle |
| the packager reading `paper.yml` from the folder above the document | the study's lock |
| the driver writing a log beside the document's folder | the study's lock, and its snapshot when the lock is removed |
| the driver writing a file into the engine | the study's lock |
| the driver dropping `--metadata-file` | the study's own-title check |
| the driver dropping `--reference-doc` | the study's reference-document check |
| the driver putting the document's folder into the DOCX's `subject` | the study's path check |

Do the same for anything you add. A check that has never failed has not been tested.
