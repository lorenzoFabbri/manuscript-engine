# submission-rules/ — per-journal rename and formatting rules

Each file is `<journal-key>.yml` where `<journal-key>` matches the entry in
`.claude/references/journal-profiles.md`. The submission packager
(`scripts/rename_for_submission.py`) reads one of these files and produces
a journal-ready ZIP.

## Schema

```yaml
journal_key: <string>                  # matches journal-profiles.md
display_name: <string>                 # human-readable journal name
citation_style: <nature|vancouver|ama|apa-7>
word_limits:
  abstract: <int>                      # words
  main_text: <int>                     # words
  discussion: <int>                    # words (optional)
figure_rules:
  max_figures: <int>
  format: <png|pdf|eps|tiff>
  min_dpi: <int>
table_rules:
  max_tables: <int>
  format: <docx|pdf>
file_naming:
  # Each key is an artefact type; each value is the journal's required filename.
  # Tokens: {title-slug}, {author-lastname}, {date}
  main_docx:       "manuscript.docx"
  supplement_docx: "supplementary-materials.docx"
  figure_{i}:      "Figure{i}.png"
  table_{i}:       "Table{i}.docx"
  cover_letter:    "cover-letter.docx"
  checklist:       "{strobe|consort|prisma|tripod}-checklist.pdf"
bundle_format: <zip|tar|none>
checklist_required:
  - strobe | record | consort | tripod | prisma
special_requirements: |
  Free-form notes the packager prints as a reminder at the end of the run.
```

## Worked examples

See `nature-medicine.yml` and `aje.yml` for working examples.

## Adding a journal

1. Copy `nature-medicine.yml` to `<journal-key>.yml`.
2. Fill the fields from the journal's author-instructions page.
3. Add the journal-key row to `.claude/references/journal-profiles.md` if
   not already present.
4. Test-pack against a real paper before first submission:
   ```bash
   python scripts/rename_for_submission.py \
     --paper-root /path/to/paper/ \
     --journal <journal-key> \
     --out /tmp/submission.zip
   ```
