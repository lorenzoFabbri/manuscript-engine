# submission-rules/

One file per journal, read by `rename_for_submission.py` when a paper runs `make submit`. It says what the journal wants each file **called** and what it requires alongside the manuscript; the packager renames the build artefacts accordingly. Limits are not here — see below.

Select a journal in `paper.yml`:

```yaml
build:
  journal: aje
```

## What lives here, and what does not

A profile holds what the journal wants a file to be **called**, and what it requires **alongside** the manuscript. It does not hold word or reference limits.

Limits live in the paper's own `paper.yml`, under `build.limits`:

```yaml
build:
  journal: aje
  limits:
    abstract: 200
    main_text: 4000
    references: ~
```

They are there rather than here because a limit read from a publisher's page goes stale, the whole corpus would expire on the same day it was written, and the person who can tell whether a number is still right is the one about to submit. A profile that claimed a limit would be believed; `paper.yml` is read by the author every time they pick a journal.

An unrecognised key in a profile is an error, not a silently ignored line.

## Schema

A profile holds only what its journal's own page states. A field the page does not state is left out, and the packager then checks nothing for it and uses its own name or form:

```yaml
journal_key: ije                    # should match the filename (not checked)
display_name: International Journal of Epidemiology

figure_rules:
  max_figures: 8                    # main-text figures; the packager stops above it
  format: [eps, tiff, png, jpg]     # one extension or a list; a figure in none of them is warned about
table_rules:
  max_tables: ~
  format: [docx, xlsx]

file_naming:                        # only where the journal names its files
  main_docx: "manuscript.docx"
  supplement_docx: "supplementary-material.docx"
  figure_{i}: "Figure{i}"           # {i} becomes 1, 2, 3…
  table_{i}: "Table{i}"
  cover_letter: "cover-letter.docx"
  checklist: "{std}-checklist"      # {std} becomes the checklist key

bundle_format: zip                  # zip | tar | none
checklist_required: [strobe]        # files expected in checklists/

verified: true
checked: "2026-11-30"
source_url: "https://…"

special_requirements: |
  Printed after packaging, as a reminder of what the build cannot check.
```

Without `file_naming` the bundle holds `manuscript.docx`, `supplementary-material.docx`, `Figure1`, `Table1`, `cover-letter.docx` and `<std>-checklist`, and `make submit` says these are the engine's names; no journal whose page has been read names its files. Without `bundle_format` the bundle is a zip. Only the stem of a name is taken from a profile: a packaged figure or table keeps its own file's extension, so a table written as `tables/baseline.xlsx` reaches the bundle as `Table1.xlsx`. Nothing is converted. Supplementary items are packaged as `FigureS1` and `TableS1` and are not capped.

`checklist_required` names the checklists the journal's usual article needs. Which apply depends on the study's design, so a paper names its own in `paper.yml`, and that list replaces the profile's; `make submit` then says which list it used beside the profile's:

```yaml
build:
  journal: ije
  checklists: [strobe, record]      # files expected in checklists/
```

`max_figures` counts main-text figures only; supplementary ones are packaged as `FigureS1`, `FigureS2` and are not capped.

## Verification

`verified` records whether the values were read from the publisher's own instructions rather than guessed. Packaging against an unverified profile prints a warning naming the source URL.

Two profiles — `ajph` and `statistics-in-medicine` — were read from an archived copy of a page that refuses automated requests. They are `verified: true` because the text was the publisher's own, and each says so in `special_requirements`, because an archive can be behind the live page.

Five profiles here are unverified: `cebp`, `nature-medicine`, `nejm-perspective`, `research-synthesis-methods` and `ije`. For the first four, the publisher's page refuses automated requests. `ije` was marked verified, but one sentence of its page showed its figure format was wrong; the format was corrected from that sentence, and its other values have not been checked against the page since. Open the `source_url` in a browser and fill in the values before submitting.

`checked` is the date the values were last read. Journals change limits without notice; a profile checked long ago deserves a look before a first submission.

## How the manuscript is measured

`filters/manuscript-stats.lua` measures the parsed document, not the Markdown source, so a cross-reference label can never be counted as a citation and figure order comes from the manuscript rather than from how filenames happen to sort.

What a journal counts as the main text excludes the abstract, the reference list and the supplement, so those are excluded. The abstract is the `.style-abstract` div, or the `abstract` key if you set one.

It remains an approximation of what an editorial office counts. Treat a result near the limit as over it.

## Adding a journal

1. In the engine repository, not in a paper's `engine/` checkout, copy the closest existing file to `<journal-key>.yml`. A profile added inside a paper is not recorded by its pin, so release the engine and move the paper's pin to it.
2. Read the journal's current author instructions and fill in every field.
3. Set `verified: true`, `checked` to today, and `source_url` to the page you read.
4. Put its limits in your paper's `paper.yml`, under `build.limits`.
5. Test before you rely on it, against a test paper that has been built:

   ```sh
   make -C ../.. check                 # builds tests/papers/*/build
   python3 ../../rename_for_submission.py --paper-root ../../tests/papers/causal-cohort --journal <key> --out /tmp/test.zip
   ```

   The packager reads `build/main.docx`, so it exits 4 with "run `make docx` first" if nothing has been built — advice meant for a paper, where `make docx` exists.
