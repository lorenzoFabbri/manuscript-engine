# Changelog

Changes to the engine. A paper carries this file at `engine/CHANGELOG.md`; it is how you see what a `git submodule update --remote` moved you across.

## 3.0.1

Documentation corrections found by auditing both repositories before making them public. No build behaves differently.

- **Four journal profiles and `submission-rules/README.md` still described limits as living in the profile.** They moved to the paper's `paper.yml` in 2.1.0, and the packager now rejects a `limits` key outright — so `research-synthesis-methods` was telling a reader to add three keys that would make the build exit 3, and `ejc` named a fourth.
- **Two example ORCID iDs resolved to living people.** `0000-0001-5109-3700` and `0000-0003-1527-0030` are the iDs in ORCID's own API documentation, and the test papers asserted them against Charles Babbage and Grace Hopper. They are replaced with iDs that fail ORCID's checksum and so can never be issued. `0000-0002-1825-0097` stays: that is Josiah Carberry, ORCID's fictional persona.
- `CLAUDE.md` said three vendored filters carry local modifications, which `filters/README.md` had already been corrected to deny — three are reformatted, two carry behavioural changes.
- `tests/README.md` said every test paper has `figures/`, `tables/` and `checklists/`, three lines above the row explaining that `editorial` exists because it has none; and it explained the one-pixel-PNG trick without mentioning that the table fixtures are eleven-byte files reading `placeholder`.
- `crossref.yml`, the `Makefile` and the `uv` files were tracked and named in no listing. The packager example in `submission-rules/README.md` could not run as written. The driver's citation-style error named a path that is right for a paper and wrong for the engine's own harness. The example Zotero collection named an institution.
- `.claude/settings.local.json` is ignored by this repository rather than by one machine's global file.

## 3.0.0

The engine is its own repository. A paper pins it as a submodule rather than copying it, so a fix reaches papers already written.

- **The paper moved out.** `main.md`, `paper.yml`, `references.bib`, `figures/`, `tables/`, `checklists/` and the paper's Makefile now live in [paper-template](https://github.com/lorenzoFabbri/paper-template), which carries this repository at `engine/`. Starting a paper is `git clone --recurse-submodules` of that repository; the GitHub template route is gone.
- **A paper opts into a fix.** `git submodule update --remote engine` follows the `release` branch, which only ever points at a tagged release. A paper that never runs it stays reproducible at the commit its gitlink records. Nothing checks for updates and no build reaches the network.
- **The engine has a Makefile.** `make check` and `make check-regenerate` run from inside this repository, so a filter change and its regenerated goldens land in one commit again — which stopped being expressible once the harness lived across a repository boundary. `make lint` names its shell scripts rather than globbing them.
- **Its own `.gitignore`.** A superproject's ignore rules do not reach inside a submodule, so `__pycache__/` and `.ruff_cache/` — previously covered by the paper root's file — would have made the engine read as dirty in every paper.
- `LICENSE`: the engine's own code is MIT. The vendored filters' ISC and MIT notices and the CSL styles' CC BY-SA stay in `filters/README.md` and `styles/README.md`, and the credits that used to sit in a README `make init` overwrote now ship with the engine, inside every paper.
- Corrected the documentation that only made sense from the paper root: a packager example that reached out of the repository, paths written `engine/…` from inside `engine/`, a test directory renamed two versions ago, and a claim of local modifications to three vendored filters where two are listed.
- `.claude/settings.json` no longer allows a script deleted in 2.3.0.

## 2.3.0

Tests that check the output against the manuscript, rather than against a recording of themselves.

