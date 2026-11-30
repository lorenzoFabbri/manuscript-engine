# manuscript-engine

The machinery that turns a Markdown manuscript into a submission-ready DOCX, a Typst PDF, and a journal-shaped bundle. It is not a paper and it is not a template: it is the engine a paper pins.

To write a paper, clone [paper-template](https://github.com/lorenzoFabbri/paper-template) instead. It carries this repository as a submodule at `engine/`, and everything below describes what it finds there.

Cloning this repository on its own gives you the machinery and no manuscript to run it against. That is the right thing to clone to work *on* the engine — `make check` builds five complete papers out of `tests/papers/` — and the wrong thing to clone to write a paper.

## How a paper consumes it

A paper records the engine as a git submodule pinned to one commit, so the same source and the same pin produce the same document whenever it is rebuilt:

```
[submodule "engine"]
	path = engine
	url = https://github.com/lorenzoFabbri/manuscript-engine.git
	branch = release
```

`release` only ever points at a tagged release, so a paper that asks for a newer engine gets one that was tagged rather than whatever `main` happened to be:

```sh
git submodule update --remote engine
git -C engine describe --tags        # what you moved to
git add engine && git commit -m "Engine $(git -C engine describe --tags)"
```

A paper that never runs that stays on the commit its gitlink records. Nothing here checks for updates, and no build reaches the network except the two that say so: the live-citation lane and `refresh-bib.sh`, both of which talk to Zotero on `127.0.0.1` and nowhere else.

What a rebuild cannot promise is that a *different* pandoc gives the same bytes. The pin fixes the engine, not the toolchain around it; `tests/papers/TOOLING` records the pandoc, pandoc-crossref and typst versions the expected output was made with, and `make check` says so when yours differ.

## A study with several documents

A study repository holds one folder per document, such as `protocol/`, `analysis-plan/` and `manuscript/`, each with its own `paper.yml`, `main.md`, `references.bib`, `figures/` and `tables/`, and one engine submodule at its root, `engine/`. Every document therefore builds against the same pinned commit. A document is built from the study root with `make -C protocol docx`, and every other target the same way, and its outputs go to its own `build/`.

The engine relies on one thing only: that it runs with the document folder as the working directory, which `make -C` arranges. Each script finds its own files from where it sits, and every path into the document reaches it as an argument, so the engine can sit inside the document folder, as it does in a single paper, or one level above it, as it does in a study, and the document folder need not be the top of the git repository. The document's Makefile names the engine in one variable, `ENGINE`, which is `engine` for a paper at the root of its repository and `../engine` for a document in a study, and reaches every engine file as `$(ENGINE)/…`. `tests/study/document.mk` is the smallest Makefile that does this, and `make check` builds two documents with it from an engine one level up.

Tags are never moved or deleted, because a paper's pin has to stay reachable from a ref this repository advertises. A pinned commit that stops being reachable is a paper nobody can clone.

## What is here

| | |
|---|---|
| `pipeline.yml` | the filter order, as data. The driver reads it; a filter is added by inserting it at the position it must run, which is the end for most and never after `main-supplement-split`. |
| `run-pipeline.sh` | invokes pandoc, once per output, twice for DOCX |
| `filters/` | one job each. `filters/README.md` explains each, and how to add one. |
| `styles/` | CSL files, and `submission-rules/` — one profile per journal |
| `templates/` | the Typst theme, and where a Word reference-doc goes if you add one |
| `tests/` | five complete papers, a golden diff, and checks against the source; a study of two documents built from an engine one level up |
| `rename_for_submission.py` | packages the journal bundle behind a paper's `make submit` |
| `refresh-bib.sh` | rebuilds `references.bib` from a Zotero collection, behind a paper's `make bib` |
| `crossref.yml` | pandoc-crossref's caption settings, which it reads only from a metadata file |
| `Makefile` | `check`, `check-regenerate` and `lint`, for working on the engine itself |

Each directory documents itself: `filters/README.md`, `styles/README.md`, `styles/submission-rules/README.md`, `templates/README.md`, `tests/README.md`.

## Developing it

```sh
make check    # build all five test papers and the study, diff the papers, and check them against their sources
make lint     # shellcheck, ruff, yamllint
```

`make check` takes about fifteen seconds and builds twenty-one documents, a DOCX pair and a PDF for each of the five papers and the two study documents, plus a submission bundle for each that names a journal and has figures. `CLAUDE.md` holds the rules that are easy to break by accident, and how to cut a release.

## Requirements

`pandoc`, `pandoc-crossref`, [`yq`](https://github.com/mikefarah/yq) (mikefarah's, v4 — Debian and Ubuntu ship a different tool under that name), `typst` for the PDF and for `make check`, `pdftotext` from poppler, `unzip`, `curl`, and `python3`. Nothing needs installing with pip: the packager uses the standard library and reads YAML through `yq`. `make lint` uses `uvx`, which fetches its linters from PyPI. The live-citation lane and `refresh-bib.sh` need Zotero with Better BibTeX.

Tested against pandoc 3.14 with pandoc-crossref 0.3.26 and typst 0.15.1, the versions CI installs. `tests/papers/TOOLING` records the pandoc, pandoc-crossref and typst versions the goldens were made with, and `make check` compares against them: pandoc and pandoc-crossref are compiled against each other and upgrade together, and typst renders the PDF the cross-reference check reads, so a version difference otherwise reads exactly like a regression. Under pandoc 3.10.1 every check against the source still passes and the goldens differ only in the names of embedded images; nothing older is tested.

## Credits

`filters/` vendors three third-party filters, each recorded with its source and licence in `filters/README.md`: `scholarly-metadata.lua` and `author-info-blocks.lua` from pandoc's Lua filter collection, and `zotero.lua` from [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/). The citation styles under `styles/` come from the [Citation Style Language](https://github.com/citation-style-language/styles) project and are licensed CC BY-SA 3.0.

This engine was built with [Claude Code](https://claude.com/claude-code), which wrote much of the pipeline, the tests and this documentation under review.

That applies to the tool, not to anything you write with it. Nothing in a built manuscript, a PDF or a submission bundle records how the tool was made: the engine strips its own metadata from the output.

The engine's own code is MIT — see `LICENSE`.
