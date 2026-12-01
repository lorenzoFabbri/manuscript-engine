# submission-rules/

One file per journal, read by `rename_for_submission.py` when a paper runs `make submit`, unless the paper keeps a profile of its own for the journal. The packager renames the build artefacts as the profile says.

Select a journal in `paper.yml`:

```yaml
build:
  journal: aje
```

## A paper's own profile

A paper may keep a profile of its own in `submission-rules/<journal>.yml` beside its `paper.yml`, for a journal the engine has no profile for or one it reads differently. `make submit` uses it before the engine's profile of the same key, reads it against the schema below and stops on it exactly as on the engine's, and prints the file it used:

```
[packager] packaging for Journal of Examples
[packager] profile: /…/my-paper/submission-rules/joe.yml
```

A `build.journal` that names neither a profile of the paper's own nor one of the engine's stops `make submit` with exit 3, listing the keys in both folders. A profile kept in the paper is committed with it and needs no engine release; one worth sharing belongs here, as "Adding a journal" below describes.

## What lives here, and what does not

A profile holds what the journal wants a file to be called, and what it requires alongside the manuscript. It does not hold word or reference limits.

Limits live in the paper's own `paper.yml`, under `build.limits`:

```yaml
build:
  journal: aje
  limits:
    abstract: 200
    main_text: 4000
    references: ~
```

These three are the limits read, each a whole number written without separators, or `~` for none. Any other key under `limits`, such as `main-text`, and any other value, such as `"4,000"`, stops `make submit` with the key named, since a limit skipped would let a paper over it through.

They are there rather than here because a limit read from a publisher's page goes stale, limits kept in the engine would all go stale together, and the person who can tell whether a number is still right is the author about to submit. A profile that claimed a limit would be believed; `paper.yml` is read by the author every time they pick a journal.

An unrecognised key in a profile is an error, not a silently ignored line.

## Schema

A profile holds only what its journal's own page states. A field the page does not state is left out, and the packager then checks nothing for it and uses its own name or form:

```yaml
journal_key: ije                    # should match the filename (not checked)
display_name: International Journal of Epidemiology

figure_rules:
  max_figures: 8                    # main-text figures; the packager stops above it
  format: [eps, tiff, png, jpg]     # one extension or a list; tif and tiff are one format, jpg and jpeg another;
                                    # a figure kept beside its PNG is sent in a format named here; one in none is warned about
table_rules:
  max_tables: ~
  format: docx                      # a table is always tables/<id>.docx; a format without docx is warned about

file_naming:                        # only where the journal names its files
  main_docx: "manuscript.docx"
  supplement_docx: "supplementary-material.docx"
  figure_{i}: "Figure{i}"           # {i} becomes 1, 2, 3…
  table_{i}: "Table{i}"
  cover_letter: "cover-letter.docx"
  checklist: "{std}-checklist"      # {std} becomes the checklist key

bundle_format: zip                  # zip | tar (a .tar.gz) | none (a folder)
checklist_required: [strobe]        # files expected in checklists/
placement:                          # only where the page says where tables or figures go
  tables: end                       # inline | end | separate
  figures: separate                 # inline | end | separate

verified: true
checked: "2026-11-30"
source_url: "https://…"

special_requirements: |
  Printed after packaging, as a reminder of what the build cannot check.
```

Without `file_naming` the bundle holds `manuscript.docx`, `supplementary-material.docx` when the manuscript has a supplement, `Figure1`, `Table1`, the paper's `cover-letter.docx`, `.pdf` or `.md` under its own name, and `<std>-checklist`, and `make submit` says these are the engine's names; no journal whose page has been read names its files. Without `bundle_format` the bundle is a zip, `build/submission-<journal>.zip`; `tar` writes `submission-<journal>.tar.gz` and `none` a folder `submission-<journal>`. Only the stem of a name is taken from a profile: every packaged file keeps its own extension, so a `cover-letter.pdf` stays a PDF under `cover_letter: "cover-letter.docx"`. Nothing is converted. Two files given one name stop packaging, as when a checklist name holds no `{std}` and the paper sends two checklists, or a figure name no `{i}`; names that differ only in case count as one. A table is the Word file its placeholder names, `::: {#tbl:baseline}` naming `tables/baseline.docx`, as R writes one; any other file for a declared table, such as `tables/baseline.xlsx`, stops `make submit` naming that file, whether or not the Word file is there too, since of two files for one table only the author knows which is current. Supplementary items are packaged as `FigureS1` and `TableS1` and are not capped. A figure in panels, a div labelled `{#fig:…}` holding its images, is one figure, as the manuscript numbers it: its images are packaged as `Figure2a`, `Figure2b`, with the letter after the stem a profile's `figure_{i}` gives, and it counts once against `max_figures`. Only a figure with a `{#fig:…}` label is packaged, since only those are numbered; `make submit` lists every other image as left out, each on a line of its own with the line of `main.md` that shows it: an unlabelled figure, an image set in the text, and an image in `paper.yml`, such as one in the abstract.

`checklist_required` names the checklists the journal's usual article needs. Which apply depends on the study's design, so a paper names its own in `paper.yml`, and that list replaces the profile's; `make submit` then says which list it used beside the profile's:

```yaml
build:
  journal: ije
  checklists: [strobe, record]      # files expected in checklists/
```

`max_figures` counts main-text figures only; supplementary ones are packaged as `FigureS1`, `FigureS2` and are not capped.

## Where tables and figures go

