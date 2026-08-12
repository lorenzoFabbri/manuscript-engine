# submission-rules/

One file per journal, read by `rename_for_submission.py` when you run `make submit`. It checks the manuscript against the limits here, then renames the build artefacts to the filenames the journal asks for.

Select a journal in `paper.yml`:

```yaml
build:
  journal: aje
```

## Schema

```yaml
journal_key: aje                    # must match the filename
display_name: American Journal of Epidemiology
citation_style: ama                 # a .csl in ../

word_limits:
  abstract: 200
  main_text: 4000
reference_limit: 50                 # ~ if none is stated
abstract_structure: unstructured    # structured | unstructured | none

figure_rules:
  max_figures: ~
  format: pdf
  min_dpi: 300
table_rules:
  max_tables: ~
  format: docx

file_naming:
  main_docx: "manuscript.docx"
  supplement_docx: "supplementary-material.docx"
  figure_{i}: "Figure{i}.pdf"       # {i} becomes 1, 2, 3…
  table_{i}: "Table{i}.docx"
  cover_letter: "cover-letter.docx"
  checklist: "{std}-checklist.pdf"  # {std} becomes the checklist key

bundle_format: zip                  # zip | tar | none
checklist_required: [strobe]        # files expected in checklists/

verified: true
checked: "2026-08-12"
source_url: "https://…"

special_requirements: |
  Printed after packaging, as a reminder of what the build cannot check.
```

Omit a limit, or set it to `~`, and it is not enforced. An absent limit means the journal does not state one — it does not mean the limit is unknown, which is what `verified: false` is for.

## Verification

`verified` records whether the values were read from the publisher's own current instructions. Packaging against an unverified profile prints a warning naming the source URL.

Four profiles here are unverified: `cebp`, `nature-medicine`, `nejm-perspective` and `research-synthesis-methods`. In each case the publisher's page refuses automated requests. Open the `source_url` in a browser and fill in the values before submitting.

`checked` is the date the values were last read. Journals change limits without notice; a profile checked long ago deserves a look before a first submission.

## Word counting

The packager counts prose. Fenced code, div fences, image and link targets, citation keys, attribute blocks and the reference list are markup and are excluded. The abstract is measured from the `.style-abstract` div, the main text from everything before the supplement marker, and references from the distinct citation keys in the main text.

This is an approximation of what an editorial office counts, and it is deliberately conservative. Treat a result near the limit as over it.

## Adding a journal

1. Copy the closest existing file to `<journal-key>.yml`.
2. Read the journal's current author instructions and fill in every field.
3. Set `verified: true`, `checked` to today, and `source_url` to the page you read.
4. Test before you rely on it:

   ```sh
   python3 ../../rename_for_submission.py --paper-root ../../.. --journal <key> --out /tmp/test.zip
   ```