- **The suite now builds with the driver the Makefile uses.** The old harness assembled its own filter list, ignored `target:`, and ran neither citeproc nor `strip-metadata.lua` — it attested to a combination no build performed. That is how checklist anchoring came to have no coverage at all while its golden recorded the un-anchored heading as correct.
- **Four complete papers** replace five fixtures of 28 to 51 words: a cohort study at realistic scale, a systematic review, an editorial, and a deliberately hostile document. Between them they exercise maths, footnotes, lists, quotes, inline tables, locators, mixed citation groups, non-Latin text, unlabelled figures, and a div spanning the supplement boundary — none of which anything tested before.
- **`check-faithful.py` compares each built document against its source**: no prose lost, no unresolved reference, no source syntax surviving, every cited work in the reference list, gapless numbering, captions keeping their formatting, checklist anchors landing, nothing leaking into document properties, and a bundle that numbers figures the way the manuscript does.
- Every check was confirmed by reintroducing the bug it exists for. Two were strengthened when that showed they did not fail: the reference-list check was matching an author's surname anywhere in the document, including the byline, and the checklist check took its expectations from the same manuscript it was checking.
- `docx-extractable.sh` is absorbed and deleted; its assertions are checks with a wider reach.
- The harness compares the pandoc and pandoc-crossref versions against those recorded with the goldens, rather than printing them and hoping.

## 2.2.0

A second review round, verifying the 2.1.0 fixes and hunting what they missed. Four more silent corruptions, all reproduced before being fixed.

- **`make submit` crashed on any manuscript containing a list or a blockquote.** The measurement filter assumed every block held inlines. It now walks, so lists, quotes, tables and definition lists are counted, and a citation in a table cell is found.
- **A cross-reference grouped with a real citation deleted the citation.** `[@tbl:s1; @lovelace1843]` became "Table S1", losing the reference from the text and the bibliography. Prefixes and locators were dropped the same way. Anything not resolved here is now handed on untouched.
- **A div spanning the supplement boundary vanished from both documents.** The split walked bottom-up, so a heading inside a wrapper decided the fate of the wrapper. It now walks top-down and keeps a div when anything inside it is kept.
- **Tables were still packaged by filename sort**, so a supplementary table could ship as Table 1. They are numbered from the manuscript, like figures: `{#tbl:baseline}` names `tables/baseline.docx`, and a declared table with no file is an error.
- A missing citation style silently reformatted every reference in the manuscript. It is now an error.
- `make pdf` never checked for unresolved cross-references; only `make docx` did.
- Checklist classes must be written `checklist-strobe-2`. Matching by shape alone captured layout classes like `col-md-6` and could overwrite an identifier the pipeline resolves against.
- An unlabelled figure shifted the numbering of every figure after it. Only labelled figures are packaged, and the rest are reported.
- When Better BibTeX fails to answer, the error says so instead of blaming your citekeys.
- A test case with no recorded expectation, and an empty supplement, both used to pass.
- Corrected the documentation that had drifted: the vendored filters' upstreams and local changes, where limits live, what `engine/templates/` holds, and the requirement on PyYAML.

## 2.1.0

Fixes found by reviewing the template against what it claimed to do. Three of them corrupted output silently.

- **Captions keep what you wrote in them.** `crossref-preprocess.lua` rebuilt every table and supplementary figure caption from plain text, so italics, bold and maths were lost and a citation inside a caption was turned into literal `[@key]` brackets — visible in the manuscript and missing from the bibliography. Captions are now prepended to, never rebuilt.
- **Numbering reaches nested items.** The same filter walked only top-level blocks, so a table inside a styled div or a blockquote was never numbered and shipped as `¿tbl:label?`.
- **An unresolved cross-reference fails the build** instead of being reported in passing and shipped.
- **Figures are numbered by the manuscript, not by filename.** The packager sorted filenames, which made a supplementary figure `Figure1` whenever its name sorted first. Supplementary figures now package as `FigureS1`.
- **References are counted from the parsed document.** The regex counted cross-reference labels: the demo manuscript reported 9 references where it cites 3, which would false-fail against any journal with a low cap.
- **A manuscript with no authors builds** instead of crashing the author filter and producing an empty document.
- Co-author notes are annotated in every format. They were DOCX-only, so a note passed into the PDF — the review copy — as ordinary prose.
- Checklist anchors accept any standard. Four were hardcoded, so `{.consort-6a}` was silently ignored while a shipped profile required CONSORT.
- `short-title` is the PDF running head. It was written by `make init` and read by nothing.
- Journal profiles no longer carry word or reference limits; those live in `paper.yml` under `build.limits`, where the person submitting can see them. An unrecognised key in a profile is now an error.
- One golden test over the whole pipeline replaces eight per-filter ones, with fixtures for nested structure, rich captions and a paper with no supplement. An empty render fails rather than passing. Every defect above was invisible to the per-filter suite by construction.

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
