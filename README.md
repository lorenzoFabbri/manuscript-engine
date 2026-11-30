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

Tags are never moved or deleted, because a paper's pin has to stay reachable from a ref this repository advertises. A pinned commit that stops being reachable is a paper nobody can clone.

## What is here

| | |
|---|---|
| `pipeline.yml` | the filter order, as data. The driver reads it; a filter is added by inserting it at the position it must run, which is the end for most and never after `main-supplement-split`. |
| `run-pipeline.sh` | invokes pandoc, once per output, twice for DOCX |
| `filters/` | one job each. `filters/README.md` explains each, and how to add one. |
| `styles/` | CSL files, and `submission-rules/` — one profile per journal |
| `templates/` | the Typst theme, and where a Word reference-doc goes if you add one |
| `tests/` | five complete papers, a golden diff, and checks against the source |
| `rename_for_submission.py` | packages the journal bundle behind a paper's `make submit` |
| `refresh-bib.sh` | rebuilds `references.bib` from a Zotero collection, behind a paper's `make bib` |
| `crossref.yml` | pandoc-crossref's caption settings, which it reads only from a metadata file |
| `Makefile` | `check`, `check-regenerate` and `lint`, for working on the engine itself |

Each directory documents itself: `filters/README.md`, `styles/README.md`, `styles/submission-rules/README.md`, `templates/README.md`, `tests/README.md`.

## Developing it

```sh
make check    # build all five test papers, diff them, and check them against their sources
make lint     # shellcheck, ruff, yamllint
```

`make check` takes about ten seconds and builds fifteen documents, a DOCX pair and a PDF for each paper, plus a submission bundle for each paper that names a journal and has figures. `CLAUDE.md` holds the rules that are easy to break by accident, and how to cut a release.

## Requirements

`pandoc`, `pandoc-crossref`, [`yq`](https://github.com/mikefarah/yq) (mikefarah's, v4 — Debian and Ubuntu ship a different tool under that name), `typst` for the PDF and for `make check`, `pdftotext` from poppler, `unzip`, `curl`, and `python3`. Nothing needs installing with pip: the packager uses the standard library and reads YAML through `yq`. `make lint` uses `uvx`, which fetches its linters from PyPI. The live-citation lane and `refresh-bib.sh` need Zotero with Better BibTeX.

Tested against pandoc 3.14 with pandoc-crossref 0.3.26 and typst 0.15.1, the versions CI installs. `tests/papers/TOOLING` records the pandoc, pandoc-crossref and typst versions the goldens were made with, and `make check` compares against them: pandoc and pandoc-crossref are compiled against each other and upgrade together, and typst renders the PDF the cross-reference check reads, so a version difference otherwise reads exactly like a regression. Under pandoc 3.10.1 every check against the source still passes and the goldens differ only in the names of embedded images; nothing older is tested.

## Credits

`filters/` vendors three third-party filters, each recorded with its source and licence in `filters/README.md`: `scholarly-metadata.lua` and `author-info-blocks.lua` from pandoc's Lua filter collection, and `zotero.lua` from [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/). The citation styles under `styles/` come from the [Citation Style Language](https://github.com/citation-style-language/styles) project and are licensed CC BY-SA 3.0.

This engine was built with [Claude Code](https://claude.com/claude-code), which wrote much of the pipeline, the tests and this documentation under review.

That applies to the tool, not to anything you write with it. Nothing in a built manuscript, a PDF or a submission bundle records how the tool was made: the engine strips its own metadata from the output.

The engine's own code is MIT — see `LICENSE`.
