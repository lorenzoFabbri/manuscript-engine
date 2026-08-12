# manuscript-engine

A template for writing a paper. Clone it, fill in one config file, write Markdown, and get a submission-ready DOCX, a Typst PDF, and a journal-shaped bundle.

It exists because the alternatives all lose something. Word loses reproducibility and version control. LaTeX loses your co-authors. Google Docs loses the bibliography. Writing in Markdown and building the rest keeps the source in git, keeps the citations in Zotero, and still hands your co-authors a Word file they can track-change.

## Start a paper

```sh
gh repo create my-paper --template lorenzoFabbri/manuscript-engine --private --clone
cd my-paper
make init
```

`make init` asks for the title, the first author and the target journal, writes `paper.yml`, and removes the scaffolding that exists only to develop the template. If you cloned rather than used the template button, it also offers to replace the template's commit history with a single commit for your paper. From then on the repo is your paper, and nothing in it refers to the template.

## Write

Prose lives in `main.md`. Everything after the `{#sec:supp}` heading is supplementary material and becomes its own document at build time.

Metadata lives in `paper.yml` and nowhere else: title, authors, affiliations, ORCIDs, target journal, citation style, Zotero collection. There is no second place to change the title.

The authoring conventions are all visible in the `main.md` you start with:

| To write | Use |
|---|---|
| a citation | `[@key]`, `[@one; @two]`, or `@key` in text |
| a figure | `![Caption.](figures/flow.png){#fig:flow}`, referenced as `@fig:flow` |
| a table | a `::: {#tbl:baseline}` div holding the caption, referenced as `@tbl:baseline` |
| the supplement boundary | `# Supplementary Material {#sec:supp}` |
| a checklist anchor | `{.checklist-strobe-4}` on a heading, or a `::: {.checklist-record-6}` div — any instrument |
| a Word paragraph style | `::: {.style-abstract}` |
| a note to a co-author | `[text]{.coauthor-comment author="AL" date="2026-08-12"}` — highlighted in every output, never mistakable for prose |

Figures are files you drop in `figures/`. Tables are files you drop in `tables/`, produced by whatever makes your tables. Neither is authored inline.

Numbering is automatic and consistent across both documents: main items are `Figure 1`, supplementary items are `Figure S1`, and a reference from the main text to a supplementary figure resolves correctly because both builds see the whole manuscript.

## Build

```sh
make docx       # build/main.docx and build/supplement.docx
make pdf        # build/main.pdf, double-spaced and line-numbered for review
make bib        # refresh references.bib from your Zotero collection
make submit     # a journal-ready bundle for the journal in paper.yml
make check      # the pipeline still produces the same document, and the DOCX still holds it
make lint       # shellcheck, ruff, yamllint
make clean      # remove build/
```

Everything in `build/` is reproducible from `main.md` and `paper.yml`, so none of it is tracked.

## Citations

`make docx` renders citations with citeproc from the committed `references.bib`. It needs no Zotero and no network, so a co-author who clones the repo can build it.

`make bib` refreshes `references.bib` from the Zotero collection named in `paper.yml`. Give the full path from the library root, as the collection is nested in Zotero:

```yaml
build:
  zotero-collection: "Projects/Postdocs/Bladder"
```

## Revision, and the Word problem

Once reviews come back, the document usually stops being Markdown and becomes a `.docx` passed between co-authors. That is fine, but citations added in Word during that phase have to be real Zotero citations, or the numbering and the bibliography come apart.

`make docx-live` builds for that handoff. Its citations are Zotero field codes rather than formatted text, so anyone with Zotero and the Word plugin can insert, refresh and restyle references inside the document. It needs Zotero running with Better BibTeX, and it is the one build that is not reproducible offline.

Open Zotero's document preferences once in the delivered file before the first Refresh. Until you do, each citation shows as `<Do Zotero Refresh: …>`, which is the placeholder Word replaces.

Both citation forms convert: `[@key]` becomes a field, and the in-text `@key` becomes the author's name followed by a field. A key that is not in your library fails the build rather than passing quietly, because a citation that looks finished and cannot be refreshed is worse than no build at all.

Use `make docx` for everything else: it is faster, needs nothing running, and produces the plain formatted citations a journal expects.

## Submission

`make submit` reads the journal key from `paper.yml`, checks the manuscript against the limits you recorded there, renames every artefact to the journal's required filenames, and writes a ZIP.

Limits are checked before anything is copied, and all violations are reported at once:

```
[packager] ERROR: abstract is 341 words, limit 200
[packager] ERROR: 63 references cited, limit 50
```

The manuscript is measured from the parsed document rather than from the Markdown, so a cross-reference is never counted as a citation, and figures are numbered by where the manuscript uses them rather than by how their filenames sort.

The limits themselves live in `paper.yml`, under `build.limits`, because a number copied from a publisher's page goes stale and the person who can tell whether it is still right is the one about to submit:

```yaml
build:
  journal: aje
  limits:
    abstract: 200
    main_text: 4000
    references: ~
```

`engine/styles/submission-rules/` holds one file per journal, describing what the journal wants each file **called** and what it requires alongside the manuscript. Each carries a `verified` flag and the URL it was read from; packaging against an unverified profile warns.

## Requirements

`pandoc`, `pandoc-crossref`, `yq`, `typst` for `make pdf`, and `python3` with PyYAML for `make submit`. `make lint` uses `uvx`. `make docx-live` and `make bib` need Zotero with Better BibTeX.

Tested against pandoc 3.10.1 with pandoc-crossref 0.3.25 and typst 0.15.1. `make check` prints the pandoc and pandoc-crossref versions it ran with: those two are compiled against each other and upgrade together, and the expected test output depends on both.

## Layout

```
paper.yml          the only file you edit for a new paper
main.md            prose, main text and supplement
references.bib
figures/ tables/ checklists/
build/             outputs, untracked
engine/            the machinery: filters, driver, styles, tests
```

## Credits

`engine/filters/` vendors three third-party filters, each recorded with its source and licence in `engine/filters/README.md`: `scholarly-metadata.lua` and `author-info-blocks.lua` from pandoc's Lua filter collection, and `zotero.lua` from [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/). The citation styles under `engine/styles/` come from the [Citation Style Language](https://github.com/citation-style-language/styles) project and are licensed CC BY-SA 3.0.

This template was built with [Claude Code](https://claude.com/claude-code), which wrote much of the pipeline, the tests and this documentation under review.

That applies to the tool, not to anything you write with it. Nothing in a built manuscript, a PDF or a submission bundle records how the tool was made: the engine strips its own metadata from the output, and `make init` removes this file along with the rest of the template's scaffolding. What you author is yours, and the build says nothing about it.

`engine/` is documented where it lives: `engine/filters/README.md` for what each filter does and how to add one, `engine/styles/README.md` for citation styles, `engine/tests/README.md` for the test harness.
