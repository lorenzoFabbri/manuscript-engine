# manuscript-engine — Pandoc + Lua filter pipeline for epiworkflow

This directory is the **manuscript build engine** shared across every paper repo by symlink. It takes Markdown source (authored in `manuscript/main.md` + `manuscript/supplement.md` inside a paper repo) and produces DOCX (primary), Typst PDF (secondary), and optional preview HTML.

## Philosophy

One source, many outputs. Prose is written once in Markdown. Lua filters perform **AST-level** transforms that Markdown-level text processing cannot do cleanly:

- Main / supplement split from a single `main.md` (via pandoc-div markers).
- Checklist line-anchoring (STROBE, RECORD, PRISMA 2020).
- DOCX-specific tweaks: caption positioning, co-author comment stubs, style-map handling.

**Out of scope for Lua filters** (authoritatively per plan §9):

- Lexical audits (INV-11 banned verbs, banned-phrase scans) — these run in the pre-commit hook and the `/write` runtime guard. Keeping them out of Lua filters prevents duplicate-authority drift.
- Cross-references — use `pandoc-crossref` off the shelf.
- Citation rendering — use Pandoc's built-in `citeproc`.

Re-introducing a lexical check into a Lua filter requires a logged override per `.claude/rules/process.md`.

Current filter count: **7** (6 in `pipeline.yml` + `zotero.lua` conditional). Each filter has a single responsibility. Golden-file test pairs exist for 6 of 7 filters; `zotero.lua` is excluded because it requires a running Zotero instance with Better BibTeX (see `tests/cases/zotero/README.md`).

## Invocation

The engine is invoked through skills, not by direct `make` calls:

- `/manuscript-build` — Phase 4/5. Runs `make all` (live Better BibTeX) or `make ci` (static committed bib) inside the paper repo.
- `/manuscript-build --check` — runs `tests/run-tests.sh`, the golden-file harness.
- `/typst-compile` — Phase 4/5. Runs `make typst`.
- `/bib-refresh` — Phase 4/5. Runs `make zotero-refresh`, calling mcp-zotero (see `.claude/rules/*.md` and plan §10).

Hand-invoking `make` at a paper-repo root is supported for debugging. Submission-gate builds go through the skill so the build is logged to `quality_reports/session-log.md`.

## Dual Zotero path

Per plan §9 and §10, the engine supports two bibliography lanes:

| Make target | Bibliography source | Use case |
|---|---|---|
| `make all` | Live Better BibTeX export via local Zotero | Desktop authoring |
| `make ci` | Committed static `references.bib` | Reproducibility; co-author clones; continuous-integration builds |
| `make zotero-refresh` | Regenerates `references.bib` from a named Zotero collection via mcp-zotero | Keeps the static file in sync without manual export |

Both `all` and `ci` consume the same `references.bib` path. A commit of the static file upgrades a desktop-only setup to a CI-capable one transparently. The two lanes never race: library management (`zotero-refresh`) never edits mid-build, and the build never talks to the Zotero API directly.

## Pipeline declaration

The filter order is **not** implicit in the Makefile; it is declared in `pipeline.yml` and executed by a small driver. This is deliberate — the Makefile is a tooling surface; the ordering rule is data.

```yaml
# pipeline.yml (shape; see file for the canonical list)
filters:
  - name: main-supplement-split
    path: filters/main-supplement-split.lua
    produces: [main.md, supplement.md]
  - name: checklist-anchor
    path: filters/checklist-anchor.lua
  - name: docx-tweaks
    path: filters/docx-tweaks.lua
    target: docx
```

The driver (`scripts/run-pipeline.sh`) reads `pipeline.yml`, invokes Pandoc with each filter in declared order, and halts on the first non-zero exit. The filter list grows by appending to `pipeline.yml`; Makefile targets are untouched.

## Tables

The **design** is: tables are authored as Markdown or via `tinytable` in `code/R/tables/*.R` and rendered into `tables/*.docx` at build time. The engine ingests `tables/*.docx` via pandoc-div markers in `main.md`. Hand-curated DOCX placeholders are not shipped — they were a failure mode in earlier workflows (drift between the R-produced table and the committed placeholder).

## Typst secondary

`make typst` compiles the same Markdown to a Typst PDF for preprints and PDF-accepting submissions. Typst theming uses built-in `#set page` and `#set text` declarations in the paper's Typst template; no external theme directory. Paper repos override via `CLAUDE.md` front-matter (`typst_theme:`).

## Submission packager

`scripts/rename_for_submission.py` renames and packages outputs per journal convention. Per-journal rules live in `styles/<journal>.yml` (matches the `.claude/references/journal-profiles.md` entries). The packager produces a submission-ready ZIP: DOCX, figures, tables, cover letter, checklist, supplement.

## Styles

`styles/` ships a **small** CSL set (Nature, Vancouver, AMA, APA 7). Larger collections are per-paper opt-in. Per plan §9: "Drop CSL bloat."

Per-journal CSL and rename rules are referenced by filename; the raw CSL files are pulled from the canonical citation-style-language repository at build time when absent, not vendored in bulk here.

## Directory layout

```
.claude/resources/manuscript-engine/
├── README.md                     (this file)
├── Makefile                      (make all | ci | typst | zotero-refresh | check)
├── pipeline.yml                  (filter order declaration)
├── scripts/
│   ├── run-pipeline.sh           (driver; reads pipeline.yml)
│   └── rename_for_submission.py  (submission packager)
├── filters/
│   ├── main-supplement-split.lua
│   ├── checklist-anchor.lua
│   └── docx-tweaks.lua
├── styles/
│   ├── README.md                 (pointers to canonical CSL sources)
│   ├── nature.csl                (or fetched at build time)
│   ├── vancouver.csl
│   ├── ama.csl
│   ├── apa-7.csl
│   └── submission-rules/
│       └── <journal>.yml         (rename + style rules; one worked example shipped)
├── templates/
│   ├── README.md                 (reference-doc precedence + authoring)
│   └── reference-doc.docx        (optional; paper-repo override takes precedence)
└── tests/
    ├── run-tests.sh              (golden-file harness)
    └── cases/
        └── <filter>/
            ├── input.md
            └── expected-<output>.md
```

## Dependencies

- `pandoc` ≥ 3.1 (Lua 5.4 scripting; filter API v2).
- `pandoc-crossref` (cross-references).
- `typst` ≥ 0.12 (optional; only for `make typst`).
- `yq` (reads `pipeline.yml`).
- `diff` (golden-file comparison).
- `python` ≥ 3.11 (for `rename_for_submission.py`).

The paper repo's `renv` does not manage these — they are host-level dependencies. The `{rix}` backend (opt-in per `.claude/rules/reproducibility.md`) does carry Pandoc and Typst pinned to reproducible versions; papers that trip the `{rix}` trigger use the Nix-supplied Pandoc.

## Testing

`tests/run-tests.sh` is a golden-file harness: for each `tests/cases/<filter>/` directory, it runs Pandoc with the named filter over `input.md` and diffs against `expected-<output>.md`. A passing test produces an empty diff; a failing test prints the diff and exits non-zero.

Golden-file tests are the engine's regression safety net. Changes to tested filters land alongside an updated test pair. `/manuscript-build --check` refuses a build if the harness fails. `zotero.lua` is excluded from the harness (requires a live Zotero instance); all other filters are tested.
