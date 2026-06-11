# tests/ — golden-file regression harness

## Purpose

Each Lua filter in `filters/` has at least one golden-file test pair under
`tests/cases/<filter-name>/<case-name>/`. The harness runs Pandoc with the
named filter over `input.md` and diffs the produced output against the
committed expected file(s). Any change to a filter lands alongside either
an updated expected file or a new test case.

## Invocation

```bash
# Direct (debug):
./run-tests.sh

# Through the engine's Makefile:
make -C ../ check

# Through the skill (Phase 5):
/manuscript-build --check
```

Exit codes: `0` all passed, `1` at least one failure, `2` harness setup error
(pandoc missing, cases directory missing).

## Case shape

Each case directory contains:

- `input.md` — source Markdown (required).
- `expected-stdout.md` — expected Pandoc stdout (for single-output filters).
- `expected-<name>.md` — expected side-effect file (for filters like
  `main-supplement-split` that write to metadata-supplied paths).

A case can include both: the filter produces stdout *and* writes side-effect
files, each diffed against its paired expected file.

## Side-effect files

`main-supplement-split` writes two files via metadata-supplied paths:

```bash
pandoc input.md \
  --lua-filter filters/main-supplement-split.lua \
  --metadata=split_out_main:/tmp/main.md \
  --metadata=split_out_supplement:/tmp/supplement.md
```

The harness auto-wires this: for each `expected-<name>.md` in the case
directory, it passes `--metadata split_out_<name>=<scratch>/<name>.md`, runs
pandoc, then diffs the scratch output against `expected-<name>.md`.

## Calibrating expected outputs

Expected files are calibrated against **Pandoc ≥ 3.1** (the engine's declared
minimum). Regenerate after a Pandoc update:

```bash
pandoc input.md \
  --from markdown --to markdown \
  --lua-filter ../../../filters/<filter>.lua \
  [--metadata split_out_<name>=/tmp/<name>.md for each side-effect] \
  > expected-stdout.md
```

Then run the harness to confirm the new expected matches.

## Current cases

| Filter | Case | Exercises |
|---|---|---|
| main-supplement-split | basic | Two `::: {.supplement} ... :::` blocks with interleaved main prose; yields clean `main.md` and `supplement.md`. |
| checklist-anchor | basic | Header with `.strobe-2` class, Divs with `.record-6` and `.prisma-23` classes; anchors overwrite pandoc auto-ids. |
| docx-tweaks | basic | Divs with `.style-abstract` / `.style-discussion` get `custom-style` attrs; `coauthor-comment` span rewrites to highlighted OOXML. |

## Adding a case

1. `mkdir tests/cases/<filter>/<case-name>/`
2. Author `input.md`.
3. Run the filter on `input.md` and capture the canonical output:
   ```bash
   pandoc input.md --from markdown --to markdown \
     --lua-filter ../../../../filters/<filter>.lua \
     > expected-stdout.md
   ```
4. Commit the case with a one-line reason in the commit message.

## Scope constraint

The harness diffs Markdown-to-Markdown output. It does not test DOCX binary
output, Typst PDF output, or full engine end-to-end builds. Those are
integration tests; they belong under the paper-repo level, not here. The
harness's job is to confirm each filter's AST transform is deterministic
and matches the committed contract.
