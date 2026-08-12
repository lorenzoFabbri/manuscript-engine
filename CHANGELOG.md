# Changelog

Changes to the template. A paper cloned from it does not carry this file; `make init` removes it.

## 2.0.0

The repository is a paper template rather than a build engine vendored into other repositories. Cloning it gives you a paper: `main.md`, `paper.yml`, and `make docx`.

- One configuration file. Title, authors, affiliations, ORCIDs, target journal, citation style and Zotero collection live in `paper.yml`. The build variables that used to be passed to `make` are gone.
- `make init` turns a clone into a paper and removes the template's own scaffolding.
- Build targets say what they produce: `docx`, `docx-live`, `pdf`, `bib`, `submit`, `check`, `lint`, `clean`.
- `make docx-live` builds the handoff document for revision in Word, with Zotero field codes instead of formatted citations, and supplies the document preferences the Word plugin needs.
- `make bib` refreshes `references.bib` from a Zotero collection over Better BibTeX's HTTP endpoint.
- `make submit` enforces the journal's word and reference limits before packaging, and warns when the journal profile has not been verified against the publisher's current instructions.
- 21 journal profiles, 17 of them verified against the publisher's own pages, each recording its source and the date it was read.
- Four CSL styles are committed, so no build fetches anything.
- `author-info-blocks.lua` renders ORCID iDs.
- `tests/docx-extractable.sh` checks that the built DOCX still contains the manuscript, catching a filter that drops a section or a split that keeps the wrong half.
- `make lint` runs shellcheck, ruff and yamllint through `uvx`.

## 1.0.0

Seven Lua filters, the pipeline driver, the golden-file harness and the submission packager.