`make docx` and `make pdf` show every table and figure in place, for co-authors. `make submit` builds the manuscript the journal receives into `build/submission/`, leaving `build/main.docx` as co-authors read it, with tables and figures each in one of three forms:

| Form | Tables | Figures |
|---|---|---|
| `inline` | in place, under their captions | in place, with their legends |
| `end` | at the end of the manuscript, after the references, each on a page of its own with its caption | legends at the end, after the references and any tables, the images only as files |
| `separate` | captions alone in place, each table a file of its own | legends alone in place, the images only as files |

Each document of the pair takes the form on its own, so a supplement's tables in the `end` form follow the supplement's references. The bundle carries a table or figure as a file of its own exactly when the manuscript does not hold it: table files under `separate`, figure files under `end` and `separate`. A journal that wants tables in the manuscript file, as the American Journal of Epidemiology (AJE) and Nature Medicine do, would otherwise receive each table twice, and one that embeds figures at first submission, as Environmental Health Perspectives (EHP) does, asks for the image files at revision, not before.

The form comes from `build.placement` in `paper.yml`, which the author sets when the journal's page asks for something of this article in particular:

```yaml
build:
  journal: aje
  placement:
    figures: inline
```

A kind `paper.yml` leaves out takes the profile's `placement`, which a profile holds only where the journal's page states it, with the page's sentence beside it; a kind neither states is `separate`, the form every submission took before forms were read. `make submit` prints the form of each kind and where it came from. A value other than `inline`, `end` or `separate`, or a key other than `tables` and `figures`, stops it with exit 3.

## Verification

`verified: true` means every value in the profile was read on the journal's own page on the `checked` date, word for word; the page's sentence stands beside a value in a comment or in `special_requirements` where the value alone would not show it. Packaging against an unverified profile prints a warning naming `source_url`.

Most publishers refuse automated requests, and a page read through a fetcher that summarises it is not read word for word, so most profiles are unverified. A profile whose page could not be read at all holds the journal's name and its page and nothing else: `ajph`, `bmj-editorial`, `bmj-opinion`, `cebp`, `diabetes-obesity-metabolism`, `ejc`, `environment-international`, `epidemiology`, `journal-of-causal-inference`, `lancet-comment`, `lancet-regional-health`, `nejm-perspective`, `statistics-in-medicine` and `systematic-reviews`. Open the `source_url` in a browser before submitting to any of them, and add what the page states to the profile in an engine release.

`checked` is the date the values were last read. Journals change their rules without notice, so a profile checked long ago deserves a look before a first submission.

## What stops `make submit`

`make submit` checks everything before it builds or copies anything: the limits under `build.limits`, the notes to a co-author left in the manuscript, the figure and table caps, every figure, table and checklist the paper needs, and the names the files would take in the bundle. It reports every problem it finds, then stops with one exit code and writes no bundle, so a paper with three problems hears of all three in one run, a missing figure that would stop the build among them. Only the built DOCX is looked for after the build.

| Exit | Means |
|---|---|
| 0 | the bundle was written |
| 2 | the packager was called with the wrong arguments |
| 3 | the profile or `paper.yml` cannot be used: no profile for the journal, in the paper or the engine, a key the packager does not know, no `display_name`, a `bundle_format` other than `zip`, `tar` or `none`, or a `paper.yml` that is not one YAML document |
| 5 | the paper is not ready to send; every problem is listed above the last line |
| 8 | `main.md` is missing, or pandoc cannot measure it |

A note to a co-author, `[check the 2024 wave]{.coauthor-comment}`, stops `make submit` while it is in `main.md` or `paper.yml`, each named with its line in `main.md`, because the DOCX carries it to the journal as a Word comment. There is no way past it but to resolve the note and delete it. A note inside a fenced code block is an example and is not counted.

## How the manuscript is measured

`filters/manuscript-stats.lua` measures the parsed document, not the Markdown source, so a cross-reference label can never be counted as a citation and figure order comes from the manuscript rather than from how filenames happen to sort.

What a journal counts as the main text excludes the abstract, the reference list and the supplement, so those are excluded. The abstract is the `.style-abstract` div, or the `abstract` key if you set one.

It remains an approximation of what an editorial office counts. Treat a result near the limit as over it.

## Adding a journal

1. In the engine repository, not in a paper's `engine/` checkout, copy the closest existing file to `<journal-key>.yml`. A file added inside a paper's `engine/` is not recorded by its pin, so release the engine and move the paper's pin to it; a profile one paper alone needs goes in that paper's own `submission-rules/` instead.
2. Read the journal's current author instructions and fill in every field.
3. Set `checked` to today and `source_url` to the page you read, and `verified: true` only if every value was read on it word for word. Leave out every field the page does not state.
4. Put its limits in your paper's `paper.yml`, under `build.limits`.
5. Test before you rely on it, against a test paper that has been built:

   ```sh
   make -C ../.. check                 # builds tests/papers/*/build
   python3 ../../rename_for_submission.py --paper-root ../../tests/papers/causal-cohort --journal <key> --out /tmp/test.zip
   ```

   Called directly, the packager reads `build/main.docx`, so it stops with "run `make submit`, which builds it" if nothing has been built — advice meant for a paper. `make submit` first calls it with `--check`, which runs every check but the built DOCX, reports what it finds, and prints the two forms, tables then figures, packaging nothing; it then builds the manuscript in those forms into `build/submission/` and packages it with `--built` and `--checked`, which does not print the findings a second time.
