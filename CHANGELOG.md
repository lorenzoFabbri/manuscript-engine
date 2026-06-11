# Changelog — manuscript-engine

All notable changes to the build engine. The engine is versioned independently of `epiworkflow-v2`, which vendors a
pinned tag into each paper at `<paper>/.engine/` (epiworkflow-v2 spec §13). Record every filter add/remove here
(the v1 engine grew 3→7 filters undocumented — that gap is closed by this file).

## [1.0.0] — initial

- Imported verbatim from epiworkflow v1 `.claude/resources/manuscript-engine/`: the 7 Lua filters
  (`scholarly-metadata`, `author-info-blocks`, `crossref-preprocess`, `checklist-anchor`, `docx-tweaks`,
  `main-supplement-split`, `zotero`), `run-pipeline.sh`, the `Makefile`, `pipeline.yml`, the golden-file test
  harness, `rename_for_submission.py`, the CSL seed styles, and the per-journal submission rules.

## Planned (v2 spec §13)

- Replace the ~2,450-line vendored `lunajson` parser in `filters/zotero.lua` with Pandoc ≥ 3.1.1's `pandoc.json`
  (keep a `cjson` shim fallback); add an offline-detection guard.
- Add `tests/docx-extractable.sh` — the DOCX/source word-count parity gate, wired into `make check` (the native fix
  for "DOCX outputs are not scanner-parseable"; scanners read the source markdown, this gate guards the binary).
- Add the `themes/epiworkflow-deck.typ` slide theme for `/talk`.
