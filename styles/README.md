# styles/ — CSL citation styles + per-journal submission rules

## Policy (plan §9)

> Drop CSL bloat. Ship a small set (Nature, Vancouver, AMA, APA 7) in
> `styles/`; add on demand.

## Canonical sources

We do **not** vendor CSL files in bulk. The four seed styles below are
retrieved from the canonical Citation Style Language repository at
`https://github.com/citation-style-language/styles` at build time (or
committed when a paper repo locks a specific version for reproducibility).

| File | Canonical source | Used by (journals) |
|---|---|---|
| `nature.csl` | `styles/nature.csl` | Nature, Nature Medicine, Nature Communications |
| `vancouver.csl` | `styles/vancouver.csl` | NEJM, JAMA, Annals of Internal Medicine, BMJ, many epi journals |
| `ama.csl` | `styles/ama.csl` | AMA journals, Cancer, Cancer Epi Biomarkers Prev |
| `apa-7.csl` | `styles/apa.csl` (APA 7th edition) | social-science cross-overs |

### Fetch or commit

A paper repo's `manuscript/metadata.yml` declares the citation style:

```yaml
citation_style: vancouver  # one of: nature | vancouver | ama | apa-7
```

On a fresh build, if `styles/<name>.csl` is absent, the engine fetches from
the canonical source and caches locally. For reproducibility-sensitive
submissions, commit the CSL file to the paper repo (under `manuscript/` —
not here) with a note in `PROVENANCE.md`.

## Adding a new style

1. Identify the target journal's required style (see
   `.claude/references/journal-profiles.md` entry).
2. Locate the canonical CSL at the citation-style-language repository.
3. Add a row to the table above.
4. Commit the .csl only if a paper repo locks it; otherwise the engine
   fetches on demand.

## Submission rules

Per-journal rename and formatting rules live in `submission-rules/<journal>.yml`.
These drive `scripts/rename_for_submission.py`. See `submission-rules/README.md`
for the schema.
