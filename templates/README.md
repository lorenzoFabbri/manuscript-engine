# templates/ — DOCX reference-doc style map fallback

Pandoc's `--reference-doc` option tells the DOCX writer which paragraph,
character, and table styles to apply (e.g., "Heading 1" size, "Abstract"
style, "Caption" positioning). Without a reference-doc, pandoc uses its
built-in default — usable, but not journal-polished.

## Precedence

The Makefile resolves `--reference-doc` in this order:

1. `$(MANUSCRIPT_ROOT)/reference-doc.docx` — paper-repo-level override.
   Drop a custom DOCX here for journal-specific styling (e.g., a reference-doc
   derived from *Nature Medicine*'s author template).
2. `$(ENGINE_ROOT)/templates/reference-doc.docx` — engine-level fallback.
   A generic, epi-friendly style map. **Not shipped in Phase 4** — the engine
   falls back to pandoc defaults until an authoritative generic template is
   committed.
3. Pandoc default. If neither file exists, `run-pipeline.sh` omits
   `--reference-doc` and the build proceeds with pandoc's built-in styles.

This means a fresh clone of epiworkflow builds successfully out of the box
even with an empty `templates/` directory. Paper-repo-level overrides kick
in whenever a paper wants them.

## Authoring a reference-doc

To create a new reference-doc:

```bash
# Extract pandoc's default as a starting point
pandoc --print-default-data-file reference.docx > reference-doc.docx

# Edit in Word (or LibreOffice) — change the "Abstract" style, "Caption"
# style, table-grid defaults, etc. Save.
```

Commit the resulting `reference-doc.docx` to the paper repo's `manuscript/`
directory (override path 1) or to this directory (engine fallback path 2).
